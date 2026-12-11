<?php

namespace App\Models\Navigation;

use Illuminate\Database\Eloquent\Model;

/** Vùng bản đồ người dùng chọn để máy chủ tải sẵn dữ liệu đường (xem RoadRegionService). */
class NavRoadRegion extends Model
{
    protected $table = 'navigation_road_regions';

    protected $guarded = ['id', 'user_id'];

    protected function casts(): array
    {
        return [
            'south' => 'float', 'west' => 'float', 'north' => 'float', 'east' => 'float',
            'fresh_after' => 'datetime', 'finished_at' => 'datetime',
        ];
    }

    public function toApi(): array
    {
        return [
            'id' => $this->id,
            'name' => $this->name,
            'south' => $this->south, 'west' => $this->west, 'north' => $this->north, 'east' => $this->east,
            'tiles_total' => $this->tiles_total,
            'tiles_done' => $this->tiles_done,
            'status' => $this->status,
            'error' => $this->error,
            'created_at' => $this->created_at?->toIso8601ZuluString(),
            'finished_at' => $this->finished_at?->toIso8601ZuluString(),
        ];
    }
}
