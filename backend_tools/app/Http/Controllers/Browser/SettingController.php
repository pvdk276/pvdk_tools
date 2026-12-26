<?php

namespace App\Http\Controllers\Browser;

use App\Http\Controllers\Controller;
use App\Models\Browser\BrowserSetting;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\File;

/** Cài đặt app_browser đồng bộ theo tài khoản; điện thoại sửa được cả nhóm `tv`. */
class SettingController extends Controller
{
    /** App đã nén ảnh dưới mức này (nginx mặc định chặn body trên 1 MB). */
    private const MAX_BACKGROUND = 1024 * 1024;

    public function show(Request $request, string $scope)
    {
        return $this->find($request, $scope)->toApi();
    }

    /** Chỉ ghi các mục được gửi lên, giữ nguyên mục khác. */
    public function update(Request $request, string $scope)
    {
        $data = $request->validate([
            'zoom' => 'sometimes|numeric|between:0.5,2.5',
            'lock_after' => 'sometimes|integer|in:0,60,300,900',
            // Chặn quảng cáo: 0 tắt, 1 nhẹ, 2 vừa, 3 mạnh.
            'ad_level' => 'sometimes|integer|between:0,3',
            // TV, khi xem phim: tự phóng toàn màn hình, vẽ video trực tiếp.
            'auto_fullscreen' => 'sometimes|boolean:strict',
            'direct_video' => 'sometimes|boolean:strict',
        ]);

        return DB::transaction(function () use ($request, $scope, $data) {
            $s = $this->find($request, $scope, lock: true);
            $s->data = array_merge($s->data ?? [], $data);
            $s->save();

            return $s->toApi();
        });
    }

    public function background(Request $request, string $scope)
    {
        $s = $this->find($request, $scope);
        abort_unless($s->background && is_file($s->backgroundPath()), 404, 'Chưa có ảnh nền.');

        return response()->file($s->backgroundPath(), ['Content-Type' => 'image/jpeg', 'Cache-Control' => 'private, no-store']);
    }

    public function saveBackground(Request $request, string $scope)
    {
        $body = $request->getContent();
        abort_if($body === '' || strlen($body) > self::MAX_BACKGROUND, 422, 'Ảnh nền tối đa 1 MB.');
        $info = @getimagesizefromstring($body);
        abort_unless($info && $info[2] === IMAGETYPE_JPEG && max($info[0], $info[1]) <= 4096, 422, 'Ảnh nền không hợp lệ.');

        return $this->replaceBackground($request, $scope, $body);
    }

    public function destroyBackground(Request $request, string $scope)
    {
        return $this->replaceBackground($request, $scope, null);
    }

    /** Ghi ảnh mới xong mới đổi phiên bản, rồi mới xóa ảnh cũ. */
    private function replaceBackground(Request $request, string $scope, ?string $body): array
    {
        [$s, $old] = DB::transaction(function () use ($request, $scope, $body) {
            $s = $this->find($request, $scope, lock: true);
            $old = $s->background ? $s->backgroundPath() : null;
            $s->background = $body === null ? null : bin2hex(random_bytes(8));
            if ($body !== null) {
                File::ensureDirectoryExists(dirname($s->backgroundPath()));
                abort_unless(@file_put_contents($s->backgroundPath(), $body) === strlen($body), 507, 'Máy chủ không lưu được ảnh.');
            }
            $s->save();

            return [$s, $old];
        });
        if ($old) {
            File::delete($old);
        }

        return $s->toApi();
    }

    private function find(Request $request, string $scope, bool $lock = false): BrowserSetting
    {
        $key = ['user_id' => $request->user()->id, 'scope' => $scope];
        $s = BrowserSetting::where($key)->when($lock, fn ($q) => $q->lockForUpdate())->first();
        if (! $s) {
            $s = new BrowserSetting(['scope' => $scope]);
            $s->user_id = $key['user_id'];
        }

        return $s;
    }
}
