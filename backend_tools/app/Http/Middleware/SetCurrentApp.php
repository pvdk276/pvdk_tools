<?php

namespace App\Http\Middleware;

use App\Models\App;
use App\Support\CurrentApp;
use Closure;
use Illuminate\Http\Request;

/** Xác định tool đang được gọi: route middleware `app:finance`. */
class SetCurrentApp
{
    public function handle(Request $request, Closure $next, string $code)
    {
        $app = App::where('code', $code)->where('is_active', true)->first();
        abort_unless($app, 404, 'Ứng dụng không tồn tại hoặc đã tắt.');
        app(CurrentApp::class)->set($app);

        return $next($request);
    }
}
