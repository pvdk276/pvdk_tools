<?php

namespace App\Models\Finance;

use App\Models\Concerns\HasAssignee;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\SoftDeletes;

class Asset extends FinanceModel
{
    use HasAssignee, SoftDeletes;

    protected $casts = [
        'quantity' => 'decimal:6',
        'original_unit_price' => 'decimal:6',
        'current_unit_price' => 'decimal:6',
        'cash_balance' => 'decimal:2',
        'acquired_at' => 'date:Y-m-d',
        'sold_at' => 'date:Y-m-d',
        'include_in_net_worth' => 'boolean',
    ];

    protected $appends = ['original_value', 'current_value', 'profit', 'profit_rate', 'sold_quantity', 'realized_profit'];

    public function valuations(): HasMany { return $this->hasMany(AssetValuation::class); }
    public function sales(): HasMany { return $this->hasMany(AssetSale::class); }
    public function holdings(): HasMany { return $this->hasMany(AssetHolding::class)->orderBy('symbol'); }
    public function trades(): HasMany { return $this->hasMany(AssetTrade::class); }
    public function contributions(): HasMany { return $this->hasMany(AssetContribution::class); }

    /** Tài sản cổ phiếu = tài khoản chứng khoán (tiền mặt + nhiều mã). */
    public function isPortfolio(): bool
    {
        return $this->asset_type === 'stock';
    }

    /** Tổng số lượng đã bán (không tính lần bán đã hoàn tác). */
    public function getSoldQuantityAttribute(): float
    {
        return round((float) $this->confirmedSales()->sum('quantity'), 6);
    }

    /** Lãi/lỗ đã thực hiện qua các lần bán. */
    public function getRealizedProfitAttribute(): float
    {
        if ($this->isPortfolio()) {
            $trades = $this->relationLoaded('trades') ? $this->trades->where('status', 'confirmed')
                : $this->trades()->where('status', 'confirmed');

            return round((float) $trades->sum('profit'), 2);
        }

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
