<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Mật khẩu đã lưu của KP Browser. App mã hóa trước khi gửi: máy chủ không có khóa nên không đọc được. */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('browser_password_vaults', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->unique()->constrained()->cascadeOnDelete();
            $t->char('vault', 32);
            $t->string('salt', 64);
            // Khóa của kho, đã khóa lại bằng mật khẩu đồng bộ.
            $t->string('wrapped_key', 255);
            $t->timestamps();
        });
        Schema::create('browser_passwords', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->char('uid', 64);
            $t->text('data');
            $t->timestamps();
            $t->unique(['user_id', 'uid']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('browser_passwords');
        Schema::dropIfExists('browser_password_vaults');
    }
};
