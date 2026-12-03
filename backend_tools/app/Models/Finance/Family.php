<?php

namespace App\Models\Finance;

use App\Models\User;
use Carbon\CarbonImmutable;
use Carbon\CarbonInterface;
use Illuminate\Database\Eloquent\Relations\BelongsToMany;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\SoftDeletes;

class Family extends FinanceModel
{
    use SoftDeletes;

    protected $casts = ['month_start_day' => 'integer'];

    protected $appends = ['current_period'];

    public function members(): BelongsToMany
    {
        return $this->belongsToMany(User::class, 'family_members', 'family_id', 'member_id')
            ->withPivot('role')->withTimestamps();
    }

    public function memberships(): HasMany { return $this->hasMany(FamilyMember::class); }
    public function periods(): HasMany { return $this->hasMany(FinancePeriod::class); }
    public function categories(): HasMany { return $this->hasMany(Category::class); }
    public function budgets(): HasMany { return $this->hasMany(Budget::class); }
    public function remainingItems(): HasMany { return $this->hasMany(RemainingItem::class); }
    public function planItems(): HasMany { return $this->hasMany(PlanItem::class); }
    public function remainingRecords(): HasMany { return $this->hasMany(RemainingRecord::class); }
    public function accounts(): HasMany { return $this->hasMany(FinancialAccount::class); }
    public function accountEntries(): HasMany { return $this->hasMany(AccountEntry::class); }
    public function transactions(): HasMany { return $this->hasMany(Transaction::class); }
    public function creditCards(): HasMany { return $this->hasMany(CreditCard::class); }
    public function creditCardEntries(): HasMany { return $this->hasMany(CreditCardEntry::class); }
    public function creditCardStatements(): HasMany { return $this->hasMany(CreditCardStatement::class); }
    public function creditCardPayments(): HasMany { return $this->hasMany(CreditCardPayment::class); }
    public function assets(): HasMany { return $this->hasMany(Asset::class); }
    public function recurringExpenses(): HasMany { return $this->hasMany(RecurringExpense::class); }
    public function expenseGroups(): HasMany { return $this->hasMany(ExpenseGroup::class); }
    public function liabilities(): HasMany { return $this->hasMany(Liability::class); }
    public function liabilityPayments(): HasMany { return $this->hasMany(LiabilityPayment::class); }

    public function roleOf(User $user): ?string
    {
        return $this->memberships()->where('member_id', $user->id)->value('role');
    }

    /** Ngày bắt đầu của tháng tài chính (năm, tháng), kẹp theo số ngày của tháng. */
    public function periodStart(int $year, int $month): CarbonImmutable
    {
        $first = CarbonImmutable::create($year, $month, 1);

        return $first->day(min(max(1, (int) ($this->month_start_day ?: 1)), $first->daysInMonth));
    }

    /**
     * Khoảng ngày của tháng tài chính. VD bắt đầu ngày 15: tháng 1/2027 = 15/01/2027 → 14/02/2027.
     *
     * @return array{0: CarbonImmutable, 1: CarbonImmutable}
     */
    public function periodRange(int $year, int $month): array
    {
        $next = CarbonImmutable::create($year, $month, 1)->addMonth();

        return [$this->periodStart($year, $month), $this->periodStart($next->year, $next->month)->subDay()];
    }

    /**
     * Tháng tài chính chứa một ngày.
     *
     * @return array{0: int, 1: int} [năm, tháng]
     */
    public function periodOf(CarbonInterface $date): array
    {
        $date = CarbonImmutable::parse($date)->startOfDay();
        if ($date->lessThan($this->periodStart($date->year, $date->month))) {
            $date = $date->startOfMonth()->subMonth();
        }

        return [$date->year, $date->month];
    }

    public function getCurrentPeriodAttribute(): array
    {
        [$y, $m] = $this->periodOf(now());
        [$start, $end] = $this->periodRange($y, $m);

        return ['year' => $y, 'month' => $m, 'start' => $start->toDateString(), 'end' => $end->toDateString()];
    }

    /** Lấy (hoặc tạo) kỳ tài chính theo năm/tháng. */
    public function period(int $year, int $month): FinancePeriod
    {
        return $this->periods()->firstOrCreate(['year' => $year, 'month' => $month]);
    }
}
