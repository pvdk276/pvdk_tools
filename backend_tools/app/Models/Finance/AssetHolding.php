<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Relations\BelongsTo;

/** Một mã cổ phiếu trong tài khoản chứng khoán. */
class AssetHolding extends FinanceModel
{
    protected $casts = [
        'quantity' => 'decimal:6',
        'avg_price' => 'decimal:6',
        'current_price' => 'decimal:6',
    ];

    protected $appends = ['cost_value', 'market_value', 'profit', 'profit_rate'];

    public function asset(): BelongsTo { return $this->belongsTo(Asset::class); }

    public function getCostValueAttribute(): float
    {
        return round((float) $this->quantity * (float) $this->avg_price, 2);
    }

    public function getMarketValueAttribute(): float
    {
        return round((float) $this->quantity * (float) $this->current_price, 2);
    }

    public function getProfitAttribute(): float
    {
        return round($this->market_value - $this->cost_value, 2);
    }

    public function getProfitRateAttribute(): ?float
    {
        return $this->cost_value > 0 ? round($this->profit / $this->cost_value * 100, 2) : null;
    }
}
