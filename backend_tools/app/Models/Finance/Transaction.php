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
        'report_date' => 'date:Y-m-d',
        'confirmed_at' => 'datetime',
        'cancelled_at' => 'datetime',
        'recurring_period' => 'date:Y-m-d',
        'paid_at' => 'datetime',
        'paid_deduct_account' => 'boolean',
        'details' => 'array',
        'receipt_uploaded_at' => 'datetime',
    ];

    protected $appends = ['next_period', 'has_receipt'];

    /** Đường dẫn file nội bộ: client xem ảnh qua GET transactions/{id}/receipt. */
    protected $hidden = ['receipt_path'];

    /** Có ảnh hóa đơn đính kèm (ảnh tự xóa sau 30 ngày). */
    public function getHasReceiptAttribute(): bool
    {
        return $this->receipt_path !== null;
    }

    /** Chi bằng thẻ sau ngày chốt sao kê: hiện ở tháng chi nhưng tính vào tháng sau. */
    public function getNextPeriodAttribute(): bool
    {
        return $this->report_date !== null && $this->transaction_date !== null
            && $this->report_date->toDateString() !== $this->transaction_date->toDateString();
    }

    /**
     * Đã thực chi/thu: giao dịch đã xác nhận; riêng khoản chi phải được tích "Đã thanh toán" (mục 18.1).
     */
    public function scopeSpent(\Illuminate\Database\Eloquent\Builder $q): \Illuminate\Database\Eloquent\Builder
    {
        return $q->where('transactions.status', 'confirmed')
            ->where(fn ($q) => $q->where('transactions.kind', '!=', 'expense')->orWhereNotNull('transactions.paid_at'));
    }

    /** Khoản chi đã nhập (đã xác nhận) nhưng chưa tích "Đã thanh toán". */
    public function scopeUnpaidExpense(\Illuminate\Database\Eloquent\Builder $q): \Illuminate\Database\Eloquent\Builder
    {
        return $q->where('transactions.status', 'confirmed')->where('transactions.kind', 'expense')
            ->whereNull('transactions.paid_at');
    }

    public function family(): BelongsTo { return $this->belongsTo(Family::class); }
    public function category(): BelongsTo { return $this->belongsTo(Category::class); }
    public function account(): BelongsTo { return $this->belongsTo(FinancialAccount::class, 'financial_account_id'); }
    public function toAccount(): BelongsTo { return $this->belongsTo(FinancialAccount::class, 'to_account_id'); }
    public function creditCard(): BelongsTo { return $this->belongsTo(CreditCard::class); }
    public function recurringExpense(): BelongsTo { return $this->belongsTo(RecurringExpense::class); }
    public function group(): BelongsTo { return $this->belongsTo(ExpenseGroup::class, 'expense_group_id'); }
    public function planItem(): BelongsTo { return $this->belongsTo(PlanItem::class); }
    public function performer(): BelongsTo { return $this->belongsTo(User::class, 'performed_by'); }
    /** Chuyển tiền: giao dịch còn lại của cặp (chi ↔ thu). */
    public function pair(): BelongsTo { return $this->belongsTo(Transaction::class, 'transfer_pair_id'); }
    /** Khoản thu từ bán tài sản / rút tiền tích lũy: sửa số tiền hoặc hoàn tác ở tài sản. */
    public function assetSale(): BelongsTo { return $this->belongsTo(AssetSale::class); }
    public function assetTrade(): BelongsTo { return $this->belongsTo(AssetTrade::class); }
    public function cardPayment(): BelongsTo { return $this->belongsTo(CreditCardPayment::class, 'credit_card_payment_id'); }
    public function accountEntries(): MorphMany { return $this->morphMany(AccountEntry::class, 'source'); }
    public function cardEntries(): HasMany { return $this->hasMany(CreditCardEntry::class); }
}
