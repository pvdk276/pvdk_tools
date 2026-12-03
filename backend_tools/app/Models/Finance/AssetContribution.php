<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\MorphMany;

/** Gửi thêm tiền vào tài sản tích lũy (vd gửi tiết kiệm hàng tháng). */
class AssetContribution extends FinanceModel
{
    protected $casts = [
        'contribution_date' => 'date:Y-m-d',
        'recurring_period' => 'date:Y-m-d',
        'amount' => 'decimal:2',
        'cancelled_at' => 'datetime',
    ];

    public function asset(): BelongsTo { return $this->belongsTo(Asset::class); }
    public function account(): BelongsTo { return $this->belongsTo(FinancialAccount::class, 'financial_account_id'); }
    public function accountEntries(): MorphMany { return $this->morphMany(AccountEntry::class, 'source'); }
}
