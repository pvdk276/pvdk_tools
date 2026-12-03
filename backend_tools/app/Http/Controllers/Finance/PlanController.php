<?php

namespace App\Http\Controllers\Finance;

use App\Http\Controllers\Controller;
use App\Models\Finance\CreditCard;
use App\Models\Finance\Family;
use App\Models\Finance\Liability;
use App\Models\Finance\LiabilitySchedule;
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
