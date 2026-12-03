<?php

namespace App\Http\Controllers\Finance;

use App\Http\Controllers\Controller;
use App\Models\Finance\Family;
use App\Services\Finance\ReportService;
use Illuminate\Http\Request;

class ReportController extends Controller
{
    public function __construct(private ReportService $reports) {}

    public function dashboard(Request $request, Family $family)
    {
        $year = $request->integer('year', now()->year);
        $month = $request->integer('month', now()->month);

        return $this->reports->dashboard($family, $year, $month);
    }

    public function period(Request $request, Family $family)
    {
        $data = $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'nullable|integer|min:1|max:12',
        ]);
        // Năm tài chính = tháng 1 → tháng 12 theo ngày bắt đầu tháng của gia đình.
        $start = $family->periodRange($data['year'], $data['month'] ?? 1)[0];
        $end = $family->periodRange($data['year'], $data['month'] ?? 12)[1];

        $report = $this->reports->periodReport($family, $start, $end);
        if (! isset($data['month'])) {
            $report['monthly'] = $this->reports->trend($family, $data['year'], 12, 12);
        }

        return $report;
    }

    /** Báo cáo năm: kế hoạch – thực tế – chênh lệch (năm quá khứ hoặc tương lai). */
    public function year(Request $request, Family $family)
    {
        $data = $request->validate(['year' => 'required|integer|min:2000|max:2100']);

        return $this->reports->yearReport($family, $data['year']);
    }

    public function netWorth(Family $family)
    {
        return $this->reports->netWorth($family);
    }
}
