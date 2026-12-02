<?php

namespace App\Models\Finance;

class LiabilityScheduleEdit extends FinanceModel
{
    protected $casts = ['before' => 'array', 'after' => 'array'];
}
