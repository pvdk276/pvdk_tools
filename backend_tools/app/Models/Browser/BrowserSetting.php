<?php

namespace App\Models\Browser;

use App\Models\Browser\Concerns\HasBackground;
use Illuminate\Database\Eloquent\Model;

/** Cài đặt app_browser của một tài khoản cho một nhóm máy (`tv` hoặc `phone`). */
class BrowserSetting extends Model
{
    use HasBackground;

    protected $table = 'browser_settings';

    protected $guarded = ['id', 'user_id'];

    protected function casts(): array
    {
        return ['data' => 'array'];
    }

    /** Dạng app dùng (lib/core/settings.dart). */
    public function toApi(): array
    {
        return [
            'data' => (object) ($this->data ?? []),
            'background' => $this->background,
            'background_wide' => $this->background_wide,
        ];
    }
}
