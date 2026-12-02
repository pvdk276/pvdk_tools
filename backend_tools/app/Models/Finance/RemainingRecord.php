<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Relations\BelongsTo;

class RemainingRecord extends FinanceModel
{
    protected $casts = ['planned_amount' => 'decimal:2', 'actual_amount' => 'decimal:2'];

    public function item(): BelongsTo { return $this->belongsTo(RemainingItem::class, 'remaining_item_id'); }
}
