<?php

namespace App\Http\Controllers\Finance;

use App\Http\Middleware\EnsureFamilyMember;
use App\Http\Controllers\Controller;
use App\Models\Finance\Family;
use App\Services\Finance\ReportService;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

class BudgetController extends Controller
{
    public function index(Request $request, Family $family, ReportService $reports)
    {
        $data = $request->validate([
            'type' => 'required|in:expense,income',
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
        ]);

        // Kế hoạch theo danh mục là của chung → thành viên chỉ xem của mình không thấy.
        if (EnsureFamilyMember::ownOnly($request)) {
            return [];
        }

        return $reports->budgetLines($family, $data['type'], $data['year'], $data['month']);
    }

    /** Lưu dự kiến theo danh mục cho kỳ. Thực tế không nhập tay — luôn tổng hợp từ giao dịch. */
    public function upsert(Request $request, Family $family)
    {
        $data = $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
            'items' => 'required|array',
            'items.*.category_id' => 'required|integer',
            'items.*.planned_amount' => 'required|numeric|min:0',
            'items.*.note' => 'nullable|string|max:500',
        ]);
        $period = $family->period($data['year'], $data['month']);
        $validIds = $family->categories()->pluck('id')->all();

        DB::transaction(function () use ($family, $period, $data, $validIds) {
            foreach ($data['items'] as $item) {
                abort_unless(in_array($item['category_id'], $validIds), 422, 'Danh mục không hợp lệ.');
                $family->budgets()->updateOrCreate(
                    ['finance_period_id' => $period->id, 'category_id' => $item['category_id']],
                    ['planned_amount' => $item['planned_amount'], 'note' => $item['note'] ?? null],
                );
            }
        });

        return response()->json(['ok' => true]);
    }

    /** Tích lũy kế hoạch/thực tế của tháng (người dùng tự nhập). */
    public function accumulation(Request $request, Family $family, ReportService $reports)
    {
        $data = $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
            'member_id' => 'nullable|integer',
        ]);
        // Lọc theo thành viên: tài sản và kế hoạch tích lũy giao cho người đó (chỉ xem của mình → luôn là mình).
        $member = \App\Http\Middleware\EnsureFamilyMember::ownOnly($request) ? $request->user()->id : ($data['member_id'] ?? null);
        if ($member) {
            abort_unless($family->memberships()->where('member_id', $member)->exists(), 422, 'Thành viên không thuộc gia đình.');

            return $reports->memberAccumulation($family, $data['year'], $data['month'], (int) $member);
        }

        return $reports->accumulation($family, $data['year'], $data['month']);
    }

    public function updateAccumulation(Request $request, Family $family, ReportService $reports)
    {
        $data = $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
            'planned_amount' => 'nullable|numeric|max:9999999999999999',
            'actual_amount' => 'nullable|numeric|max:9999999999999999',
        ]);
        $family->period($data['year'], $data['month'])->update([
            'accumulation_planned' => $data['planned_amount'] ?? null,
            'accumulation_actual' => $data['actual_amount'] ?? null,
        ]);

        return $reports->accumulation($family, $data['year'], $data['month']);
    }

    /** Sao chép kế hoạch từ tháng trước. */
    public function copyPrevious(Request $request, Family $family)
    {
        $data = $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
        ]);
        $target = $family->period($data['year'], $data['month']);
        $prevDate = now()->setDate($data['year'], $data['month'], 1)->subMonthNoOverflow();
        $source = $family->period($prevDate->year, $prevDate->month);

        $count = 0;
        DB::transaction(function () use ($family, $source, $target, &$count) {
            foreach ($family->budgets()->where('finance_period_id', $source->id)->get() as $b) {
                $family->budgets()->firstOrCreate(
                    ['finance_period_id' => $target->id, 'category_id' => $b->category_id],
                    ['planned_amount' => $b->planned_amount, 'note' => $b->note],
                );
                $count++;
            }
        });

        return ['copied' => $count];
    }
}
