<?php

namespace App\Http\Controllers\Browser;

use App\Http\Controllers\Controller;
use App\Models\Browser\BrowserPassword;
use App\Models\Browser\BrowserPasswordVault;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

/**
 * Đồng bộ mật khẩu đã lưu của app_browser. Nội dung mã hóa đầu cuối: máy chủ chỉ cất và trả lại.
 * Mỗi kho có mã riêng; máy còn dùng khóa của kho cũ (đã bị xóa) sẽ nhận 409 thay vì ghi lẫn vào kho mới.
 */
class PasswordController extends Controller
{
    private const MAX = 2000;

    public function index(Request $request)
    {
        $userId = $request->user()->id;

        return DB::transaction(fn () => [
            'vault' => BrowserPasswordVault::where('user_id', $userId)->first()?->toApi(),
            'passwords' => BrowserPassword::where('user_id', $userId)->orderBy('id')->get(['uid', 'data']),
        ]);
    }

    /** Tạo kho, hoặc đổi mật khẩu đồng bộ của chính kho đó. */
    public function saveVault(Request $request)
    {
        $data = $request->validate([
            'id' => ['required', 'string', 'regex:/^[0-9a-f]{32}$/'],
            'salt' => 'required|string|max:64',
            'key' => 'required|string|max:255',
        ]);
        // Hai máy cùng bật một lúc: chỉ một máy tạo được, máy kia nhận kho đã có và bị 409.
        $v = BrowserPasswordVault::createOrFirst(
            ['user_id' => $request->user()->id],
            ['vault' => $data['id'], 'salt' => $data['salt'], 'wrapped_key' => $data['key']],
        );
        self::check($v, $data['id']);
        $v->update(['salt' => $data['salt'], 'wrapped_key' => $data['key']]);

        return ['vault' => $v->toApi()];
    }

    /** Xóa kho cùng mọi mật khẩu trong đó (quên mật khẩu đồng bộ, hoặc không muốn đồng bộ nữa). */
    public function destroyVault(Request $request)
    {
        $userId = $request->user()->id;
        DB::transaction(function () use ($userId) {
            BrowserPasswordVault::where('user_id', $userId)->lockForUpdate()->first()?->delete();
            BrowserPassword::where('user_id', $userId)->delete();
        });

        return response()->noContent();
    }

    /** Ghi và xóa một lượt nhiều mục. */
    public function sync(Request $request)
    {
        $data = $request->validate([
            'vault' => 'required|string|size:32',
            'save' => 'present|array|max:100',
            'save.*.uid' => ['required', 'string', 'distinct', 'regex:/^[0-9a-f]{64}$/'],
            'save.*.data' => 'required|string|max:8000',
            'delete' => 'present|array|max:100',
            'delete.*' => ['required', 'string', 'regex:/^[0-9a-f]{64}$/'],
        ]);
        $userId = $request->user()->id;
        DB::transaction(function () use ($data, $userId) {
            self::check(BrowserPasswordVault::where('user_id', $userId)->lockForUpdate()->first(), $data['vault']);
            if ($data['delete']) {
                BrowserPassword::where('user_id', $userId)->whereIn('uid', $data['delete'])->delete();
            }
            if ($data['save']) {
                BrowserPassword::upsert(
                    array_map(fn ($p) => ['user_id' => $userId, 'uid' => $p['uid'], 'data' => $p['data']], $data['save']),
                    ['user_id', 'uid'],
                    ['data'],
                );
                abort_if(BrowserPassword::where('user_id', $userId)->count() > self::MAX, 422, 'Tối đa '.self::MAX.' mật khẩu.');
            }
        });

        return response()->noContent();
    }

    private static function check(?BrowserPasswordVault $v, string $id): void
    {
        abort_unless($v && hash_equals($v->vault, $id), 409, 'Kho mật khẩu trên tài khoản đã thay đổi, hãy nhập lại mật khẩu đồng bộ.');
    }
}
