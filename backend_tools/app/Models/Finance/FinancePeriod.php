<?php

namespace App\Models\Finance;

use Carbon\CarbonImmutable;

class FinancePeriod extends FinanceModel
{
    protected $casts = ['accumulation_planned' => 'decimal:2', 'accumulation_actual' => 'decimal:2', 'remaining_planned' => 'decimal:2'];

    public function family(): \Illuminate\Database\Eloquent\Relations\BelongsTo
    {
        return $this->belongsTo(Family::class);
    }

    public function startDate(): CarbonImmutable
    {
        return $this->family->periodRange($this->year, $this->month)[0];
    }

    public function endDate(): CarbonImmutable
    {
        return $this->family->periodRange($this->year, $this->month)[1];
    }
}
