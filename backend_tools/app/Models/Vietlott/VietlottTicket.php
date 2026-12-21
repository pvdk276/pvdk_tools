<?php

namespace App\Models\Vietlott;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\SoftDeletes;

/** Vé trong Ví vé của app_vietlot (đồng bộ giữa các máy). */
class VietlottTicket extends Model
{
    use SoftDeletes;

    protected $table = 'vietlott_tickets';

    protected $dateFormat = 'Y-m-d H:i:s.v';

    protected $guarded = ['id', 'user_id'];

    protected function casts(): array
    {
        return [
            'numbers' => 'array',
            'seen' => 'boolean',
            'client_created_at' => 'datetime',
            'client_updated_at' => 'datetime',
        ];
    }

    /** Dạng app dùng (lib/data/wallet.dart). */
    public function toSync(): array
    {
        return [
            'uid' => $this->uid,
            'game' => $this->game,
            'draw' => $this->draw_id,
            'numbers' => $this->numbers,
            'special' => $this->special,
            'seen' => $this->seen,
            'created_at' => $this->client_created_at?->toIso8601ZuluString('millisecond'),
            'updated_at' => $this->client_updated_at->toIso8601ZuluString('millisecond'),
            'deleted' => $this->trashed(),
        ];
    }
}
