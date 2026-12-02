<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

class LoanScheduleVersion extends FinanceModel
{
    protected $casts = [
        'effective_date' => 'date:Y-m-d',
        'projected_end_date' => 'date:Y-m-d',
        'input_snapshot' => 'array',
        'total_remaining_interest' => 'decimal:2',
        'is_bank_official' => 'boolean',
        'applied_at' => 'datetime',
    ];

    public function liability(): BelongsTo { return $this->belongsTo(Liability::class); }

    public function rows(): HasMany
    {
        return $this->hasMany(LiabilitySchedule::class, 'schedule_version_id')->orderBy('period_no');
    }
}
