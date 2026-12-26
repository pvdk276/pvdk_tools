<?php

namespace App\Http\Controllers\Browser;

use App\Http\Controllers\Controller;
use App\Models\Browser\BrowserMessage;
use App\Models\Finance\Family;
use App\Services\Browser\ChatNotifier;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\UniqueConstraintViolationException;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Str;

/**
 * Nhắn tin giữa các thành viên cùng gia đình: `f{id}` = cả nhà, `u{id}` = riêng với một người.
 * Quyền xét theo thành viên hiện tại: rời gia đình là không đọc / gửi được nữa. Tin tự xóa sau 6 tháng.
 */
class ChatController extends Controller
{
    public const KEEP_MONTHS = 6;

    private const PAGE = 40;

    private const MAX_FILE = 200 * 1024 * 1024;

    /** nginx mặc định chặn body trên 1 MB. */
    private const MAX_CHUNK = 1024 * 1024;

    public function threads(Request $request)
    {
        $me = $request->user()->id;
        $families = $this->families($me);
        $reads = DB::table('browser_chat_reads')->where('user_id', $me)->pluck('last_id', 'thread');
        $threads = $families->map(fn (Family $f) => ['key' => "f{$f->id}", 'name' => $f->name, 'members' => $f->members->count()]);
        foreach ($families->flatMap->members->unique('id')->where('id', '!=', $me) as $u) {
            $threads->push(['key' => "u{$u->id}", 'name' => $u->name, 'members' => 0]);
        }

        return ['me' => $me, 'threads' => $threads->map(function (array $t) use ($me, $reads) {
            $q = $this->query($t['key'], $me);

            return $t + [
                'last' => (clone $q)->with('user:id,name')->latest('id')->first()?->toApi($me),
                'unread' => (clone $q)->where('user_id', '!=', $me)->where('id', '>', $reads[$t['key']] ?? 0)->count(),
            ];
        })->values()];
    }

    /** Tin mới nhất, hoặc cũ hơn `before`. Trả theo thứ tự cũ → mới. */
    public function messages(Request $request, string $thread)
    {
        $data = $request->validate(['before' => 'nullable|integer|min:1']);
        $me = $request->user()->id;
        $this->recipients($thread, $me);
        $rows = $this->query($thread, $me)->with('user:id,name')
            ->when($data['before'] ?? null, fn ($q, $id) => $q->where('id', '<', $id))
            ->latest('id')->limit(self::PAGE + 1)->get();

        return [
            'more' => $rows->count() > self::PAGE,
            'messages' => $rows->take(self::PAGE)->reverse()->map(fn ($m) => $m->toApi($me))->values(),
        ];
    }

    public function show(Request $request, int $id)
    {
        return ['message' => $this->find($request, $id)->toApi($request->user()->id)];
    }

