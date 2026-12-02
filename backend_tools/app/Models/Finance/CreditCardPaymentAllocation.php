<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Relations\BelongsTo;

class CreditCardPaymentAllocation extends FinanceModel
{
    protected $casts = ['amount' => 'decimal:2'];

    public function statement(): BelongsTo { return $this->belongsTo(CreditCardStatement::class, 'credit_card_statement_id'); }
}
