<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\Relations\MorphMany;

class CreditCardPayment extends FinanceModel
{
    protected $casts = ['amount' => 'decimal:2', 'payment_date' => 'date:Y-m-d', 'cancelled_at' => 'datetime'];

    public function card(): BelongsTo { return $this->belongsTo(CreditCard::class, 'credit_card_id'); }
    public function account(): BelongsTo { return $this->belongsTo(FinancialAccount::class, 'financial_account_id'); }
    public function allocations(): HasMany { return $this->hasMany(CreditCardPaymentAllocation::class); }
    public function accountEntries(): MorphMany { return $this->morphMany(AccountEntry::class, 'source'); }
}
