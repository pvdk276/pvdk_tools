<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Relations\BelongsTo;

class CreditCardEntry extends FinanceModel
{
    protected $casts = ['amount' => 'decimal:2', 'entry_date' => 'date:Y-m-d', 'voided_at' => 'datetime'];

    public function card(): BelongsTo { return $this->belongsTo(CreditCard::class, 'credit_card_id'); }
    public function transaction(): BelongsTo { return $this->belongsTo(Transaction::class); }
}