    public function store(Request $request, string $thread)
    {
        $data = $request->validate([
            'client_id' => 'required|string|alpha_dash|size:16',
            'body' => 'nullable|string|max:4000|required_without_all:upload,location',
            'location' => 'nullable|array',
            ...self::pointRules('location.', 'required_with:location'),
            'live_minutes' => 'nullable|integer|in:15,60|exclude_without:location',
            'upload' => 'nullable|array',
            'upload.id' => 'required_with:upload|string|alpha_dash|size:16',
            'upload.name' => 'required_with:upload|string|max:200',
            'upload.size' => 'required_with:upload|integer|min:1|max:'.self::MAX_FILE,
            'upload.width' => 'nullable|integer|min:1|max:100000',
            'upload.height' => 'nullable|integer|min:1|max:100000',
            // Ảnh thu nhỏ JPEG do app tạo.
            'upload.thumb' => 'nullable|string|max:200000',
        ]);
        $me = $request->user();
        $recipients = $this->recipients($thread, $me->id);
        $sent = fn () => BrowserMessage::where('user_id', $me->id)->where('client_id', $data['client_id'])->first();
        if ($m = $sent()) {
            return ['message' => $m->toApi($me->id)];
        }

        $m = new BrowserMessage([
            'user_id' => $me->id,
            'client_id' => $data['client_id'],
            'body' => $data['body'] ?? null,
            ($thread[0] === 'f' ? 'family_id' : 'recipient_id') => (int) substr($thread, 1),
        ]);
        if (isset($data['location'])) {
            $m->location = self::point($data['location']);
            $m->live_until = isset($data['live_minutes']) ? now()->addMinutes((int) $data['live_minutes']) : null;
        }
        if (isset($data['upload'])) {
            $this->attach($m, $data['upload'], $me->id);
        }
        try {
            $m->save();
        } catch (UniqueConstraintViolationException) {
            // Hai lần gửi cùng lúc: giữ tin đã lưu trước.
            if ($m->file) {
                File::delete([$m->path(), $m->path().'.thumb']);
            }

            return ['message' => $sent()->toApi($me->id)];
        }
        // Gọi ra ngoài sau khi đã trả lời app để gửi tin không phải chờ.
        dispatch(function () use ($m, $recipients, $me) {
            $n = app(ChatNotifier::class);
            $n->realtime([...$recipients, $me->id], ['t' => 'new', 'id' => $m->id]);
            $n->push($m, $recipients);
        })->afterResponse();

        return ['message' => $m->setRelation('user', $me)->toApi($me->id)];
    }

    /** Người đang chia sẻ trực tiếp gửi vị trí mới (ghi đè vị trí trước). 410 = đã hết giờ hoặc đã dừng. */
    public function move(Request $request, int $id)
    {
        $data = $request->validate(self::pointRules('', 'required'));
        $m = $this->live($request, $id);
        $m->location = self::point($data);
        $m->save();
        $this->announceLocation($m);

        return response()->noContent();
    }

    public function stopLive(Request $request, int $id)
    {
        $m = $this->live($request, $id);
        $m->live_until = now();
        $m->save();
        $this->announceLocation($m);

        return response()->noContent();
    }

    private function live(Request $request, int $id): BrowserMessage
    {
        $m = $this->find($request, $id);
        abort_unless($m->user_id === $request->user()->id, 403, 'Không phải vị trí của bạn.');
        abort_unless($m->live_until?->isFuture(), 410, 'Đã ngừng chia sẻ vị trí.');

        return $m;
    }

    private function announceLocation(BrowserMessage $m): void
    {
        $users = [...$this->recipients($m->threadFor($m->user_id), $m->user_id), $m->user_id];
        dispatch(fn () => app(ChatNotifier::class)->realtime($users, ['t' => 'location', 'id' => $m->id]))->afterResponse();
    }

    private static function pointRules(string $prefix, string $required): array
    {
        return [
            $prefix.'lat' => "$required|numeric|between:-90,90",
            $prefix.'lng' => "$required|numeric|between:-180,180",
            $prefix.'accuracy' => 'nullable|numeric|between:0,1000000',
        ];
    }

    private static function point(array $p): array
    {
        return [
            'lat' => round((float) $p['lat'], 6), 'lng' => round((float) $p['lng'], 6),
            'accuracy' => (int) round((float) ($p['accuracy'] ?? 0)), 'at' => now()->getTimestampMs(),
        ];
    }

    /** Người gửi thu hồi tin của mình (xóa cả tệp). */
    public function destroy(Request $request, int $id)
    {
        $m = $this->find($request, $id);
        abort_unless($m->user_id === $request->user()->id, 403, 'Chỉ thu hồi được tin của mình.');
        $users = [...$this->recipients($m->threadFor($m->user_id), $m->user_id), $m->user_id];
        $m->delete();
        dispatch(fn () => app(ChatNotifier::class)->realtime($users, ['t' => 'deleted', 'id' => $id]))->afterResponse();

        return response()->noContent();
    }

    public function read(Request $request, string $thread)
    {
        $data = $request->validate(['id' => 'required|integer|min:1']);
        $me = $request->user()->id;
        $this->recipients($thread, $me);
        $key = ['user_id' => $me, 'thread' => $thread];
        DB::table('browser_chat_reads')->insertOrIgnore($key + ['last_id' => 0]);
        DB::table('browser_chat_reads')->where($key)->where('last_id', '<', $data['id'])->update(['last_id' => $data['id']]);

        return response()->noContent();
    }

