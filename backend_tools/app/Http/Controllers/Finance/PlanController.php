<?php

namespace App\Http\Controllers\Finance;

use App\Http\Controllers\Controller;
use App\Models\Finance\CreditCard;
use App\Models\Finance\Family;
use App\Models\Finance\Liability;
use App\Models\Finance\LiabilitySchedule;
use App\Models\Finance\YearGoal;
use App\Http\Middleware\EnsureFamilyMember;
use App\Services\Finance\LoanService;
use App\Services\Finance\PlanObligationService;
use App\Services\Finance\ReportService;
use Illuminate\Http\Request;

/** Kế hoạch Thẻ / Vay của tháng (tự tính) và tích "Đã thanh toán". */
class PlanController extends Controller
{
    public function __construct(private PlanObligationService $service) {}

    /**
     * Kế hoạch cuối năm (tháng 12): Còn lại KH, Tích lũy KH, Tổng tài sản KH = Còn lại + Tích lũy.
     * Tính lũy kế theo kế hoạch các tháng nên tự cập nhật khi kế hoạch thay đổi.
     */
    public function year(Request $request, Family $family, ReportService $reports)
    {
        $year = (int) $request->validate(['year' => 'required|integer|min:2000|max:2100'])['year'];
        $remaining = $reports->remainingPlanned($family, $year, 12)['planned'];
        $accumulation = $reports->accumulationPlanned($family, $year, 12)['planned'];

        return [
            'year' => $year,
            'remaining_planned' => $remaining,
            'accumulation_planned' => $accumulation,
            'total_assets_planned' => round($remaining + $accumulation, 2),
        ];
    }

    /**
     * Mục tiêu + ghi chú năm, kèm số thực tế để đánh giá.
     * member_id trống = mục tiêu chung của gia đình; có = mục tiêu riêng của thành viên (thực tế của riêng người đó).
     * Thành viên chỉ được xem của mình → luôn là mục tiêu của chính họ.
     */
    public function goal(Request $request, Family $family, ReportService $reports)
    {
        $data = $request->validate(['year' => 'required|integer|min:2000|max:2100', 'member_id' => 'nullable|integer']);
        $memberId = $this->goalMember($request, $family, $data['member_id'] ?? null);

        return $this->presentGoal($family, (int) $data['year'], $memberId, $reports);
    }

