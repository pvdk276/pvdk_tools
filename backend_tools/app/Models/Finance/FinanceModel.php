<?php

namespace App\Models\Finance;

use App\Models\Concerns\HasOwnership;
use Illuminate\Database\Eloquent\Model;

abstract class FinanceModel extends Model
{
    use HasOwnership;

    protected $guarded = ['id', 'app_id', 'user_id', 'updated_by'];
}
