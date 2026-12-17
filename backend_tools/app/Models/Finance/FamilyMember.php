<?php

namespace App\Models\Finance;

use App\Models\User;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class FamilyMember extends FinanceModel
{
    protected $casts = ['appearance' => 'array'];

    /** Ảnh nền giao diện chỉ trả qua API giao diện riêng. */
    protected $hidden = ['hero_image'];

    public function family(): BelongsTo { return $this->belongsTo(Family::class); }
    public function member(): BelongsTo { return $this->belongsTo(User::class, 'member_id'); }
}
