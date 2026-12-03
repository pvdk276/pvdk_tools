<?php

namespace App\Services\Finance;

use App\Models\Finance\Family;
use App\Models\Finance\RemainingItem;
use Illuminate\Support\Facades\DB;

/**
 * "Còn lại" lũy kế theo tháng (mục 18.1).
 *
 * Mỗi mục còn lại, mỗi tháng:
 *  - Kế hoạch  = số nhập tay của tháng, nếu không nhập thì chuyển từ kế hoạch tháng trước.
 *  - Thực tế   = (số nhập tay của tháng, nếu không nhập thì thực tế cuối tháng trước)
 *                − các khoản chi tích "Đã thanh toán" (có chọn trừ Còn lại) trong tháng.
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

        $deductions = $this->deductions($family, $target);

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
                    // Số dư đầu tháng nhập tay của chính tháng này (null = theo Còn lại thực tế tháng trước).
                    'actual_input' => $own?->actual_amount !== null ? round((float) $own->actual_amount, 2) : null,
                    'note' => $own?->note,
                ];
            })
            ->filter(fn ($i) => ! $i['is_hidden'] || $i['planned_amount'] !== null || $i['actual_amount'] !== null)
            ->values()->all();
    }

    /**
     * Số đã trừ vào Còn lại theo mục và tháng tài chính (năm*12+tháng), từ các khoản chi đã thanh toán.
     *
     * @return \Illuminate\Support\Collection<int, \Illuminate\Support\Collection<int, float>>
     */
    private function deductions(Family $family, int $upTo): \Illuminate\Support\Collection
    {
        $bucket = function ($item, $date, $amount) use ($family) {
            [$y, $m] = $family->periodOf($date);

            return ['item' => $item, 'm' => $y * 12 + $m, 'amount' => (float) $amount];
        };
        $rows = $family->transactions()->spent()->where('kind', 'expense')
            ->whereNotNull('paid_remaining_item_id')
            ->get(['paid_remaining_item_id', 'transaction_date', 'amount'])
            ->map(fn ($t) => $bucket($t->paid_remaining_item_id, $t->transaction_date, $t->amount));

        // Tích "Đã thanh toán" thẻ / vay và gửi tích lũy cố định trên kế hoạch → trừ vào mục Còn lại chính.
        $planned = collect()
            ->merge(\App\Models\Finance\CreditCardPayment::where('family_id', $family->id)->where('status', 'confirmed')
                ->whereNotNull('recurring_period')->get(['payment_date', 'amount'])
                ->map(fn ($p) => [$p->payment_date, $p->amount]))
            ->merge(\App\Models\Finance\LiabilityPayment::where('family_id', $family->id)->where('status', 'confirmed')
                ->whereNotNull('recurring_period')->get(['payment_date', 'total_paid'])
                ->map(fn ($p) => [$p->payment_date, $p->total_paid]))
            ->merge(\App\Models\Finance\AssetContribution::where('family_id', $family->id)->where('status', 'confirmed')
                ->whereNotNull('recurring_period')->get(['contribution_date', 'amount'])
                ->map(fn ($p) => [$p->contribution_date, $p->amount]));
        if ($planned->isNotEmpty()) {
            $main = $this->mainItem($family)->id;
            $rows = $rows->merge($planned->map(fn ($p) => $bucket($main, $p[0], $p[1])));
        }

        return $rows
            ->filter(fn ($d) => $d['m'] <= $upTo)
            ->groupBy('item')
            ->map(fn ($rows) => $rows->groupBy('m')->map(fn ($r) => (float) $r->sum('amount')));
    }

    /** Mục còn lại chính (nhận các khoản đã thanh toán); tạo "Tiền còn lại" nếu chưa có mục nào. */
    public function mainItem(Family $family): RemainingItem
    {
        return $family->remainingItems()->where('is_hidden', false)->orderBy('sort_order')->orderBy('id')->first()
            ?? $family->remainingItems()->create(['name' => 'Tiền còn lại', 'sort_order' => 0]);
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
     * Thực tế nhập vào là số dư đầu tháng của mục (mốc cho Còn lại thực tế).
     */
    public function save(Family $family, int $year, int $month, array $items): void
    {
        $period = $family->period($year, $month);
        $ids = $family->remainingItems()->pluck('id')->all();

        DB::transaction(function () use ($family, $period, $items, $ids, $year, $month) {
            foreach ($items as $item) {
                abort_unless(in_array($item['remaining_item_id'], $ids), 422, 'Mục không hợp lệ.');
                $values = collect($item)->only(['planned_amount', 'note'])->all();
                if (array_key_exists('actual_amount', $item)) {
                    // Số dư đầu tháng nhập tay (mốc tính Còn lại thực tế = đầu tháng + Thu − Chi).
                    $values['actual_amount'] = $item['actual_amount'] === null ? null : round((float) $item['actual_amount'], 2);
                }
                $family->remainingRecords()->updateOrCreate(
                    ['finance_period_id' => $period->id, 'remaining_item_id' => $item['remaining_item_id']],
                    $values,
                );
            }
        });
    }
}
