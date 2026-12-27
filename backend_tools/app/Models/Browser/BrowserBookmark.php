<?php

namespace App\Models\Browser;

use Illuminate\Database\Eloquent\Model;

/** Trang yêu thích của app_browser (dùng chung giữa điện thoại và TV). */
class BrowserBookmark extends Model
{
    protected $table = 'browser_bookmarks';

    protected $guarded = ['id', 'user_id'];

    public static function hashOf(string $url): string
    {
        return hash('sha256', $url);
    }

    public function toApi(): array
    {
        return ['title' => $this->title, 'url' => $this->url, 'folder' => $this->folder ?? ''];
    }
}
