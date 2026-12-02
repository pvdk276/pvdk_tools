<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\MorphMany;

class LiabilityPayment extends FinanceModel
{
    protected $casts = [
        'payment_date' => 'date:Y-m-d',
        'principal_paid' => 'decimal:2',
        'interest_paid' => 'decimal:2',
        'fee_paid' => 'decimal:2',
        'total_paid' => 'decimal:2',
        'confirmed_at' => 'datetime',
    ];

    public function liability(): BelongsTo { return $this->belongsTo(Liability::class); }
    public function account(): BelongsTo { return $this->belongsTo(FinancialAccount::class, 'financial_account_id'); }
    public function accountEntries(): MorphMany { return $this->morphMany(AccountEntry::class, 'source'); }
}
