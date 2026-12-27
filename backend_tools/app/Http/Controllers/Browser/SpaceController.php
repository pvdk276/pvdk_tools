<?php

namespace App\Http\Controllers\Browser;

use App\Http\Controllers\Controller;
use App\Models\Browser\BrowserBookmark;
use App\Models\Browser\BrowserSpace;
use App\Models\User;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\File;

/** Danh sách space theo tài khoản. Mật khẩu của space nằm trong kho mã hóa đầu cuối nên máy chủ không thấy. */
class SpaceController extends Controller
{
    use HandlesBackground;

    private const MAX = 10;

    public function index(Request $request)
    {
        return ['spaces' => BrowserSpace::where('user_id', $request->user()->id)->orderBy('id')->get()->map->toApi()->values()];
    }

    /** Tạo hoặc sửa; mã do app sinh để tạo được cả khi mất mạng. */
    public function save(Request $request, string $uid)
    {
        $data = $request->validate([
            'name' => 'required|string|max:40',
            'icon' => ['required', 'string', 'max:30', 'regex:/^[a-z_]+$/'],
            'color' => 'required|integer|between:0,16777215',
            'widget' => ['sometimes', 'nullable', ...BrowserSpace::WIDGET],
        ]);
        $userId = $request->user()->id;

        return DB::transaction(function () use ($data, $userId, $uid) {
            User::whereKey($userId)->lockForUpdate()->first();
            $s = BrowserSpace::firstOrNew(['user_id' => $userId, 'uid' => $uid]);
            abort_if(! $s->exists && BrowserSpace::where('user_id', $userId)->count() >= self::MAX, 422, 'Tối đa '.self::MAX.' space.');
            $s->fill($data)->save();

            return ['space' => $s->toApi()];
        });
    }

    /** Yêu thích chuyển sang space Chung, trong thư mục mang tên space; mật khẩu do app tự chuyển vì máy chủ không đọc được. */
    public function destroy(Request $request, string $uid)
    {
        $userId = $request->user()->id;
        $files = DB::transaction(function () use ($userId, $uid) {
            $s = BrowserSpace::where('user_id', $userId)->where('uid', $uid)->lockForUpdate()->first();
            if (! $s) {
                return [];
            }
            $mine = fn () => BrowserBookmark::where('user_id', $userId)->where('space', $uid);
            // Trang đã có sẵn trong space Chung thì giữ bản ở đó.
            $mine()->whereIn('url_hash', BrowserBookmark::where('user_id', $userId)->where('space', '')->pluck('url_hash'))->delete();
            $mine()->update(['space' => '', 'folder' => $s->name]);
            $s->delete();

            return $s->backgroundPaths();
        });
        File::delete($files);

        return response()->noContent();
    }

    public function background(Request $request, string $uid)
    {
        return $this->sendBackground($request, $this->find($request, $uid));
    }

    public function saveBackground(Request $request, string $uid)
    {
        return $this->storeBackground($request, fn () => $this->find($request, $uid, lock: true));
    }

    public function destroyBackground(Request $request, string $uid)
    {
        return $this->replaceBackground(fn () => $this->find($request, $uid, lock: true), null);
    }

    private function find(Request $request, string $uid, bool $lock = false): BrowserSpace
    {
        $s = BrowserSpace::where('user_id', $request->user()->id)->where('uid', $uid)->when($lock, fn ($q) => $q->lockForUpdate())->first();
        abort_unless($s, 404, 'Không tìm thấy space.');

        return $s;
    }
}
