<?php

namespace App\Models\Browser;

use App\Models\Browser\Concerns\HasBackground;
use Illuminate\Database\Eloquent\Model;

/** Space của app_browser (vd Công việc): tên, biểu tượng, màu, ảnh nền, widget. */
class BrowserSpace extends Model
{
    use HasBackground;

    /** Widget ở trang bắt đầu: chat, tắt, một AI, hoặc địa chỉ trang web. */
    public const WIDGET = ['string', 'max:2048', 'regex:/^(chat|off|ai:[a-z]{1,20}|https?:\/\/\S+)$/'];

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
            // Rỗng = theo space Chung.
            'widget' => $this->widget ?? '',
            'background' => $this->background,
            'background_wide' => $this->background_wide,
        ];
    }
}
