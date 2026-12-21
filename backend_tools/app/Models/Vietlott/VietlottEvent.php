<?php

namespace App\Models\Vietlott;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\SoftDeletes;

/** Sự kiện trên lịch của app_vietlot (đồng bộ giữa các máy). */
class VietlottEvent extends Model
{
    use SoftDeletes;

    protected $table = 'vietlott_events';

    protected $dateFormat = 'Y-m-d H:i:s.v';

    protected $guarded = ['id', 'user_id'];

    protected function casts(): array
    {
        return [
            'date' => 'date',
            'time' => 'integer',
            'remind' => 'boolean',
            'client_updated_at' => 'datetime',
        ];
    }

    /** Dạng app dùng (lib/data/events.dart). */
    public function toSync(): array
    {
        return [
            'uid' => $this->uid,
            'date' => $this->date->toDateString(),
            'title' => $this->title,
            'time' => $this->time,
            'note' => $this->note,
            'remind' => $this->remind,
            'updated_at' => $this->client_updated_at->toIso8601ZuluString('millisecond'),
            'deleted' => $this->trashed(),
        ];
    }
}
