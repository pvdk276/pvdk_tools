<?php

namespace App\Models\Browser;

use Illuminate\Database\Eloquent\Model;

/** Kho mật khẩu của một tài khoản: chỉ giữ khóa đã được app khóa lại bằng mật khẩu đồng bộ. */
class BrowserPasswordVault extends Model
{
    protected $table = 'browser_password_vaults';

    protected $guarded = ['id'];

    public function toApi(): array
    {
        return ['id' => $this->vault, 'salt' => $this->salt, 'key' => $this->wrapped_key];
    }
}
