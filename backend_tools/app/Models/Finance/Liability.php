<?php

namespace App\Models\Finance;

use App\Models\Concerns\HasAssignee;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\Relations\HasOne;
use Illuminate\Database\Eloquent\SoftDeletes;

class Liability extends FinanceModel
{
    use HasAssignee, SoftDeletes;

    protected $casts = [
        'disbursed_at' => 'date:Y-m-d',
        'tracking_start_date' => 'date:Y-m-d',
        'first_payment_date' => 'date:Y-m-d',
        'maturity_date' => 'date:Y-m-d',
        'original_principal' => 'decimal:2',
        'tracking_principal' => 'decimal:2',
        'annual_interest_rate' => 'decimal:4',
        'prepayment_fee_rate' => 'decimal:4',
    ];

    public function versions(): HasMany { return $this->hasMany(LoanScheduleVersion::class); }
    public function payments(): HasMany { return $this->hasMany(LiabilityPayment::class); }
    public function schedules(): HasMany { return $this->hasMany(LiabilitySchedule::class); }
    public function ratePeriods(): HasMany { return $this->hasMany(LiabilityRatePeriod::class)->orderBy('effective_from'); }

    /** Danh sách lãi suất theo tháng dạng [['from' => 'Y-m-d', 'rate' => float], ...] cho bộ tính lịch. */
    public function rateSchedule(): array
    {
        return $this->ratePeriods()->get()
            ->map(fn ($p) => ['from' => $p->effective_from->toDateString(), 'rate' => (float) $p->annual_rate])
            ->all();
    }

    public function appliedVersion(): HasOne
    {
        return $this->hasOne(LoanScheduleVersion::class)->where('status', 'applied');
    }

    /** Dư nợ gốc hiện tại = dư nợ lúc bắt đầu theo dõi - tổng gốc đã trả (đã xác nhận). */
    public function outstandingPrincipal(): float
    {
        // tracking_principal = dư nợ gốc hiện tại lúc bắt đầu theo dõi (đã gồm các lần tất toán trước đó).
        $paid = (float) $this->payments()->where('status', 'confirmed')->sum('principal_paid');

        return round(max(0, (float) $this->tracking_principal - $paid), 2);
    }
}
