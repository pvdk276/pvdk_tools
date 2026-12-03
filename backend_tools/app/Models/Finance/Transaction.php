<?php

namespace App\Models\Finance;

use App\Models\User;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\Relations\MorphMany;

class Transaction extends FinanceModel
{
    protected $casts = [
        'amount' => 'decimal:2',
        'transaction_date' => 'date:Y-m-d',
        'confirmed_at' => 'datetime',
        'cancelled_at' => 'datetime',
        'recurring_period' => 'date:Y-m-d',
    ];

    public function family(): BelongsTo { return $this->belongsTo(Family::class); }
    public function category(): BelongsTo { return $this->belongsTo(Category::class); }
    public function account(): BelongsTo { return $this->belongsTo(FinancialAccount::class, 'financial_account_id'); }
    public function toAccount(): BelongsTo { return $this->belongsTo(FinancialAccount::class, 'to_account_id'); }
    public function creditCard(): BelongsTo { return $this->belongsTo(CreditCard::class); }
    public function recurringExpense(): BelongsTo { return $this->belongsTo(RecurringExpense::class); }
    public function group(): BelongsTo { return $this->belongsTo(ExpenseGroup::class, 'expense_group_id'); }
    public function performer(): BelongsTo { return $this->belongsTo(User::class, 'performed_by'); }
    public function accountEntries(): MorphMany { return $this->morphMany(AccountEntry::class, 'source'); }
    public function cardEntries(): HasMany { return $this->hasMany(CreditCardEntry::class); }
}
