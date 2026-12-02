<?php

namespace App\Models\Finance;

class AssetValuation extends FinanceModel
{
    protected $casts = [
        'valuation_date' => 'date:Y-m-d',
        'quantity' => 'decimal:6',
        'unit_price' => 'decimal:2',
        'total_value' => 'decimal:2',
    ];
}
