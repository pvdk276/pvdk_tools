<?php

namespace App\Http\Controllers\Finance;

use App\Http\Controllers\Controller;
use App\Models\Finance\CreditCard;
use App\Models\Finance\Family;
use App\Models\Finance\Liability;
use App\Models\Finance\LiabilitySchedule;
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

    public function cards(Request $request, Family $family)
    {
        $p = $this->period($request);

        return $this->service->cards($family, $p['year'], $p['month']);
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

        return $this->service->loans($family, $p['year'], $p['month']);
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
