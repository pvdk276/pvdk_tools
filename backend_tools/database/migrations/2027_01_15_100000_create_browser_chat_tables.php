<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Nhắn tin trong gia đình (app_browser), máy nhận thông báo Firebase, và lịch sử truy cập của TV. */
return new class extends Migration
{
    public function up(): void
    {
        // Tin cả nhà: có family_id. Tin riêng: có recipient_id.
        Schema::create('browser_chat_messages', function (Blueprint $t) {
            $t->id();
            $t->foreignId('family_id')->nullable()->constrained()->cascadeOnDelete();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->foreignId('recipient_id')->nullable()->constrained('users')->cascadeOnDelete();
            // App gửi lại khi mạng chập chờn không tạo tin trùng.
            $t->string('client_id', 32);
            $t->text('body')->nullable();
            $t->string('file', 40)->nullable()->index();
            $t->string('file_kind', 10)->nullable();
            $t->string('file_name', 200)->nullable();
            $t->string('file_mime', 120)->nullable();
            $t->unsignedBigInteger('file_size')->nullable();
            $t->boolean('has_thumb')->default(false);
            $t->unsignedInteger('width')->nullable();
            $t->unsignedInteger('height')->nullable();
            $t->timestamps();
            $t->unique(['user_id', 'client_id']);
            $t->index(['family_id', 'id']);
            $t->index(['recipient_id', 'user_id', 'id']);
            $t->index('created_at');
        });

        Schema::create('browser_chat_reads', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->string('thread', 24);
            $t->unsignedBigInteger('last_id');
            $t->unique(['user_id', 'thread']);
        });

        Schema::create('browser_push_tokens', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            // Đăng xuất / thu hồi phiên thì tự ngừng nhận thông báo.
            $t->foreignId('token_id')->constrained('personal_access_tokens')->cascadeOnDelete();
            $t->char('hash', 64)->unique();
            $t->text('token');
            $t->timestamps();
        });

        Schema::create('browser_history', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->string('title', 255);
            $t->text('url');
            $t->char('url_hash', 64);
            $t->timestamp('visited_at')->index();
            $t->unique(['user_id', 'url_hash']);
        });
    }

    public function down(): void
    {
        foreach (['browser_history', 'browser_push_tokens', 'browser_chat_reads', 'browser_chat_messages'] as $t) {
            Schema::dropIfExists($t);
        }
    }
};
