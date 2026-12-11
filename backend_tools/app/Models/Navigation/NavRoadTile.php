<?php

namespace App\Models\Navigation;

use Illuminate\Database\Eloquent\Model;

/** Dữ liệu đường chính của một ô ~2,2 km (xem RoadInfoService::area). */
class NavRoadTile extends Model
{
    protected $table = 'navigation_road_tiles';

    protected $guarded = ['id'];

    protected function casts(): array
    {
        return ['data' => 'array', 'fetched_at' => 'datetime'];
    }
}
