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

        $membership = $family->memberships()->where('member_id', $request->user()->id)->first(['role', 'can_view_family']);
        $role = $membership?->role;
        abort_unless($role !== null, 403, 'Bạn không phải thành viên của gia đình này.');
        if ($level === 'admin') {
            abort_unless(in_array($role, ['owner', 'admin'], true), 403, 'Chỉ chủ hộ/quản trị được thực hiện.');
        }
        if ($level === 'owner') {
            abort_unless($role === 'owner', 403, 'Chỉ chủ hộ được thực hiện.');
        }

        $request->attributes->set('family_role', $role);
        // Thành viên bị giới hạn chỉ xem dữ liệu của mình (chủ hộ cài đặt); chủ hộ / quản trị luôn xem toàn bộ.
        $request->attributes->set('family_view_all', $role !== 'member' || (bool) $membership->can_view_family);

        $response = $next($request);

        // Có thao tác ghi thành công → đổi phiên bản dữ liệu, các báo cáo cache (timeline) tự hết hiệu lực.
        // Trợ lý AI dùng POST nhưng chỉ đọc → bỏ qua.
        if (! $request->isMethodSafe() && $response->isSuccessful() && ! $request->routeIs('finance.ai.*')) {
            Cache::forever(self::versionKey($family->id), (string) microtime(true));
        }

        return $response;
    }

    /** Người dùng hiện tại chỉ được xem dữ liệu của mình (thành viên bị chủ hộ giới hạn). */
    public static function ownOnly(Request $request): bool
    {
        return $request->attributes->get('family_view_all') === false;
    }

    /** Khóa phiên bản dữ liệu tài chính của gia đình (dùng làm một phần khóa cache báo cáo). */
    public static function versionKey(int $familyId): string
    {
        return "finance:family:{$familyId}:version";
    }
}
