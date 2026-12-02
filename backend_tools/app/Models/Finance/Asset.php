<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\SoftDeletes;

class Asset extends FinanceModel
{
    use SoftDeletes;

    protected $casts = [
        'quantity' => 'decimal:6',
        'original_unit_price' => 'decimal:2',
        'current_unit_price' => 'decimal:2',
        'acquired_at' => 'date:Y-m-d',
        'include_in_net_worth' => 'boolean',
    ];

    protected $appends = ['original_value', 'current_value', 'profit', 'profit_rate'];

    public function valuations(): HasMany { return $this->hasMany(AssetValuation::class); }

    public function getOriginalValueAttribute(): float
    {
        return round((float) $this->quantity * (float) $this->original_unit_price, 2);
    }

    public function getCurrentValueAttribute(): float
    {
        return round((float) $this->quantity * (float) $this->current_unit_price, 2);
    }

    public function getProfitAttribute(): float
    {
        return round($this->current_value - $this->original_value, 2);
    }

    public function getProfitRateAttribute(): ?float
    {
        return $this->original_value > 0 ? round($this->profit / $this->original_value * 100, 2) : null;
    }
}
