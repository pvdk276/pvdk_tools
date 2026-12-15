<?php

namespace App\Http\Controllers\Finance;

use App\Http\Controllers\Controller;
use App\Models\Finance\Family;
use App\Services\Finance\ReportService;
use App\Http\Middleware\EnsureFamilyMember;
use Illuminate\Http\Request;

class ReportController extends Controller
{
    public function __construct(private ReportService $reports) {}

    public function dashboard(Request $request, Family $family)
    {
        $year = $request->integer('year', now()->year);
        $month = $request->integer('month', now()->month);
        // Lọc theo thành viên (member_id): chỉ nhận thành viên của gia đình.
        $memberId = $request->integer('member_id') ?: null;
        // Thành viên chỉ được xem của mình → luôn lọc theo chính họ.
        if (EnsureFamilyMember::ownOnly($request)) {
            $memberId = $request->user()->id;
        }
        abort_if($memberId && ! $family->memberships()->where('member_id', $memberId)->exists(), 422, 'Thành viên không thuộc gia đình.');

        return $this->reports->dashboard($family, $year, $month, $memberId);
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

    /**
     * Timeline tóm tắt kế hoạch / thực tế 12 tháng tài chính của một năm.
     * Cache 24h theo năm; tự hết hiệu lực khi dữ liệu gia đình thay đổi; refresh=1 → tính lại ngay.
     */
    public function timeline(Request $request, Family $family)
    {
        $data = $request->validate([
            'year' => 'required|integer|min:2000|max:2100', 'refresh' => 'nullable|boolean', 'member_id' => 'nullable|integer',
        ]);
        // Lọc theo thành viên: chỉ phần của người đó (chỉ xem của mình → luôn là mình).
        $member = \App\Http\Middleware\EnsureFamilyMember::ownOnly($request) ? $request->user()->id : ($data['member_id'] ?? null);
        if ($member) {
            abort_unless($family->memberships()->where('member_id', $member)->exists(), 422, 'Thành viên không thuộc gia đình.');
        }

        return $this->reports->cachedTimeline($family, $data['year'], $request->boolean('refresh'), $member ? (int) $member : null);
    }

    public function categoryBreakdown(Request $request, Family $family)
    {
        $data = $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
            'member_id' => 'nullable|integer',
        ]);
        $member = EnsureFamilyMember::ownOnly($request) ? $request->user()->id : ($data['member_id'] ?? null);
        if ($member) {
            abort_unless($family->memberships()->where('member_id', $member)->exists(), 422, 'Thành viên không thuộc gia đình.');
        }

        return $this->reports->categoryBreakdown($family, $data['year'], $data['month'], $member ? (int) $member : null);
    }

    public function netWorth(Family $family)
    {
        return $this->reports->netWorth($family);
    }
}
