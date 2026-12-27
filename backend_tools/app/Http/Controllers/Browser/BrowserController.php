<?php

namespace App\Http\Controllers\Browser;

use App\Http\Controllers\Controller;
use App\Models\Browser\BrowserBookmark;
use App\Models\Browser\BrowserDevice;
use App\Models\Browser\BrowserPrivateBookmark;
use App\Models\Browser\BrowserSpace;
use App\Models\Finance\Family;
use App\Models\User;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

/**
 * API cho app_browser: đăng nhập TV bằng mã (duyệt trên điện thoại), danh sách TV và trang yêu thích.
 * Lệnh điều khiển TV là client event trên kênh presence của Pusher; máy chủ chỉ ký quyền vào kênh.
 */
class BrowserController extends Controller
{
    private const PAIR_MINUTES = 10;

    /** TV: xin mã 6 số để hiện lên màn hình. `device_code` chỉ TV giữ, dùng để hỏi kết quả. */
    public function pairStart(Request $request)
    {
        $data = $request->validate(['device_name' => 'required|string|max:100']);
        $deviceCode = Str::random(48);
        $expires = now()->addMinutes(self::PAIR_MINUTES);
        $pair = ['device' => hash('sha256', $deviceCode), 'name' => $data['device_name'], 'expires' => $expires->timestamp];

        // add() chỉ ghi khi mã chưa có ai dùng.
        for ($i = 0; $i < 20; $i++) {
            $code = str_pad((string) random_int(0, 999999), 6, '0', STR_PAD_LEFT);
            if (Cache::add("browser:pair:$code", $pair, $expires)) {
                Cache::put('browser:poll:'.$pair['device'], ['user_id' => null], $expires);

                return ['code' => $code, 'device_code' => $deviceCode, 'expires_in' => self::PAIR_MINUTES * 60];
            }
        }
        abort(503, 'Chưa tạo được mã, thử lại sau.');
    }

    /** Điện thoại (đã đăng nhập): nhập mã trên TV để TV đăng nhập cùng tài khoản. */
    public function pairApprove(Request $request)
    {
        $data = $request->validate(['code' => 'required|digits:6']);
        $pair = Cache::pull("browser:pair:{$data['code']}");
        abort_unless($pair && $pair['expires'] > now()->timestamp, 404, 'Mã không đúng hoặc đã hết hạn.');
        Cache::put('browser:poll:'.$pair['device'], ['user_id' => $request->user()->id], now()->addMinutes(2));

        return ['device_name' => $pair['name']];
    }

    /** TV: hỏi mã đã được duyệt chưa; duyệt rồi thì nhận token (một lần duy nhất). */
    public function pairPoll(Request $request)
    {
        $data = $request->validate([
            'device_code' => 'required|string|size:48',
            'device_name' => 'nullable|string|max:80',
        ]);
        $key = 'browser:poll:'.hash('sha256', $data['device_code']);
        $state = Cache::get($key);
        abort_unless($state, 410, 'Mã đã hết hạn.');
        if (! $state['user_id']) {
            return ['status' => 'pending'];
        }
        Cache::forget($key);
        $user = User::findOrFail($state['user_id']);

        return [
            'status' => 'approved',
            'user' => $user,
            'token' => $user->createToken('app_browser TV: '.($data['device_name'] ?? 'TV'))->plainTextToken,
        ];
    }

    public function devices(Request $request)
    {
        $me = $request->user()->id;
        $devices = BrowserDevice::controllableBy($me)->with(['user:id,name', 'family'])->orderByDesc('last_seen_at')->get();
        // Ghi lại ai đã nhận khóa của TV được chia sẻ, để đổi khóa khi người đó mất quyền.
        foreach ($devices as $d) {
            if ($d->user_id !== $me && ! in_array($me, $d->shared_with ?? [], true)) {
                DB::transaction(function () use ($d, $me) {
                    $row = BrowserDevice::lockForUpdate()->find($d->id);
                    $row?->forceFill(['shared_with' => array_values(array_unique([...($row->shared_with ?? []), $me]))])->save();
                });
            }
        }

        return ['devices' => $devices->map(fn (BrowserDevice $d) => $d->toApi($me))->values()];
    }

