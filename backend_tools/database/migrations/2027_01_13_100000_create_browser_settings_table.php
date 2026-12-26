<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Cài đặt app_browser theo tài khoản, tách nhóm TV / điện thoại (app chỉ nạp về, TV không lưu lại). */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('browser_settings', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->string('scope', 10);
            $t->json('data')->nullable();
            // Mã phiên bản ảnh nền, đồng thời là tên tệp trong storage; null = nền mặc định.
            $t->string('background', 32)->nullable();
            $t->timestamps();
            $t->unique(['user_id', 'scope']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('browser_settings');
    }
};
