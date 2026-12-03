<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Relations\BelongsTo;

/** Bản chốt/sửa riêng của một khoản chi cố định trong một tháng. */
class RecurringExpenseMonth extends FinanceModel
{
    protected $casts = [
        'period' => 'date:Y-m-d',
        'amount' => 'decimal:2',
        'day_of_month' => 'integer',
        'is_custom' => 'boolean',
        'is_skipped' => 'boolean',
    ];

    public function recurringExpense(): BelongsTo { return $this->belongsTo(RecurringExpense::class); }
}