    /** TV: đăng ký / báo còn hoạt động (khi mở app và định kỳ). `rotate`: TV phải tạo khóa mới rồi gọi lại. */
    public function saveDevice(Request $request, string $uid)
    {
        $data = $request->validate([
            'name' => 'required|string|max:100',
            'secret' => 'required|string|size:44',
        ]);
        $d = BrowserDevice::firstOrNew(['uid' => $uid, 'user_id' => $request->user()->id]);
        if ($d->secret !== $data['secret']) {
            $d->shared_with = null;
        }
        $d->fill($data);
        $d->user_id = $request->user()->id;
        $d->token_id = $request->user()->currentAccessToken()?->id;
        $d->last_seen_at = now();
        $d->save();

        return ['rotate' => $d->needsNewSecret()];
    }

    /** Chủ TV chọn gia đình được điều khiển TV; null = chỉ mình. */
    public function shareDevice(Request $request, string $uid)
    {
        $data = $request->validate(['family_id' => 'present|nullable|integer']);
        $me = $request->user();
        $d = BrowserDevice::where('user_id', $me->id)->where('uid', $uid)->firstOrFail();
        if ($data['family_id'] !== null) {
            abort_unless(Family::find($data['family_id'])?->roleOf($me), 403, 'Bạn không phải thành viên của gia đình này.');
        }
        $d->forceFill(['family_id' => $data['family_id']])->save();

        return ['device' => $d->fresh()->toApi($me->id)];
    }

    /** Gỡ TV khỏi tài khoản: TV bị đăng xuất ở lần báo hoạt động kế tiếp. */
    public function destroyDevice(Request $request, string $uid)
    {
        $d = BrowserDevice::where('user_id', $request->user()->id)->where('uid', $uid)->firstOrFail();
        if ($d->token_id) {
            $request->user()->tokens()->whereKey($d->token_id)->delete();
        }
        $d->delete();

        return response()->noContent();
    }

    /** Thông tin kết nối Pusher (khóa công khai, không gồm secret). */
    public function realtime()
    {
        $c = config('services.pusher');
        abort_if(blank($c['key']) || blank($c['secret']), 503, 'Máy chủ chưa cấu hình Pusher.');

        return ['key' => $c['key'], 'host' => $c['host'] ?: "ws-{$c['cluster']}.pusher.com", 'port' => (int) $c['port'], 'tls' => $c['scheme'] === 'https'];
    }

    /**
     * Ký quyền vào kênh `presence-browser.{uid}`: chủ TV và gia đình được chia sẻ. Mã của người trong gia đình có
     * tiền tố `family:` (client_id không chứa được dấu ":") để TV phân biệt với chủ.
     */
    public function realtimeAuth(Request $request)
    {
        $data = $request->validate([
            'socket_id' => ['required', 'string', 'regex:/^\\d+\\.\\d+$/'],
            'uid' => 'required|uuid',
            'client_id' => 'required|string|alpha_dash|max:64',
        ]);
        $me = $request->user()->id;
        $owner = BrowserDevice::where('user_id', $me)->where('uid', $data['uid'])->exists();
        abort_unless(
            $owner || ($data['client_id'] !== 'tv' && BrowserDevice::controllableBy($me)->where('uid', $data['uid'])->exists()),
            403, 'Bạn không có quyền điều khiển TV này.',
        );

        return $this->sign("presence-browser.{$data['uid']}", $data['socket_id'], [
            'user_id' => $owner ? $data['client_id'] : "family:{$data['client_id']}",
        ]);
    }

