<?php

namespace App\Models\Finance;

use Carbon\CarbonImmutable;
use Carbon\CarbonInterface;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\SoftDeletes;

class CreditCard extends FinanceModel
{
    use SoftDeletes;

    protected $casts = [
        'credit_limit' => 'decimal:2',
        'opening_debt' => 'decimal:2',
        'interest_rate' => 'decimal:4',
    ];

    public function entries(): HasMany { return $this->hasMany(CreditCardEntry::class); }
    public function statements(): HasMany { return $this->hasMany(CreditCardStatement::class); }
    public function payments(): HasMany { return $this->hasMany(CreditCardPayment::class); }

    /** Dư nợ hiện tại = dư nợ ban đầu + tổng biến động chưa void. */
    public function currentDebt(): float
    {
        return round((float) $this->opening_debt + (float) $this->entries()->whereNull('voided_at')->sum('amount'), 2);
    }

    public function availableLimit(): float
    {
        return round((float) $this->credit_limit - $this->currentDebt(), 2);
    }

    /** Ngày chốt sao kê trong tháng cho trước (kẹp theo số ngày của tháng). */
    public function statementDateIn(int $year, int $month): CarbonImmutable
    {
        $first = CarbonImmutable::create($year, $month, 1);

        return $first->day(min($this->statement_day, $first->daysInMonth));
    }

    /**
     * Ngày chốt sao kê của kỳ chứa giao dịch: giao dịch sau ngày chốt thuộc kỳ tiếp theo.
     */
    public function statementDateFor(CarbonInterface $date): CarbonImmutable
    {
        $date = CarbonImmutable::parse($date)->startOfDay();
        $close = $this->statementDateIn($date->year, $date->month);
        if ($date->greaterThan($close)) {
            $next = $date->startOfMonth()->addMonth();
            $close = $this->statementDateIn($next->year, $next->month);
        }

        return $close;
    }

    public function previousStatementDate(CarbonInterface $statementDate): CarbonImmutable
    {
        $prev = CarbonImmutable::parse($statementDate)->startOfMonth()->subMonth();

        return $this->statementDateIn($prev->year, $prev->month);
    }

    public function dueDateFor(CarbonInterface $statementDate): CarbonImmutable
    {
        return CarbonImmutable::parse($statementDate)->addDays($this->due_days_after_statement);
    }
}
