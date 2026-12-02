<?php

namespace App\Support;

use App\Models\App;

/**
 * Giữ tool (app) đang được gọi trong request hiện tại.
 * Middleware `app:{code}` sẽ set; nếu chưa set thì mặc định app finance.
 */
class CurrentApp
{
    private ?App $app = null;

    public function set(App $app): void
    {
        $this->app = $app;
    }

    public function get(): App
    {
        return $this->app ??= App::where('code', 'finance')->firstOrFail();
    }

    public function id(): int
    {
        return $this->get()->id;
    }
}
