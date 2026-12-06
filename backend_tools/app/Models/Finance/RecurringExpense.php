<?php

namespace App\Models\Finance;

use Carbon\CarbonImmutable;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\SoftDeletes;

class RecurringExpense extends FinanceModel
{
    use SoftDeletes;

    protected $casts = [
        'amount' => 'decimal:2',
        'start_period' => 'date:Y-m-d',
        'end_period' => 'date:Y-m-d',
        'day_of_month' => 'integer',
        'details' => 'array',
    ];

    public function category(): BelongsTo { return $this->belongsTo(Category::class); }
    public function account(): BelongsTo { return $this->belongsTo(FinancialAccount::class, 'financial_account_id'); }
    public function creditCard(): BelongsTo { return $this->belongsTo(CreditCard::class); }
    public function liability(): BelongsTo { return $this->belongsTo(Liability::class); }
    public function asset(): BelongsTo { return $this->belongsTo(Asset::class); }
    public function transactions(): HasMany { return $this->hasMany(Transaction::class); }

    /** Khoản chi cố định là chuyển tiền (có nơi nhận). */
    public function isTransfer(): bool
    {
        return $this->kind === 'expense' && ($this->to_account_id || $this->to_credit_card_id);
    }

    public static function periodKey(int $year, int $month): string
    {
        return CarbonImmutable::create($year, $month, 1)->toDateString();
    }

    /** Các khoản còn áp dụng trong tháng tài chính (năm, tháng). */
    public function scopeActiveIn(Builder $q, int $year, int $month): Builder
    {
        $key = self::periodKey($year, $month);

        return $q->whereDate('start_period', '<=', $key)
            ->where(fn ($q) => $q->whereNull('end_period')->orWhereDate('end_period', '>=', $key));
    }
}
