<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

class CreditCardStatement extends FinanceModel
{
    protected $casts = [
        'period_start' => 'date:Y-m-d',
        'period_end' => 'date:Y-m-d',
        'statement_date' => 'date:Y-m-d',
        'due_date' => 'date:Y-m-d',
        'statement_amount' => 'decimal:2',
        'minimum_due' => 'decimal:2',
        'paid_amount' => 'decimal:2',
    ];

    protected $appends = ['remaining_amount', 'status'];

    public function card(): BelongsTo { return $this->belongsTo(CreditCard::class, 'credit_card_id'); }
    public function entries(): HasMany { return $this->hasMany(CreditCardEntry::class); }

    public function getRemainingAmountAttribute(): string
    {
        return number_format(max(0, (float) $this->statement_amount - (float) $this->paid_amount), 2, '.', '');
    }

    /** closed (đã chốt) | partial | paid | overdue */
    public function getStatusAttribute(): string
    {
        $remaining = (float) $this->remaining_amount;
        if ($remaining <= 0) {
            return 'paid';
        }
        if ($this->due_date && now()->startOfDay()->greaterThan($this->due_date)) {
            return 'overdue';
        }

        return (float) $this->paid_amount > 0 ? 'partial' : 'closed';
    }
}
