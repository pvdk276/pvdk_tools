<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Relations\BelongsTo;

/** Khoản kế hoạch lẻ của một tháng (vd kế hoạch tích lũy thêm/giảm). */
class PlanItem extends FinanceModel
{
    protected $casts = [
        'period' => 'date:Y-m-d',
        'amount' => 'decimal:2',
    ];

    public function asset(): BelongsTo { return $this->belongsTo(Asset::class); }

    /** Tổng kế hoạch lẻ (có dấu) của tháng. */
    public static function totalFor(int $familyId, string $kind, int $year, int $month): float
    {
        return round((float) static::where('family_id', $familyId)->where('kind', $kind)
            ->whereDate('period', RecurringExpense::periodKey($year, $month))->sum('amount'), 2);
    }
}
