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

    protected $casts = ['month_start_day' => 'integer', 'period_start_rules' => 'array'];

    protected $appends = ['current_period'];

    public function members(): BelongsToMany
    {
        return $this->belongsToMany(User::class, 'family_members', 'family_id', 'member_id')
            ->withPivot('role', 'can_view_family')->withTimestamps();
    }

    public function memberships(): HasMany { return $this->hasMany(FamilyMember::class); }
    public function periods(): HasMany { return $this->hasMany(FinancePeriod::class); }
    public function categories(): HasMany { return $this->hasMany(Category::class); }
    public function budgets(): HasMany { return $this->hasMany(Budget::class); }
    public function remainingItems(): HasMany { return $this->hasMany(RemainingItem::class); }
    public function planItems(): HasMany { return $this->hasMany(PlanItem::class); }
    public function yearGoals(): HasMany { return $this->hasMany(YearGoal::class); }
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

        return $first->day(min(max(1, $this->startDayFor($year * 12 + $month)), $first->daysInMonth));
    }

    /** Ngày bắt đầu áp dụng cho tháng có khóa năm*12+tháng (theo lịch sử đổi ngày bắt đầu). */
    public function startDayFor(int $key): int
    {
        $day = null;
        foreach ($this->period_start_rules ?? [] as $rule) {
            if ((int) $rule['from'] <= $key) {
                $day = (int) $rule['day'];
            }
        }

        return $day ?? (int) ($this->month_start_day ?: 1);
    }

    /**
     * Đổi ngày bắt đầu tháng tài chính mà không đổi khoảng ngày các tháng đã qua và tháng hiện tại:
     * tháng sau bắt đầu ngay sau tháng hiện tại và kéo dài/rút ngắn đến trước ngày bắt đầu mới của tháng kế tiếp.
     */
    public function changeStartDay(int $day): void
    {
        if ($day === (int) $this->month_start_day) {
            return;
        }
        [$y, $m] = $this->periodOf(now());
        // Tháng hiện tại + 2: tháng đầu tiên có ngày bắt đầu theo ngày mới.
        $from = $y * 12 + $m + 2;
        $rules = $this->period_start_rules ?: [['from' => 0, 'day' => (int) ($this->month_start_day ?: 1)]];
        $rules = array_values(array_filter($rules, fn ($r) => (int) $r['from'] < $from));
        if ((int) end($rules)['day'] !== $day) {
            $rules[] = ['from' => $from, 'day' => $day];
        }
        $this->forceFill(['period_start_rules' => $rules, 'month_start_day' => $day])->save();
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
