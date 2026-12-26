<?php

namespace App\Models\Browser;

/** Trang yêu thích của chế độ riêng tư: chỉ điện thoại tải về, tiêu đề và địa chỉ được mã hóa. */
class BrowserPrivateBookmark extends BrowserBookmark
{
    protected $table = 'browser_private_bookmarks';

    protected $casts = ['title' => 'encrypted', 'url' => 'encrypted'];

    /** Băm kèm khóa của app: chỉ có cơ sở dữ liệu thì không dò ngược được địa chỉ. */
    public static function hashOf(string $url): string
    {
        return hash_hmac('sha256', $url, config('app.key'));
    }
}
