<?php

namespace App\Http\Controllers\Finance;

use App\Http\Controllers\Controller;
use App\Models\Finance\Family;
use App\Models\Finance\FamilyMember;
use App\Models\Finance\RemainingItem;
use App\Services\Finance\RemainingService;
use App\Services\Finance\ReportService;
use Illuminate\Http\Request;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;

/** "Còn lại": kế hoạch tự tính / sửa tay; thực tế tự tính lũy kế (đầu tháng + Thu − Chi − gốc vay − tích lũy) hoặc nhập tay. */
class RemainingController extends Controller
{
    public function index(Request $request, Family $family, RemainingService $service)
    {
        $data = $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
        ]);

        return $service->forPeriod($family, $data['year'], $data['month']);
    }

    /** Còn lại kế hoạch (tự tính) = Còn lại đầu tháng + Thu kế hoạch − Chi kế hoạch; kèm Còn lại thực tế = (Thu + tháng trước) − Chi. */
    public function plan(Request $request, Family $family, ReportService $reports)
    {
        $data = $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
            'member_id' => 'nullable|integer',
        ]);
        // Lọc theo thành viên: Còn lại của riêng người đó (chỉ xem của mình → luôn là mình). Không có số sửa / nhập tay.
        $member = \App\Http\Middleware\EnsureFamilyMember::ownOnly($request) ? $request->user()->id : ($data['member_id'] ?? null);
        if ($member) {
            abort_unless($family->memberships()->where('member_id', $member)->exists(), 422, 'Thành viên không thuộc gia đình.');
            $plan = $reports->memberRemainingPlanned($family, $data['year'], $data['month'], (int) $member);
            $actual = $reports->memberRemainingActual($family, $data['year'], $data['month'], (int) $member);

            return $plan + ['member_id' => (int) $member, 'computed' => $plan['planned'], 'planned_input' => null,
                'actual' => $actual + ['computed' => $actual['actual'], 'actual_input' => null]];
        }

        return $reports->remainingPlanned($family, $data['year'], $data['month'])
            + ['actual' => $reports->remainingActual($family, $data['year'], $data['month'])];
    }

    /** Chi tiết dòng Chi / Thu / Tích lũy của Còn lại: từng khoản KH − TT. */
    public function detail(Request $request, Family $family, ReportService $reports)
    {
        $data = $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
            'kind' => 'required|in:expense,income,saving',
        ]);

        return $reports->remainingDetail($family, $data['year'], $data['month'], $data['kind']);
    }

    /** Sửa kế hoạch Còn lại cuối tháng (kể cả tháng trước); null = tự tính. Các tháng sau lấy số này làm đầu kỳ. */
    public function updatePlan(Request $request, Family $family, ReportService $reports)
    {
        $data = $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
            'planned_amount' => 'nullable|numeric|min:-9999999999999999|max:9999999999999999',
        ]);
        $family->period($data['year'], $data['month'])->update(['remaining_planned' => $data['planned_amount'] ?? null]);

        return $reports->remainingPlanned($family, $data['year'], $data['month']);
    }

    /**
     * Nhập tay Còn lại thực tế cuối tháng tài chính: tạo giao dịch "Chênh lệch" (+ thu / − chi) = số nhập − số hiện tại
     * qua ví đầu tiên, để Còn lại thực tế và tổng số dư ví cùng khớp số mới. amount = null → không đổi gì
     * (chỉ xóa số nhập tay kiểu cũ nếu còn). Tham số adjust được bỏ qua.
     */
    public function updateActual(Request $request, Family $family, ReportService $reports)
    {
        $data = $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
            'amount' => 'nullable|numeric|min:-9999999999999999|max:9999999999999999',
            'adjust' => 'nullable|boolean',
            'member_id' => 'nullable|integer',
        ]);
        [$year, $month] = [$data['year'], $data['month']];
        // Thành viên (role member) chỉ sửa được Còn lại của chính mình, không sửa số chung của gia đình.
        if ($request->attributes->get('family_role') === 'member') {
            $data['member_id'] = $request->user()->id;
        }
        if (! empty($data['member_id'])) {
            return $this->adjustMember($request, $family, $year, $month, (int) $data['member_id'], $data['amount'] ?? null);
        }
        $period = $family->period($year, $month);

        DB::transaction(function () use ($family, $period, $data, $year, $month, $reports) {
            // Số nhập tay cũ (không còn dùng): Còn lại thực tế luôn = tổng số dư ví.
            $period->update(['remaining_actual' => null]);
            if ($data['amount'] === null) {
                return;
            }
            $diff = round((float) $data['amount'] - $reports->remainingActual($family, $year, $month)['actual'], 2);
            if (abs($diff) < 0.005) {
                return;
            }
            // Ghi qua ví hoạt động của chính người sửa (không có thì ví đầu tiên của gia đình)
            // để số dư ví và Còn lại thực tế cùng đổi.
            $account = $family->accounts()->where('status', 'active')
                ->orderByRaw('CASE WHEN user_id = ? THEN 0 ELSE 1 END', [auth()->id()])->orderBy('id')->first();
            abort_unless($account, 422, 'Chưa có tài khoản tiền để ghi chênh lệch.');
            $this->createAdjustment($family, $year, $month, $diff, $account);
        });

        // Phiên bản mới (không dùng cache của lần tính trước khi tạo giao dịch chênh lệch).
        return app(ReportService::class)->remainingActual($family, $year, $month);
    }

    /**
     * Còn lại thực tế của một thành viên: chính người đó hoặc chủ hộ sửa được; luôn tạo giao dịch "Chênh lệch"
     * (người thực hiện = thành viên, qua ví đầu tiên của họ) để Còn lại tự tính khớp số nhập.
     */
    private function adjustMember(Request $request, Family $family, int $year, int $month, int $member, $amount)
    {
        abort_unless(
            $member === (int) auth()->id()
                || ($request->attributes->get('family_role') === 'owner'
                    && FamilyMember::where('family_id', $family->id)->where('member_id', $member)->exists()),
            403, 'Chỉ chủ hộ hoặc chính thành viên được sửa Còn lại thực tế của thành viên.');
        abort_if($amount === null, 422, 'Nhập số Còn lại thực tế.');
        $diff = round((float) $amount - app(ReportService::class)->memberRemainingActual($family, $year, $month, $member)['actual'], 2);
        if (abs($diff) >= 0.005) {
            $account = $family->accounts()->where('status', 'active')->where('user_id', $member)->orderBy('id')->first();
            abort_unless($account, 422, 'Thành viên chưa có tài khoản tiền để ghi chênh lệch.');
            DB::transaction(fn () => $this->createAdjustment($family, $year, $month, $diff, $account, $member));
        }
        $actual = app(ReportService::class)->memberRemainingActual($family, $year, $month, $member);

        return $actual + ['computed' => $actual['actual'], 'actual_input' => null];
    }

    /** Lưu số nhập tay (thực tế; kế hoạch tự tính nên bỏ qua); trường không gửi giữ nguyên, gửi null = chuyển từ tháng trước. */
    public function upsert(Request $request, Family $family, RemainingService $service)
    {
        $data = $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
            'items' => 'required|array',
            'items.*.remaining_item_id' => 'required|integer',
            'items.*.planned_amount' => 'nullable|numeric',
            'items.*.actual_amount' => 'nullable|numeric',
            'items.*.note' => 'nullable|string|max:500',
        ]);
        // validate() bỏ các khóa không gửi lên → giữ phân biệt "không gửi" và "gửi null".
        $items = collect($request->input('items'))->map(fn ($i) => collect($i)
            ->only(['remaining_item_id', 'actual_amount', 'note'])->all())->all();
        $service->save($family, $data['year'], $data['month'], $items);

        return response()->json(['ok' => true]);
    }

    public function storeItem(Request $request, Family $family)
    {
        $data = $request->validate(['name' => 'required|string|max:100']);
        $data['sort_order'] = (int) $family->remainingItems()->max('sort_order') + 1;

        return response()->json($family->remainingItems()->create($data), 201);
    }

    public function updateItem(Request $request, Family $family, RemainingItem $remainingItem)
    {
        $remainingItem->update($request->validate([
            'name' => 'sometimes|string|max:100',
            'is_hidden' => 'sometimes|boolean',
        ]));

        return $remainingItem;
    }

    /** Giao dịch "Chênh lệch Còn lại" (+ thu / − chi) qua ví cho trước (nếu có). */
    private function createAdjustment(Family $family, int $year, int $month, float $diff, $account, ?int $performer = null): void
    {
        $kind = $diff > 0 ? 'income' : 'expense';
        $category = $family->categories()->firstOrCreate(['type' => $kind, 'name' => 'Chênh lệch'], ['icon' => 'tune']);
        [$start, $end] = $family->periodRange($year, $month);
        $today = CarbonImmutable::today();
        $date = $today->betweenIncluded($start, $end) ? $today : ($today->lessThan($start) ? $start : $end);
        $tx = $family->transactions()->create([
            'kind' => $kind,
            'expense_nature' => $kind === 'expense' ? 'consumption' : null,
            'category_id' => $category->id,
            'transaction_date' => $date->toDateString(),
            'report_date' => $date->toDateString(),
            'description' => 'Chênh lệch Còn lại',
            'amount' => abs($diff),
            'payment_method' => $account ? 'bank' : 'other',
            'financial_account_id' => $account?->id,
            'status' => 'confirmed',
            'confirmed_at' => now(),
            'paid_at' => $kind === 'expense' ? now() : null,
            'paid_deduct_account' => $kind === 'expense' && $account !== null,
            'performed_by' => $performer ?? auth()->id(),
            'note' => 'Tạo khi nhập tay Còn lại thực tế',
        ]);
        if ($account) {
            app(\App\Services\Finance\LedgerService::class)->post(
                $account, $kind === 'expense' ? -abs($diff) : abs($diff), $date->toDateString(), $kind, $tx, 'Chênh lệch Còn lại');
        }
    }
}
