<?php

namespace App\Models\Navigation;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\SoftDeletes;

class NavFavorite extends Model
{
    use SoftDeletes;

    protected $table = 'navigation_favorites';

    protected $dateFormat = 'Y-m-d H:i:s.v';

    protected $guarded = ['id', 'user_id'];

    protected function casts(): array
    {
        return ['lat' => 'float', 'lng' => 'float', 'client_updated_at' => 'datetime'];
    }

    /** Dạng app dùng (giống lib/core/favorites.dart). */
    public function toSync(): array
    {
        return [
            'uid' => $this->uid,
            'id' => $this->place_id,
            'name' => $this->name,
            'address' => $this->address,
            'lat' => $this->lat,
            'lng' => $this->lng,
            'updated_at' => $this->client_updated_at->toIso8601ZuluString('millisecond'),
            'deleted' => $this->trashed(),
        ];
    }
}
