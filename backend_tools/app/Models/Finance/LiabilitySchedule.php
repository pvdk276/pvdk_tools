<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Relations\BelongsTo;

class LiabilitySchedule extends FinanceModel
{
    protected $casts = [
        'due_date' => 'date:Y-m-d',
        'paid_date' => 'date:Y-m-d',
        'applied_rate' => 'decimal:4',
        'opening_principal' => 'decimal:2',
        'planned_principal' => 'decimal:2',
        'planned_interest' => 'decimal:2',
        'planned_fee' => 'decimal:2',
        'planned_total' => 'decimal:2',
        'prepay_principal' => 'decimal:2',
        'prepay_fee' => 'decimal:2',
        'actual_principal' => 'decimal:2',
        'actual_interest' => 'decimal:2',
        'actual_fee' => 'decimal:2',
        'closing_principal' => 'decimal:2',
        'is_manual' => 'boolean',
    ];

    protected $appends = ['actual_total', 'remaining_due'];

    public function liability(): BelongsTo { return $this->belongsTo(Liability::class); }
    public function version(): BelongsTo { return $this->belongsTo(LoanScheduleVersion::class, 'schedule_version_id'); }

    public function getActualTotalAttribute(): float
    {
        return round((float) $this->actual_principal + (float) $this->actual_interest + (float) $this->actual_fee, 2);
    }

    /** Còn phải trả kỳ = Tổng dự kiến - Tổng đã trả. */
    public function getRemainingDueAttribute(): float
    {
        return round(max(0, (float) $this->planned_total - $this->actual_total), 2);
    }

    public function isLocked(): bool
    {
        return in_array($this->status, ['paid', 'locked', 'partial'], true);
    }
}
