<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\SoftDeletes;

/**
 * Khoản chi có chi tiết: chỉ là nhóm chứa, không phải giao dịch (không bị cộng trùng).
 * Có tháng áp dụng (period) → là một khoản kế hoạch chi của tháng đó: KH = planned_amount, TT = các chi tiết.
 */
class ExpenseGroup extends FinanceModel
{
    use SoftDeletes;

    protected $casts = [
        'planned_amount' => 'decimal:2',
        'start_date' => 'date:Y-m-d',
        'period' => 'date:Y-m-d',
        'paid_at' => 'datetime',
        'details' => 'array',
        'assignee_id' => 'integer',
    ];

    public function transactions(): HasMany { return $this->hasMany(Transaction::class); }

    /** Phần KH chưa thanh toán (dự báo Còn lại): đã tích → 0; chưa: KH − đã chi, không ít hơn số đã ghi nhận chưa thanh toán. */
    public function plannedLeft(): float
    {
        if ($this->paid_at !== null) {
            return 0.0;
        }

        return max((float) $this->planned_amount - (float) $this->transactions()->spent()->sum('amount'),
            (float) $this->transactions()->unpaidExpense()->sum('amount'), 0);
    }

    /** Khoản chi có chi tiết áp dụng cho tháng tài chính (năm, tháng). */
    public function scopeInPeriod(Builder $q, int $year, int $month): Builder
    {
        return $q->whereDate('period', RecurringExpense::periodKey($year, $month));
    }

    public function summary(): array
    {
        $confirmed = $this->transactions()->spent();

        return $this->toArray() + [
            'year' => $this->period?->year,
            'month' => $this->period?->month,
            'paid' => $this->paid_at !== null,
            'actual_amount' => round((float) (clone $confirmed)->sum('amount'), 2),
            'pending_amount' => round((float) $this->transactions()->unpaidExpense()->sum('amount'), 2),
            'items_count' => $this->transactions()->where('status', '!=', 'cancelled')->count(),
            'first_date' => (clone $confirmed)->min('transaction_date'),
            'last_date' => (clone $confirmed)->max('transaction_date'),
        ];
    }
}
