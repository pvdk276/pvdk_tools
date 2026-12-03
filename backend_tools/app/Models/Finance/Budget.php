<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Relations\BelongsTo;

class Budget extends FinanceModel
{
    protected $casts = ['planned_amount' => 'decimal:2', 'paid_amount' => 'decimal:2', 'paid_at' => 'datetime'];

    public function category(): BelongsTo { return $this->belongsTo(Category::class); }
    public function period(): BelongsTo { return $this->belongsTo(FinancePeriod::class, 'finance_period_id'); }
}
