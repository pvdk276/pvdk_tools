<?php

use App\Http\Middleware\EnsureFamilyMember;
use App\Http\Middleware\MemberWriteGuard;
use App\Http\Middleware\SetCurrentApp;
use App\Support\CurrentApp;
use Illuminate\Database\QueryException;
use Illuminate\Foundation\Application;
use Illuminate\Foundation\Configuration\Exceptions;
use Illuminate\Foundation\Configuration\Middleware;
use Illuminate\Http\Request;

return Application::configure(basePath: dirname(__DIR__))
    ->withRouting(
        web: __DIR__.'/../routes/web.php',
        api: __DIR__.'/../routes/api.php',
        commands: __DIR__.'/../routes/console.php',
        health: '/up',
    )
    ->withMiddleware(function (Middleware $middleware): void {
        $middleware->alias([
            'app' => SetCurrentApp::class,
            'family.member' => EnsureFamilyMember::class,
            'member.guard' => MemberWriteGuard::class,
            'family.cache' => \App\Http\Middleware\CacheFamilyResponse::class,
        ]);
    })
    ->withExceptions(function (Exceptions $exceptions): void {
        $exceptions->shouldRenderJsonWhen(fn ($request) => $request->is('api/*') || $request->expectsJson());
        // App navigation: không trả câu SQL ra ngoài (kể cả khi APP_DEBUG=true); chi tiết vẫn ghi trong log.
        // Mất kết nối / quá tải MySQL trả 503 để app chuyển sang dữ liệu đã lưu trên máy.
        $exceptions->render(function (QueryException $e, Request $request) {
            if (! $request->is('api/navigation/*')) {
                return null;
            }
            $code = (int) ($e->errorInfo[1] ?? $e->getCode());
            $temporary = in_array($code, [1040, 1205, 1213, 2002, 2003, 2006, 2013], true);

            return response()->json([
                'message' => $temporary ? 'Máy chủ dữ liệu tạm thời không kết nối được, thử lại sau.' : 'Máy chủ đang gặp lỗi, thử lại sau ít phút.',
            ], $temporary ? 503 : 500);
        });
    })
    ->withSingletons([CurrentApp::class])
    ->create();
