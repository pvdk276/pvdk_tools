<?php

namespace App\Http\Controllers\Finance;

use App\Http\Controllers\Controller;
use App\Models\Finance\Family;
use App\Models\User;
use App\Services\Finance\FamilyService;
use Illuminate\Http\Request;
use Illuminate\Validation\ValidationException;

class FamilyController extends Controller
{
    public function index(Request $request)
    {
        return Family::whereHas('memberships', fn ($q) => $q->where('member_id', $request->user()->id))
            ->withCount('memberships')
            ->get()
            ->map(fn ($f) => $f->toArray() + ['role' => $f->roleOf($request->user()), 'me' => $request->user()->id]);
    }

    public function store(Request $request, FamilyService $service)
    {
        $data = $request->validate([
            'name' => 'required|string|max:255',
            'base_currency' => 'nullable|string|size:3',
            'month_start_day' => 'nullable|integer|min:1|max:31',
        ]);

        return response()->json($service->create($request->user(), $data), 201);
    }

    public function show(Request $request, Family $family)
    {
        return $family->load('members:id,name,email')->toArray() + [
            'role' => $request->attributes->get('family_role'),
            'me' => $request->user()->id,
        ];
    }

    public function update(Request $request, Family $family)
    {
        $data = $request->validate([
            'name' => 'sometimes|string|max:255',
            'month_start_day' => 'sometimes|integer|min:1|max:31',
        ]);
        if (isset($data['name'])) {
            $family->update(['name' => $data['name']]);
        }
        // Không đổi khoảng ngày các tháng đã qua: lưu lịch sử, áp dụng từ sau tháng hiện tại.
        if (isset($data['month_start_day'])) {
            $family->changeStartDay((int) $data['month_start_day']);
        }

        return $family->fresh()->toArray() + ['role' => $request->attributes->get('family_role'), 'me' => $request->user()->id];
    }

    public function addMember(Request $request, Family $family)
    {
        $data = $request->validate([
            'email' => 'required|email|exists:users,email',
            'role' => 'nullable|in:admin,member',
        ]);
        $user = User::where('email', $data['email'])->first();
        if ($family->roleOf($user)) {
            throw ValidationException::withMessages(['email' => 'Người dùng đã là thành viên.']);
        }
        $family->memberships()->create(['member_id' => $user->id, 'role' => $data['role'] ?? 'member']);

        return $family->load('members:id,name,email');
    }

    public function removeMember(Family $family, User $user)
    {
        abort_if($family->roleOf($user) === 'owner', 422, 'Không thể xóa chủ hộ.');
        $family->memberships()->where('member_id', $user->id)->delete();

        return response()->noContent();
    }
}