    /**
     * Gửi tệp trực tiếp giữa các máy cùng tài khoản (WebRTC). Kênh Pusher chỉ để thấy máy nào đang mở và bắt tay;
     * `secret` mã hóa phần bắt tay, tệp không đi qua Pusher hay máy chủ này.
     */
    public function share(Request $request)
    {
        $turn = config('services.webrtc.turn');

        return $this->realtime() + [
            'secret' => base64_encode(hash_hmac('sha256', 'browser-share:'.$request->user()->id, config('app.key'), true)),
            'ice_servers' => array_values(array_filter([
                ['urls' => config('services.webrtc.stun')],
                $turn['url'] ? ['urls' => $turn['url'], 'username' => $turn['username'], 'credential' => $turn['password']] : null,
            ])),
        ];
    }

    public function shareAuth(Request $request)
    {
        $data = $request->validate([
            'socket_id' => ['required', 'string', 'regex:/^\\d+\\.\\d+$/'],
            'client_id' => 'required|string|alpha_dash|max:64',
            'name' => 'required|string|max:100',
            'tv' => 'required|boolean',
        ]);

        return $this->sign("presence-browser-share.{$request->user()->id}", $data['socket_id'], [
            'user_id' => $data['client_id'],
            'user_info' => ['name' => $data['name'], 'tv' => (bool) $data['tv']],
        ]);
    }

    /** Chữ ký vào kênh presence theo giao thức Pusher. */
    private function sign(string $channel, string $socketId, array $member): array
    {
        $c = config('services.pusher');
        abort_if(blank($c['key']) || blank($c['secret']), 503, 'Máy chủ chưa cấu hình Pusher.');
        $json = json_encode($member);

        return [
            'channel' => $channel,
            'auth' => $c['key'].':'.hash_hmac('sha256', "$socketId:$channel:$json", $c['secret']),
            'channel_data' => $json,
        ];
    }

    public function bookmarks(Request $request)
    {
        $model = self::bookmarkModel($request);

        return [
            'bookmarks' => $model::where(self::bookmarkScope($request))->orderBy('id')
                ->get()->map->toApi()->values(),
        ];
    }

    public function saveBookmark(Request $request)
    {
        $model = self::bookmarkModel($request);
        $data = $request->validate([
            'url' => 'required|string|max:2048|url:http,https',
            'title' => 'required|string|max:255',
            'folder' => 'sometimes|string|max:40',
        ]);
        if ($model === BrowserPrivateBookmark::class) {
            unset($data['folder']);
        }
        $hash = $model::hashOf($data['url']);
        $scope = self::bookmarkScope($request);
        $b = $model::firstOrNew($scope + ['url_hash' => $hash]);
        if (! $b->exists) {
            abort_if($model::where($scope)->count() >= 500, 422, 'Tối đa 500 trang yêu thích.');
        }
        $b->forceFill($scope + $data)->save();

        return ['bookmark' => $b->toApi()];
    }

    public function destroyBookmark(Request $request)
    {
        $model = self::bookmarkModel($request);
        $data = $request->validate(['url' => 'required|string|max:2048']);
        $model::where(self::bookmarkScope($request))
            ->where('url_hash', $model::hashOf($data['url']))->delete();

        return response()->noContent();
    }

    /** Yêu thích thường, hoặc của chế độ riêng tư (route private-bookmarks). */
    private static function bookmarkModel(Request $request): string
    {
        return ($request->route()->defaults['private'] ?? false) ? BrowserPrivateBookmark::class : BrowserBookmark::class;
    }

    /** Danh sách đang thao tác. Không gửi `space` (TV, bản app cũ) là space Chung. */
    private static function bookmarkScope(Request $request): array
    {
        $scope = ['user_id' => $request->user()->id];
        if (self::bookmarkModel($request) === BrowserPrivateBookmark::class) {
            return $scope;
        }
        $space = $request->validate(['space' => 'nullable|uuid'])['space'] ?? '';
        if ($space !== '') {
            abort_unless(BrowserSpace::where($scope)->where('uid', $space)->exists(), 404, 'Space này đã bị xóa.');
        }

        return $scope + ['space' => $space];
    }
}
