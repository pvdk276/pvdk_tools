<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\SoftDeletes;

class Asset extends FinanceModel
{
    use SoftDeletes;

    protected $casts = [
        'quantity' => 'decimal:6',
        'original_unit_price' => 'decimal:6',
        'current_unit_price' => 'decimal:6',
        'acquired_at' => 'date:Y-m-d',
        'sold_at' => 'date:Y-m-d',
        'include_in_net_worth' => 'boolean',
    ];

    protected $appends = ['original_value', 'current_value', 'profit', 'profit_rate', 'sold_quantity', 'realized_profit'];

    public function valuations(): HasMany { return $this->hasMany(AssetValuation::class); }
    public function sales(): HasMany { return $this->hasMany(AssetSale::class); }

    /** Tổng số lượng đã bán (không tính lần bán đã hoàn tác). */
    public function getSoldQuantityAttribute(): float
    {
        return round((float) $this->confirmedSales()->sum('quantity'), 6);
    }

    /** Lãi/lỗ đã thực hiện qua các lần bán. */
    public function getRealizedProfitAttribute(): float
    {
        return round((float) $this->confirmedSales()->sum('profit'), 2);
    }

    private function confirmedSales()
    {
        return $this->relationLoaded('sales')
            ? $this->sales->where('status', 'confirmed')
            : $this->sales()->where('status', 'confirmed');
    }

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
