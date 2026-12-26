<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Gửi vị trí trong tin nhắn; chia sẻ trực tiếp chỉ giữ vị trí mới nhất, không lưu đường đi. */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('browser_chat_messages', function (Blueprint $t) {
            $t->text('location')->nullable();
            $t->timestamp('live_until')->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('browser_chat_messages', fn (Blueprint $t) => $t->dropColumn(['location', 'live_until']));
    }
};
