<?php

namespace App\Http\Controllers\Browser;

use App\Http\Controllers\Controller;
use App\Http\Controllers\Finance\FamilyController as FinanceFamilyController;
use App\Models\App;
use App\Models\Finance\Family;
use App\Models\User;
use App\Services\Finance\FamilyService;
use App\Support\CurrentApp;
use Illuminate\Http\Request;
use Illuminate\Validation\ValidationException;

/** Gia đình trong app_browser: cùng một hộ với app Finance, ở đây chỉ dùng để chia sẻ quyền điều khiển TV. */
class FamilyController extends Controller
{
    public function index(Request $request)
    {
        $me = $request->user()->id;

        return [
            'me' => $me,
            'families' => Family::whereHas('memberships', fn ($q) => $q->where('member_id', $me))
                ->with('members:id,name,email')->orderBy('id')->get()
                ->map(fn (Family $f) => [
                    'id' => $f->id,
                    'name' => $f->name,
                    'role' => $f->members->firstWhere('id', $me)?->pivot->role,
                    'members' => $f->members->map(fn (User $u) => [
                        'id' => $u->id, 'name' => $u->name, 'email' => $u->email, 'role' => $u->pivot->role,
                    ])->values(),
                ]),
        ];
    }

    public function store(Request $request, FamilyService $service)
    {
        $data = $request->validate(['name' => 'required|string|max:255']);
        // Hộ và dữ liệu mặc định đi kèm thuộc app Finance, mở app đó lên là dùng được.
        app(CurrentApp::class)->set(App::where('code', 'finance')->firstOrFail());
        $service->create($request->user(), $data);

        return $this->index($request);
    }

    /** Thêm từ đây thì người mới chỉ xem được dữ liệu tài chính của chính họ; chủ hộ mở thêm quyền trong app Finance. */
    public function addMember(Request $request, Family $family)
    {
        $data = $request->validate(
            ['email' => 'required|email|exists:users,email'],
            ['email.exists' => 'Email này chưa có tài khoản. Người đó cần đăng ký trước.'],
        );
        $user = User::where('email', $data['email'])->firstOrFail();
        if ($family->roleOf($user)) {
            throw ValidationException::withMessages(['email' => 'Người này đã ở trong gia đình.']);
        }
        app(CurrentApp::class)->set(App::where('code', 'finance')->firstOrFail());
        $family->memberships()->create(['member_id' => $user->id, 'role' => 'member', 'can_view_family' => false]);

        return $this->index($request);
    }

    /** Chủ hộ / quản trị xóa thành viên, hoặc thành viên tự rời. */
    public function removeMember(Request $request, Family $family, User $user)
    {
        $role = $request->attributes->get('family_role');
        abort_unless($user->id === $request->user()->id || in_array($role, ['owner', 'admin'], true), 403, 'Chỉ chủ hộ/quản trị được thực hiện.');
        app(FinanceFamilyController::class)->removeMember($family, $user);

        return $this->index($request);
    }
}
