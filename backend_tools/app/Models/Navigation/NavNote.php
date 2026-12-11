<?php

namespace App\Models\Navigation;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\SoftDeletes;

class NavNote extends Model
{
    use SoftDeletes;

    protected $table = 'navigation_notes';

    protected $dateFormat = 'Y-m-d H:i:s.v';

    protected $guarded = ['id', 'user_id'];

    protected function casts(): array
    {
        return [
            'lat' => 'float',
            'lng' => 'float',
            'heading' => 'float',
            'noted_at' => 'datetime',
            'client_updated_at' => 'datetime',
        ];
    }

    /** Dạng app dùng (giống RoadNote trong lib/core/notes.dart). */
    public function toSync(): array
    {
        return [
            'uid' => $this->uid,
            'id' => $this->uid,
            'text' => $this->text,
            'lat' => $this->lat,
            'lng' => $this->lng,
            'street' => $this->street,
            'heading' => $this->heading,
            'created_at' => $this->noted_at->toIso8601ZuluString(),
            'updated_at' => $this->client_updated_at->toIso8601ZuluString('millisecond'),
            'deleted' => $this->trashed(),
        ];
    }
}
