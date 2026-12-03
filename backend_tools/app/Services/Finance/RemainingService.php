<?php

namespace App\Services\Finance;

use App\Models\Finance\Family;
use Illuminate\Support\Facades\DB;

/**
 * "Còn lại" lũy kế theo tháng (mục 18.1).
 *
 * Mỗi mục còn lại, mỗi tháng:
 *  - Kế hoạch  = số nhập tay của tháng, nếu không nhập thì chuyển từ kế hoạch tháng trước.
 *  - Thực tế   = (số nhập tay của tháng, nếu không nhập thì thực tế cuối tháng trước)
 *                − các khoản tích "Đã thanh toán" trong tháng.
 *
 * remaining_records.actual_amount lưu số nhập tay TRƯỚC khi trừ các khoản đã thanh toán của tháng,
 * để sửa tháng trước hoặc bỏ tích luôn lan đúng sang các tháng sau. null = chuyển từ tháng trước.
 */
class RemainingService
{
    /**
     * @return array<int, array{remaining_item_id:int, name:string, is_hidden:bool, planned_amount:?float,
     *   actual_amount:?float, planned_carried:bool, actual_carried:bool, paid_deducted:float, note:?string}>
     */
    public function forPeriod(Family $family, int $year, int $month): array
    {
        $target = $year * 12 + $month;

        $records = DB::table('remaining_records')
            ->join('finance_periods', 'finance_periods.id', '=', 'remaining_records.finance_period_id')
            ->where('remaining_records.family_id', $family->id)
            ->whereRaw('finance_periods.year * 12 + finance_periods.month <= ?', [$target])
            ->get(['remaining_records.remaining_item_id as item', 'finance_periods.year', 'finance_periods.month',
                'remaining_records.planned_amount', 'remaining_records.actual_amount', 'remaining_records.note'])
            ->groupBy('item')
            ->map(fn ($rows) => $rows->keyBy(fn ($r) => $r->year * 12 + $r->month));

        $deductions = DB::table('budgets')
            ->join('finance_periods', 'finance_periods.id', '=', 'budgets.finance_period_id')
            ->where('budgets.family_id', $family->id)
            ->whereNotNull('budgets.paid_at')->whereNotNull('budgets.paid_remaining_item_id')
            ->whereRaw('finance_periods.year * 12 + finance_periods.month <= ?', [$target])
            ->selectRaw('budgets.paid_remaining_item_id as item, finance_periods.year * 12 + finance_periods.month as m, SUM(budgets.paid_amount) as total')
            ->groupBy('budgets.paid_remaining_item_id', 'm')
            ->get()
            ->groupBy('item')
            ->map(fn ($rows) => $rows->mapWithKeys(fn ($r) => [(int) $r->m => (float) $r->total]));

        return $family->remainingItems()->orderBy('sort_order')->orderBy('id')->get()
            ->map(function ($item) use ($records, $deductions, $target) {
                $recs = $records[$item->id] ?? collect();
                $deds = $deductions[$item->id] ?? collect();
                $months = $recs->keys()->merge($deds->keys());
                $planned = null;
                $actual = null;
                $own = $recs[$target] ?? null;

                if ($months->isNotEmpty()) {
                    for ($m = $months->min(); $m <= $target; $m++) {
                        $r = $recs[$m] ?? null;
                        if ($r?->planned_amount !== null) {
                            $planned = (float) $r->planned_amount;
                        }
                        if ($r?->actual_amount !== null) {
                            $actual = (float) $r->actual_amount;
                        }
                        if (isset($deds[$m])) {
                            $actual = ($actual ?? 0) - $deds[$m];
                        }
                    }
                }

                return [
                    'remaining_item_id' => $item->id,
                    'name' => $item->name,
                    'is_hidden' => (bool) $item->is_hidden,
                    'planned_amount' => $planned !== null ? round($planned, 2) : null,
                    'actual_amount' => $actual !== null ? round($actual, 2) : null,
                    'planned_carried' => $planned !== null && $own?->planned_amount === null,
                    'actual_carried' => $actual !== null && $own?->actual_amount === null,
                    'paid_deducted' => round((float) ($deds[$target] ?? 0), 2),
                    'note' => $own?->note,
                ];
            })
            ->filter(fn ($i) => ! $i['is_hidden'] || $i['planned_amount'] !== null || $i['actual_amount'] !== null)
            ->values()->all();
    }

    /** Tổng Còn lại (lũy kế) của tháng. */
    public function totals(Family $family, int $year, int $month): array
    {
        $items = collect($this->forPeriod($family, $year, $month));

        return [
            'planned' => round((float) $items->sum('planned_amount'), 2),
            'actual' => round((float) $items->sum('actual_amount'), 2),
        ];
    }

    /**
     * Lưu số nhập tay. Chỉ cập nhật trường được gửi lên; gửi null = bỏ nhập tay, chuyển từ tháng trước.
     * Thực tế nhập vào là số hiện tại (sau khi đã trừ các khoản đã thanh toán của tháng).
     */
    public function save(Family $family, int $year, int $month, array $items): void
    {
        $period = $family->period($year, $month);
        $ids = $family->remainingItems()->pluck('id')->all();

        DB::transaction(function () use ($family, $period, $items, $ids) {
            foreach ($items as $item) {
                abort_unless(in_array($item['remaining_item_id'], $ids), 422, 'Mục không hợp lệ.');
                $values = collect($item)->only(['planned_amount', 'note'])->all();
                if (array_key_exists('actual_amount', $item)) {
                    $deducted = (float) $family->budgets()->where('finance_period_id', $period->id)
                        ->whereNotNull('paid_at')->where('paid_remaining_item_id', $item['remaining_item_id'])
                        ->sum('paid_amount');
                    $values['actual_amount'] = $item['actual_amount'] === null
                        ? null
                        : round((float) $item['actual_amount'] + $deducted, 2);
                }
                $family->remainingRecords()->updateOrCreate(
                    ['finance_period_id' => $period->id, 'remaining_item_id' => $item['remaining_item_id']],
                    $values,
                );
            }
        });
    }
}
