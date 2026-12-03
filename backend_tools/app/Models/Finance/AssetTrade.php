<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Relations\BelongsTo;

/** Giao dịch trong tài khoản chứng khoán: mua, bán, rút tiền, cổ tức. */
class AssetTrade extends FinanceModel
{
    protected $casts = [
        'trade_date' => 'date:Y-m-d',
        'quantity' => 'decimal:6',
        'price' => 'decimal:6',
        'fee' => 'decimal:2',
        'cash_change' => 'decimal:2',
        'profit' => 'decimal:2',
        'avg_price_before' => 'decimal:6',
        'cancelled_at' => 'datetime',
    ];

    public function asset(): BelongsTo { return $this->belongsTo(Asset::class); }
    public function holding(): BelongsTo { return $this->belongsTo(AssetHolding::class, 'asset_holding_id'); }
    public function account(): BelongsTo { return $this->belongsTo(FinancialAccount::class, 'financial_account_id'); }
}
