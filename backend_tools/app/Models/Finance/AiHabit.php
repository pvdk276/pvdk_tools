<?php

namespace App\Models\Finance;

/** Một lựa chọn quen thuộc của thành viên khi nhập giao dịch (xem AiHabitService). */
class AiHabit extends FinanceModel
{
    protected $casts = [
        'member_id' => 'integer',
        'score' => 'float',
        'uses' => 'integer',
        'last_used_at' => 'datetime',
    ];
}
