<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Relations\BelongsTo;

class AssetSale extends FinanceModel
{
    protected $casts = [
        'sale_date' => 'date:Y-m-d',
        'quantity' => 'decimal:6',
        'unit_price' => 'decimal:6',
        'total_amount' => 'decimal:2',
        'cost_basis' => 'decimal:2',
        'profit' => 'decimal:2',
        'cancelled_at' => 'datetime',
    ];

    public function asset(): BelongsTo { return $this->belongsTo(Asset::class); }
    public function account(): BelongsTo { return $this->belongsTo(FinancialAccount::class, 'financial_account_id'); }
}