    /** Tải tệp lên từng khúc; `offset` phải bằng phần máy chủ đã có. Trả số byte đã nhận để app gửi tiếp / gửi lại. */
    public function upload(Request $request, string $upload, int $offset)
    {
        $body = $request->getContent();
        abort_if($body === '' || strlen($body) > self::MAX_CHUNK, 422, 'Khúc dữ liệu không hợp lệ.');
        abort_if($offset + strlen($body) > self::MAX_FILE, 422, 'Tệp tối đa 200 MB.');
        $path = $this->uploadPath($request->user()->id, $upload);
        File::ensureDirectoryExists(dirname($path));
        if ($offset === 0 && ! is_file($path)) {
            abort_if(count(File::files(dirname($path))) >= 10, 422, 'Đang tải lên quá nhiều tệp.');
            abort_if(disk_free_space(dirname($path)) < 1024 ** 3, 507, 'Máy chủ sắp hết dung lượng.');
        }
        $f = fopen($path, 'c+b');
        abort_unless($f && flock($f, LOCK_EX), 507, 'Máy chủ không lưu được tệp.');
        try {
            fseek($f, 0, SEEK_END);
            $size = ftell($f);
            if ($size === $offset) {
                $n = fwrite($f, $body);
                if ($n !== strlen($body)) {
                    ftruncate($f, $offset);
                    abort(507, 'Máy chủ hết dung lượng.');
                }
                $size += $n;
            }
        } finally {
            fclose($f);
        }

        return ['size' => $size];
    }

    /** Hỗ trợ Range nên video xem được ngay, không phải tải hết. */
    public function file(Request $request, int $id)
    {
        $m = $this->find($request, $id);
        abort_unless($m->file && is_file($m->path()), 404, 'Tệp không còn.');

        return response()->file($m->path(), [
            'Content-Type' => $m->file_kind === 'file' ? 'application/octet-stream' : $m->file_mime,
            'X-Content-Type-Options' => 'nosniff',
            'Cache-Control' => 'private, max-age=86400',
        ]);
    }

    public function thumb(Request $request, int $id)
    {
        $m = $this->find($request, $id);
        abort_unless($m->has_thumb && is_file($m->path().'.thumb'), 404, 'Không có ảnh thu nhỏ.');

        return response()->file($m->path().'.thumb', ['Content-Type' => 'image/jpeg', 'Cache-Control' => 'private, max-age=86400']);
    }

    /** Điện thoại đăng ký nhận thông báo Firebase; gắn với phiên đăng nhập nên đăng xuất là hết. */
    public function pushToken(Request $request)
    {
        $data = $request->validate(['token' => 'required|string|max:4096']);
        // upsert: hai yêu cầu cùng mã đến cùng lúc không bị lỗi trùng khóa.
        DB::table('browser_push_tokens')->upsert([
            'hash' => hash('sha256', $data['token']),
            'user_id' => $request->user()->id,
            'token_id' => $request->user()->currentAccessToken()->id,
            'token' => $data['token'],
            'created_at' => now(),
            'updated_at' => now(),
        ], ['hash'], ['user_id', 'token_id', 'updated_at']);

        return response()->noContent();
    }

    /** Xóa tin quá 6 tháng kèm tệp, tệp tải lên dở và tệp không còn tin nào dùng. */
    public static function prune(): int
    {
        $n = 0;
        BrowserMessage::where('created_at', '<', now()->subMonthsNoOverflow(self::KEEP_MONTHS))
            ->chunkById(200, function ($rows) use (&$n) {
                foreach ($rows as $m) {
                    $m->delete();
                    $n++;
                }
            });
        $old = now()->subDay()->timestamp;
        foreach (glob(storage_path('app/private/browser-chat-uploads/*/*')) ?: [] as $f) {
            if (filemtime($f) < $old) {
                File::delete($f);
            }
        }
        foreach (array_chunk(glob(BrowserMessage::root().'/*') ?: [], 500) as $files) {
            $names = array_map(fn ($f) => basename($f, '.thumb'), $files);
            $used = BrowserMessage::whereIn('file', $names)->pluck('file')->flip();
            foreach ($files as $i => $f) {
                if (! isset($used[$names[$i]]) && filemtime($f) < $old) {
                    File::delete($f);
                }
            }
        }

        return $n;
    }

