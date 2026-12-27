<?php

namespace App\Models\Browser;

use App\Models\Browser\Concerns\HasBackground;
use Illuminate\Database\Eloquent\Model;

/** Space của app_browser (vd Công việc): tên, biểu tượng, màu, ảnh nền. */
class BrowserSpace extends Model
{
    use HasBackground;

    protected $table = 'browser_spaces';

    protected $guarded = ['id'];

    protected $casts = ['color' => 'integer'];

    public function toApi(): array
    {
        return [
            'id' => $this->uid,
            'name' => $this->name,
            'icon' => $this->icon,
            'color' => $this->color,
            'background' => $this->background,
            'background_wide' => $this->background_wide,
        ];
    }
}
