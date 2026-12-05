<?php

namespace App\Http\Middleware;

use App\Models\Finance\Family;
use Closure;
use Illuminate\Support\Facades\Cache;
use Illuminate\Http\Request;

/**
 * Mọi dữ liệu tài chính scope theo family; người dùng phải là thành viên.
 * Dùng `family.member:admin` để yêu cầu quyền owner/admin, `family.member:owner` để chỉ chủ hộ.
 */
class EnsureFamilyMember
{
    public function handle(Request $request, Closure $next, ?string $level = null)
    {
        $family = $request->route('family');
        $family = $family instanceof Family ? $family : Family::find($family);
        abort_unless($family, 404);

        $role = $family->roleOf($request->user());
        abort_unless($role !== null, 403, 'Bạn không phải thành viên của gia đình này.');
        if ($level === 'admin') {
            abort_unless(in_array($role, ['owner', 'admin'], true), 403, 'Chỉ chủ hộ/quản trị được thực hiện.');
        }
        if ($level === 'owner') {
            abort_unless($role === 'owner', 403, 'Chỉ chủ hộ được thực hiện.');
        }

        $request->attributes->set('family_role', $role);

        $response = $next($request);

        // Có thao tác ghi thành công → đổi phiên bản dữ liệu, các báo cáo cache (timeline) tự hết hiệu lực.
        if (! $request->isMethodSafe() && $response->isSuccessful()) {
            Cache::forever(self::versionKey($family->id), (string) microtime(true));
        }

        return $response;
    }

    /** Khóa phiên bản dữ liệu tài chính của gia đình (dùng làm một phần khóa cache báo cáo). */
    public static function versionKey(int $familyId): string
    {
        return "finance:family:{$familyId}:version";
    }
}
