<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Tool app_browser (route middleware `app:browser`): trang yêu thích theo tài khoản và danh sách TV
 * đã đăng nhập (kèm khóa mã hóa lệnh) để điện thoại cùng tài khoản điều khiển qua Pusher.
 */
return new class extends Migration
{
    public function up(): void
    {
        DB::table('apps')->updateOrInsert(['code' => 'browser'], [
            'name' => 'KP Browser',
            'description' => 'Trình duyệt web cho Android TV và điện thoại, điều khiển TV bằng điện thoại',
            'is_active' => true,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        Schema::create('browser_devices', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->uuid('uid');
            $t->string('name', 100);
            // Khóa AES mã hóa lệnh điều khiển đi qua Pusher (lưu dạng mã hóa bằng APP_KEY).
            $t->text('secret');
            // Token đăng nhập của TV: gỡ TV khỏi tài khoản thì thu hồi luôn.
            $t->unsignedBigInteger('token_id')->nullable();
            $t->timestamp('last_seen_at')->nullable();
            $t->timestamps();
            $t->unique(['user_id', 'uid']);
        });

        Schema::create('browser_bookmarks', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->string('title', 255);
            $t->text('url');
            $t->char('url_hash', 64);
            $t->timestamps();
            $t->unique(['user_id', 'url_hash']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('browser_bookmarks');
        Schema::dropIfExists('browser_devices');
        DB::table('apps')->where('code', 'browser')->delete();
    }
};
