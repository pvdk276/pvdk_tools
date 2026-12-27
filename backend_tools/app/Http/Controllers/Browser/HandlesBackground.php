<?php

namespace App\Http\Controllers\Browser;

use Closure;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\File;

/**
 * Tải, đổi, gỡ ảnh nền của một bản ghi HasBackground. Mỗi lần gửi một ảnh; `?wide=1` là bản ngang.
 * Đổi ảnh chính thì bỏ bản ngang cũ, nên hai bản không bao giờ thuộc hai ảnh khác nhau.
 */
trait HandlesBackground
{
    /** App đã nén ảnh dưới mức này (nginx mặc định chặn body trên 1 MB). */
    private int $maxBackground = 1024 * 1024;

    private function sendBackground(Request $request, Model $s)
    {
        $path = $s->backgroundPath($request->query->getBoolean('wide'));
        abort_unless($path && is_file($path), 404, 'Chưa có ảnh nền.');

        return response()->file($path, ['Content-Type' => 'image/jpeg', 'Cache-Control' => 'private, no-store']);
    }

    /** @param Closure(): Model $find lấy bản ghi, có khóa */
    private function storeBackground(Request $request, Closure $find): array
    {
        $body = $request->getContent();
        abort_if($body === '' || strlen($body) > $this->maxBackground, 422, 'Ảnh nền tối đa 1 MB.');
        $info = @getimagesizefromstring($body);
        abort_unless($info && $info[2] === IMAGETYPE_JPEG && max($info[0], $info[1]) <= 4096, 422, 'Ảnh nền không hợp lệ.');

        return $this->replaceBackground($find, $body, $request->query->getBoolean('wide'));
    }

    /** Ghi ảnh mới xong mới đổi phiên bản, rồi mới xóa ảnh cũ. [$body] null: gỡ cả hai bản. */
    private function replaceBackground(Closure $find, ?string $body, bool $wide = false): array
    {
        [$s, $old] = DB::transaction(function () use ($find, $body, $wide) {
            $s = $find();
            abort_if($wide && ! $s->background, 409, 'Chưa có ảnh nền.');
            $old = $wide ? array_filter([$s->backgroundPath(wide: true)]) : $s->backgroundPaths();
            $name = $body === null ? null : bin2hex(random_bytes(8));
            if ($wide) {
                $s->background_wide = $name;
            } else {
                $s->background = $name;
                $s->background_wide = null;
            }
            if ($body !== null) {
                $path = $s->backgroundPath($wide);
                File::ensureDirectoryExists(dirname($path));
                abort_unless(@file_put_contents($path, $body) === strlen($body), 507, 'Máy chủ không lưu được ảnh.');
            }
            $s->save();

            return [$s, $old];
        });
        File::delete($old);

        return $s->toApi();
    }
}
