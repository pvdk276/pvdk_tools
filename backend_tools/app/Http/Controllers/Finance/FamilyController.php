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
            ->map(fn ($f) => $f->toArray() + [
                'role' => $f->roleOf($request->user()),
                'me' => $request->user()->id,
                // Giao diện của mình ở hộ này (màu icon hộ theo màu đã chọn).
                'appearance' => $this->membership($f, $request)?->appearance,
            ]);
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
            'can_view_family' => $request->attributes->get('family_view_all', true),
            'appearance' => $this->membership($family, $request)?->appearance,
        ];
    }

    /** Giao diện của người dùng ở hộ này (kèm ảnh nền). */
    public function appearance(Request $request, Family $family)
    {
        $m = $this->membership($family, $request);

        return ['appearance' => $m?->appearance, 'hero_image' => $m?->hero_image];
    }

    /**
     * Lưu giao diện của người dùng ở hộ này. Chỉ đổi khóa được gửi; hero_image = null → bỏ ảnh, không gửi → giữ.
     */
    public function updateAppearance(Request $request, Family $family)
    {
        $data = $request->validate([
            'appearance' => 'sometimes|array',
            'appearance.theme_color' => 'nullable|integer|min:0|max:4294967295',
            'appearance.theme_mode' => 'nullable|in:system,light,dark',
            'appearance.hero_style' => 'nullable|string|max:20',
            'appearance.hero_overlay' => 'nullable|numeric|min:0|max:1',
            'appearance.hero_align_x' => 'nullable|numeric|min:-1|max:1',
            'appearance.hero_align_y' => 'nullable|numeric|min:-1|max:1',
            'appearance.hero_zoom' => 'nullable|numeric|min:1|max:4',
            // JPG base64 đã thu nhỏ trên máy (≤ ~1.5 MB).
            'hero_image' => 'sometimes|nullable|string|max:2000000',
        ]);
        $m = $this->membership($family, $request);
        abort_unless($m, 403);
        $values = [];
        if (array_key_exists('appearance', $data)) {
            $keys = ['theme_color', 'theme_mode', 'hero_style', 'hero_overlay', 'hero_align_x', 'hero_align_y', 'hero_zoom'];
            $values['appearance'] = array_merge($m->appearance ?? [], array_intersect_key($data['appearance'], array_flip($keys)));
        }
        if (array_key_exists('hero_image', $data)) {
            abort_if($data['hero_image'] !== null && base64_decode($data['hero_image'], true) === false, 422, 'Ảnh không hợp lệ.');
            $values['hero_image'] = $data['hero_image'];
        }
        $m->update($values);

        return ['appearance' => $m->appearance];
    }

    private function membership(Family $family, Request $request): ?\App\Models\Finance\FamilyMember
    {
        return $family->memberships()->where('member_id', $request->user()->id)->first();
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

    /** Xóa gia đình (chỉ chủ hộ): xóa mềm, dữ liệu vẫn giữ trong CSDL nhưng không ai truy cập được nữa. */
    public function destroy(Request $request, Family $family)
    {
        $data = $request->validate(['name' => 'required|string']);
        if (trim($data['name']) !== trim($family->name)) {
            throw ValidationException::withMessages(['name' => 'Tên gia đình nhập lại không khớp.']);
        }
        $family->delete();

        return response()->noContent();
    }

    /** Ghi chú của các tháng tài chính (chỉ tháng có ghi chú). */
    public function notes(Family $family)
    {
        return $family->periods()->whereNotNull('note')->where('note', '!=', '')
            ->orderBy('year')->orderBy('month')->get(['year', 'month', 'note']);
    }

    /** Lưu ghi chú cho một tháng tài chính; bỏ trống = xóa ghi chú. */
    public function updateNote(Request $request, Family $family)
    {
        $data = $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
            'note' => 'nullable|string|max:5000',
        ]);
        $note = trim((string) ($data['note'] ?? ''));
        $family->period($data['year'], $data['month'])->update(['note' => $note === '' ? null : $note]);

        return ['year' => $data['year'], 'month' => $data['month'], 'note' => $note === '' ? null : $note];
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

    /** Chủ hộ cài đặt thành viên được xem toàn bộ gia đình hay chỉ dữ liệu của mình. */
    public function updateMember(Request $request, Family $family, User $user)
    {
        $data = $request->validate(['can_view_family' => 'required|boolean']);
        $membership = $family->memberships()->where('member_id', $user->id)->firstOrFail();
        abort_if($membership->role !== 'member', 422, 'Chủ hộ / quản trị luôn xem được toàn bộ gia đình.');
        $membership->update(['can_view_family' => $data['can_view_family']]);

        return $family->load('members:id,name,email');
    }

    public function removeMember(Family $family, User $user)
    {
        abort_if($family->roleOf($user) === 'owner', 422, 'Không thể xóa chủ hộ.');
        $family->memberships()->where('member_id', $user->id)->delete();
        // Kế hoạch đang giao cho người này trở thành kế hoạch chung.
        $family->recurringExpenses()->withTrashed()->where('assignee_id', $user->id)->update(['assignee_id' => null]);
        $family->planItems()->where('assignee_id', $user->id)->update(['assignee_id' => null]);
        $family->expenseGroups()->withTrashed()->where('assignee_id', $user->id)->update(['assignee_id' => null]);
        $family->liabilities()->withTrashed()->where('assignee_id', $user->id)->update(['assignee_id' => null]);
        $family->assets()->withTrashed()->where('assignee_id', $user->id)->update(['assignee_id' => null]);

        return response()->noContent();
    }
}
