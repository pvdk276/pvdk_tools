<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\SoftDeletes;

class FinancialAccount extends FinanceModel
{
    use SoftDeletes;

    protected $casts = ['opening_balance' => 'decimal:2', 'opening_date' => 'date:Y-m-d'];

    public function entries(): HasMany { return $this->hasMany(AccountEntry::class); }

    /** Số dư hiện tại = số dư đầu kỳ + tổng sổ cái chưa bị void. */
    public function currentBalance(): string
    {
        $sum = $this->entries()->whereNull('voided_at')->sum('amount');

        return number_format((float) $this->opening_balance + (float) $sum, 2, '.', '');
    }
}
