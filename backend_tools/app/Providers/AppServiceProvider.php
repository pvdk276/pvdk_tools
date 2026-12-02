<?php

namespace App\Providers;

use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\ServiceProvider;

class AppServiceProvider extends ServiceProvider
{
    /**
     * Register any application services.
     */
    public function register(): void
    {
        //
    }

    /**
     * Bootstrap any application services.
     */
    public function boot(): void
    {
        /*
         * Cột sở hữu chung cho mọi bảng nghiệp vụ của các tool:
         * - app_id: tool nào sở hữu bản ghi (bảng apps)
         * - user_id: người tạo bản ghi (user dùng chung giữa các tool)
         * - updated_by: người sửa gần nhất
         */
        Blueprint::macro('ownership', function () {
            /** @var Blueprint $this */
            $this->foreignId('app_id')->constrained('apps');
            $this->foreignId('user_id')->constrained('users');
            $this->foreignId('updated_by')->nullable()->constrained('users');
        });

        /* Số tiền: DECIMAL(18,2), không dùng FLOAT. */
        Blueprint::macro('money', function (string $column) {
            /** @var Blueprint $this */
            return $this->decimal($column, 18, 2);
        });
    }
}
