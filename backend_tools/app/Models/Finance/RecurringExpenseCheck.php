<?php

namespace App\Models\Finance;

/** Tích "Đã thanh toán / Đã nhận" của khoản cố định (mục cha) trong một tháng. */
class RecurringExpenseCheck extends FinanceModel
{
    protected $casts = [
        'period' => 'date:Y-m-d',
        'transaction_ids' => 'array',
        'checked_at' => 'datetime',
    ];
}
