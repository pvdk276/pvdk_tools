<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Địa điểm yêu thích và ghi chú đoạn đường của app_navigation, đồng bộ giữa các máy của một tài khoản.
 * App lưu trên máy trước (dùng được khi mất mạng) rồi đồng bộ: uid do app sinh, client_updated_at để
 * bản sửa mới hơn thắng, xóa mềm để máy khác biết mà xóa theo.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('navigation_favorites', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->string('uid', 64);
            $t->string('place_id', 300)->default('');
            $t->string('name', 255);
            $t->string('address', 500)->default('');
            $t->decimal('lat', 10, 7);
            $t->decimal('lng', 10, 7);
            $t->timestamp('client_updated_at', 3);
            $t->timestamps(3);
            $t->softDeletes();
            $t->unique(['user_id', 'uid']);
            $t->index(['user_id', 'updated_at']);
        });

        Schema::create('navigation_notes', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->string('uid', 64);
            $t->string('text', 500);
            $t->decimal('lat', 10, 7);
            $t->decimal('lng', 10, 7);
            $t->string('street', 255)->nullable();
            $t->float('heading')->nullable();
            $t->timestamp('noted_at');
            $t->timestamp('client_updated_at', 3);
            $t->timestamps(3);
            $t->softDeletes();
            $t->unique(['user_id', 'uid']);
            $t->index(['user_id', 'updated_at']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('navigation_notes');
        Schema::dropIfExists('navigation_favorites');
    }
};
