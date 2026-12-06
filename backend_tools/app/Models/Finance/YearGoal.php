<?php

namespace App\Models\Finance;

/** Mục tiêu + ghi chú của một năm tài chính (goals: {metric: số mục tiêu}). */
class YearGoal extends FinanceModel
{
    /** Chỉ số có thể đặt mục tiêu (cùng khóa với timeline). */
    public const METRICS = ['income', 'expense', 'loan', 'saving', 'remaining', 'accumulation', 'total_assets'];

    protected $casts = [
        'year' => 'integer',
        'member_id' => 'integer',
        'goals' => 'array',
    ];
}
