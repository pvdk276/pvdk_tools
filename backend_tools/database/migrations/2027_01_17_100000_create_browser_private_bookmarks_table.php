<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Yêu thích của chế độ riêng tư. Bảng riêng để TV và bản app cũ không bao giờ nhận được; nội dung mã hóa. */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('browser_private_bookmarks', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->text('title');
            $t->text('url');
            $t->char('url_hash', 64);
            $t->timestamps();
            $t->unique(['user_id', 'url_hash']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('browser_private_bookmarks');
    }
};
