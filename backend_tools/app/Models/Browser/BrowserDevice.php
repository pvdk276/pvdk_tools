<?php

namespace App\Models\Browser;

use Illuminate\Database\Eloquent\Model;

/** TV đang đăng nhập app_browser. */
class BrowserDevice extends Model
{
    protected $table = 'browser_devices';

    protected $guarded = ['id', 'user_id'];

    protected function casts(): array
    {
        return [
            'secret' => 'encrypted',
            'last_seen_at' => 'datetime',
        ];
    }

    /** Dạng app dùng (lib/remote/tv_device.dart). */
    public function toApi(): array
    {
        return [
            'uid' => $this->uid,
            'name' => $this->name,
            'secret' => $this->secret,
            'last_seen_at' => $this->last_seen_at?->toIso8601String(),
        ];
    }
}
