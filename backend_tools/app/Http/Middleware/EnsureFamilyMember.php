<?php

namespace App\Http\Middleware;

use App\Models\Finance\Family;
use Closure;
use Illuminate\Http\Request;

/**
 * Mọi dữ liệu tài chính scope theo family; người dùng phải là thành viên.
 * Dùng `family.member:admin` để yêu cầu quyền owner/admin.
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

        $request->attributes->set('family_role', $role);

        return $next($request);
    }
}
