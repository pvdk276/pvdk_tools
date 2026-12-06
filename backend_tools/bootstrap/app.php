<?php

use App\Http\Middleware\EnsureFamilyMember;
use App\Http\Middleware\MemberWriteGuard;
use App\Http\Middleware\SetCurrentApp;
use App\Support\CurrentApp;
use Illuminate\Foundation\Application;
use Illuminate\Foundation\Configuration\Exceptions;
use Illuminate\Foundation\Configuration\Middleware;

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
    })
    ->withSingletons([CurrentApp::class])
    ->create();
