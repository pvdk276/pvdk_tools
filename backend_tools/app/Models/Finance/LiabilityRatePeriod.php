<?php

namespace App\Models\Finance;

class LiabilityRatePeriod extends FinanceModel
{
    protected $casts = [
        'effective_from' => 'date:Y-m-d',
        'annual_rate' => 'decimal:4',
    ];
}
