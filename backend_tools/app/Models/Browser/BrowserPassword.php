<?php

namespace App\Models\Browser;

use Illuminate\Database\Eloquent\Model;

/** Một mật khẩu đã lưu; `uid` và `data` do app tạo từ khóa riêng, máy chủ không biết là trang nào. */
class BrowserPassword extends Model
{
    protected $table = 'browser_passwords';

    protected $guarded = ['id'];
}
