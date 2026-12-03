<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\SoftDeletes;

/** Khoản chi có chi tiết: chỉ là nhóm chứa, không phải giao dịch (không bị cộng trùng). */
class ExpenseGroup extends FinanceModel
{
    use SoftDeletes;

    protected $casts = ['planned_amount' => 'decimal:2', 'start_date' => 'date:Y-m-d'];

    public function transactions(): HasMany { return $this->hasMany(Transaction::class); }

    public function summary(): array
    {
        $confirmed = $this->transactions()->spent();

        return $this->toArray() + [
            'actual_amount' => round((float) (clone $confirmed)->sum('amount'), 2),
            'pending_amount' => round((float) $this->transactions()->unpaidExpense()->sum('amount'), 2),
            'items_count' => $this->transactions()->where('status', '!=', 'cancelled')->count(),
            'first_date' => (clone $confirmed)->min('transaction_date'),
            'last_date' => (clone $confirmed)->max('transaction_date'),
        ];
    }
}
