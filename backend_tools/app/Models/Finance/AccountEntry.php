<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\MorphTo;

class AccountEntry extends FinanceModel
{
    protected $casts = ['amount' => 'decimal:2', 'entry_date' => 'date:Y-m-d', 'voided_at' => 'datetime'];

    public function account(): BelongsTo { return $this->belongsTo(FinancialAccount::class, 'financial_account_id'); }
    public function source(): MorphTo { return $this->morphTo(); }
}
