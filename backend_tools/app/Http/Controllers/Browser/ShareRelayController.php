<?php

namespace App\Http\Controllers\Browser;

use App\Http\Controllers\Controller;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\File;

/**
 * Chuyển tiếp tệp giữa hai máy cùng tài khoản khi chúng không nối trực tiếp được (khác mạng).
 * Bên gửi tải lên từng khúc đã mã hóa, bên nhận lấy về và khúc đó bị xóa; máy chủ không đọc được nội dung
 * và không bao giờ giữ cả tệp.
 */
class ShareRelayController extends Controller
{
    /** Khúc lớn nhất (nginx mặc định chặn body trên 1 MB). */
    private const MAX_CHUNK = 1024 * 1024;

    /** Số khúc chờ nhận tối đa của một lượt: bên gửi phải đợi, không làm đầy đĩa. */
    private const MAX_PENDING = 32;

    private const MAX_TRANSFERS = 5;

    private const KEEP_MINUTES = 30;

    public function store(Request $request, string $id, int $n)
    {
        $body = $request->getContent();
        abort_if($body === '' || strlen($body) > self::MAX_CHUNK, 422, 'Khúc dữ liệu không hợp lệ.');
        $dir = $this->dir($request, $id);
        if (! is_dir($dir)) {
            $parent = dirname($dir);
            abort_if(is_dir($parent) && count(File::directories($parent)) >= self::MAX_TRANSFERS, 422, 'Đang gửi quá nhiều lượt cùng lúc.');
            File::ensureDirectoryExists($dir);
        }
        // 409: bên nhận chưa lấy kịp, app chờ rồi gửi lại khúc này.
        abort_if(count(glob("$dir/*.bin")) >= self::MAX_PENDING, 409, 'Bên nhận chưa lấy kịp.');
        // Ghi xong mới đổi tên để bên nhận không đọc phải khúc dở dang.
        $temp = "$dir/$n.".bin2hex(random_bytes(4)).'.tmp';
        abort_unless(file_put_contents($temp, $body) === strlen($body), 507, 'Máy chủ hết dung lượng.');
        rename($temp, "$dir/$n.bin");

        return response()->noContent();
    }

    /** `done`: các khúc trước số này đã ghi xong ở bên nhận, xóa được. 204 = khúc chưa tới. */
    public function show(Request $request, string $id, int $n)
    {
        $dir = $this->dir($request, $id);
        $done = min((int) $request->query('done', 0), $n);
        foreach (glob("$dir/*.bin") ?: [] as $file) {
            if ((int) basename($file, '.bin') < $done) {
                File::delete($file);
            }
        }
        $path = "$dir/$n.bin";

        return is_file($path)
            ? response(file_get_contents($path), 200, ['Content-Type' => 'application/octet-stream'])
            : response()->noContent();
    }

    public function destroy(Request $request, string $id)
    {
        File::deleteDirectory($this->dir($request, $id));

        return response()->noContent();
    }

    /** Dọn lượt gửi dở dang (app bị tắt giữa chừng). */
    public static function prune(): int
    {
        $n = 0;
        foreach (glob(self::root().'/*/*', GLOB_ONLYDIR) ?: [] as $dir) {
            $last = max([filemtime($dir), ...array_map(filemtime(...), glob("$dir/*") ?: [])]);
            if ($last < now()->subMinutes(self::KEEP_MINUTES)->timestamp) {
                File::deleteDirectory($dir);
                $n++;
            }
        }

        return $n;
    }

    private static function root(): string
    {
        return storage_path('app/private/browser-relay');
    }

    /** Thư mục theo tài khoản: máy của tài khoản khác không đọc được. $id đã được route ràng buộc ký tự. */
    private function dir(Request $request, string $id): string
    {
        return self::root()."/{$request->user()->id}/$id";
    }
}