    private function attach(BrowserMessage $m, array $u, int $userId): void
    {
        $from = $this->uploadPath($userId, $u['id']);
        abort_unless(is_file($from) && filesize($from) === (int) $u['size'], 409, 'Tệp chưa tải lên đủ.');
        // Loại tệp xét theo nội dung, không tin tên hay khai báo của app.
        $mime = (new \finfo(FILEINFO_MIME_TYPE))->file($from) ?: 'application/octet-stream';
        $m->fill([
            'file' => (string) Str::uuid(),
            'file_kind' => match (true) {
                str_starts_with($mime, 'image/') && $mime !== 'image/svg+xml' => 'image',
                str_starts_with($mime, 'video/') => 'video',
                default => 'file',
            },
            'file_name' => trim(preg_replace('#[/\\\\\x00-\x1f\x7f]#u', '_', $u['name'])) ?: 'tep',
            'file_mime' => substr($mime, 0, 120),
            'file_size' => $u['size'],
            'width' => $u['width'] ?? null,
            'height' => $u['height'] ?? null,
        ]);
        File::ensureDirectoryExists(BrowserMessage::root());
        $thumb = isset($u['thumb']) ? base64_decode($u['thumb'], true) : false;
        if ($thumb && (@getimagesizefromstring($thumb)[2] ?? null) === IMAGETYPE_JPEG) {
            $m->has_thumb = file_put_contents($m->path().'.thumb', $thumb) === strlen($thumb);
        }
        abort_unless(@rename($from, $m->path()), 507, 'Máy chủ không lưu được tệp.');
        // Giữ thời điểm mới để lần dọn hằng ngày không coi là tệp cũ khi tin đang được lưu.
        touch($m->path());
    }

    private function uploadPath(int $userId, string $id): string
    {
        return storage_path("app/private/browser-chat-uploads/$userId/$id");
    }

    private function families(int $me)
    {
        return Family::whereHas('memberships', fn ($q) => $q->where('member_id', $me))
            ->with('members:id,name')->orderBy('id')->get();
    }

    /** Người nhận tin của cuộc trò chuyện; chặn nếu không có quyền. */
    private function recipients(string $thread, int $me): array
    {
        $id = (int) substr($thread, 1);
        $families = $this->families($me);
        if ($thread[0] === 'f') {
            $f = $families->firstWhere('id', $id);
            abort_unless($f, 403, 'Bạn không ở trong gia đình này.');

            return $f->members->pluck('id')->reject(fn ($x) => $x === $me)->values()->all();
        }
        abort_unless($id !== $me && $families->flatMap->members->contains('id', $id), 403, 'Hai người không cùng gia đình.');

        return [$id];
    }

    private function query(string $thread, int $me): Builder
    {
        $id = (int) substr($thread, 1);

        return $thread[0] === 'f'
            ? BrowserMessage::where('family_id', $id)
            : BrowserMessage::whereNull('family_id')->where(fn ($q) => $q
                ->where(fn ($q) => $q->where('user_id', $me)->where('recipient_id', $id))
                ->orWhere(fn ($q) => $q->where('user_id', $id)->where('recipient_id', $me)));
    }

    private function find(Request $request, int $id): BrowserMessage
    {
        $me = $request->user()->id;
        $m = BrowserMessage::with('user:id,name')->findOrFail($id);
        abort_unless($m->family_id || in_array($me, [$m->user_id, $m->recipient_id], true), 404);
        $this->recipients($m->threadFor($me), $me);

        return $m;
    }
}