    /** Lưu mục tiêu + ghi chú năm: goals = {metric: số} (bỏ trống chỉ số = không đặt mục tiêu). */
    public function updateGoal(Request $request, Family $family, ReportService $reports)
    {
        $data = $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'member_id' => 'nullable|integer',
            'goals' => 'nullable|array',
            'goals.*' => 'nullable|numeric|min:-9999999999999999|max:9999999999999999',
            'note' => 'nullable|string|max:5000',
        ]);
        $memberId = $this->goalMember($request, $family, $data['member_id'] ?? null);
        // Mục tiêu chung: chỉ chủ hộ / quản trị. Mục tiêu riêng: chính thành viên đó hoặc chủ hộ / quản trị.
        $admin = $request->attributes->get('family_role') !== 'member';
        abort_unless($admin || $memberId === $request->user()->id, 403, 'Bạn chỉ được đặt mục tiêu cho chính mình.');

        $goals = collect($data['goals'] ?? [])->only(YearGoal::METRICS)
            ->reject(fn ($v) => $v === null || $v === '')->map(fn ($v) => round((float) $v, 2))->all();
        $note = trim((string) ($data['note'] ?? ''));
        $row = $family->yearGoals()->where('year', $data['year'])
            ->when($memberId, fn ($q) => $q->where('member_id', $memberId), fn ($q) => $q->whereNull('member_id'))->first()
            ?? $family->yearGoals()->make(['year' => $data['year'], 'member_id' => $memberId]);
        $row->fill(['goals' => $goals ?: null, 'note' => $note === '' ? null : $note])->save();

        return $this->presentGoal($family, (int) $data['year'], $memberId, $reports);
    }

    /** Thành viên đang lọc (null = cả nhà / chung); thành viên chỉ xem của mình → luôn là chính họ. */
    private function goalMember(Request $request, Family $family, $memberId): ?int
    {
        if (EnsureFamilyMember::ownOnly($request)) {
            return $request->user()->id;
        }
        if (empty($memberId)) {
            return null;
        }
        abort_unless($family->memberships()->where('member_id', $memberId)->exists(), 422, 'Thành viên không thuộc gia đình.');

        return (int) $memberId;
    }

    private function presentGoal(Family $family, int $year, ?int $memberId, ReportService $reports): array
    {
        $g = $family->yearGoals()->where('year', $year)
            ->when($memberId, fn ($q) => $q->where('member_id', $memberId), fn ($q) => $q->whereNull('member_id'))->first();

        return [
            'year' => $year,
            'member_id' => $memberId,
            'goals' => (object) ($g?->goals ?? []),
            'note' => $g?->note,
        ] + $reports->yearActuals($family, $year, $memberId);
    }

    public function cards(Request $request, Family $family)
    {
        $p = $this->period($request);

        return $this->service->cards($family, $p['year'], $p['month'], $this->goalMember($request, $family, $request->query('member_id')));
    }

    public function payCard(Request $request, Family $family, CreditCard $creditCard)
    {
        $data = $request->validate($this->payRules());

        return response()->json($this->service->payCard($family, $creditCard, $data['year'], $data['month'], $data), 201);
    }

    public function unpayCard(Request $request, Family $family, CreditCard $creditCard)
    {
        $p = $this->period($request);
        $this->service->unpayCard($creditCard, $p['year'], $p['month']);

        return response()->noContent();
    }

    public function loans(Request $request, Family $family)
    {
        $p = $this->period($request);

        return $this->service->loans($family, $p['year'], $p['month'], $this->goalMember($request, $family, $request->query('member_id')));
    }

    /** Đổi lãi suất khoản vay từ tháng đang xem (chỉ tháng này hoặc cả các tháng tới), tính lại và áp dụng lịch. */
    public function changeLoanRate(Request $request, Family $family, Liability $liability)
    {
        $data = $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
            'annual_rate' => 'required|numeric|min:0|max:100',
            'interest_type' => 'nullable|in:fixed,floating',
            'note' => 'nullable|string|max:255',
            'scope' => 'required|in:month,forward',
        ]);

        return $this->service->changeLoanRate($family, $liability, $data);
    }

    public function payLoan(Request $request, Family $family, Liability $liability, LiabilitySchedule $schedule)
    {
        $data = $request->validate($this->payRules());

        return response()->json($this->service->payLoan($liability, $schedule, $data['year'], $data['month'], $data), 201);
    }

    public function unpayLoan(Request $request, Family $family, Liability $liability, LiabilitySchedule $schedule)
    {
        $p = $this->period($request);
        $this->service->unpayLoan($schedule, $p['year'], $p['month']);

        return response()->noContent();
    }

    /** Kế hoạch trả trước ở một kỳ vay → lịch xem trước (áp dụng ở màn xem trước). */
    public function prepayPlan(Request $request, Family $family, Liability $liability, LiabilitySchedule $schedule, LoanService $loans)
    {
        $data = $request->validate([
            'extra_principal' => 'required|numeric|gt:0',
            'fee_amount' => 'nullable|numeric|min:0',
            'mode' => 'required|in:reduce_payment,reduce_term',
        ]);

        return response()->json($loans->planPrepay($liability, $schedule, $data), 201);
    }

    public function cancelPrepayPlan(Family $family, Liability $liability, LiabilitySchedule $schedule, LoanService $loans)
    {
        return $loans->cancelPrepayPlan($liability, $schedule);
    }

    private function period(Request $request): array
    {
        return $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
        ]);
    }

    private function payRules(): array
    {
        return [
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
            'financial_account_id' => 'required|integer',
            'amount' => 'nullable|numeric|gt:0',
            'transaction_date' => 'nullable|date',
        ];
    }
}
