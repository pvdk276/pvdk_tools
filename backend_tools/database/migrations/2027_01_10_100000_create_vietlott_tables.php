<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Tool app_vietlot (route middleware `app:vietlott`): hồ sơ tử vi của người dùng (ngày sinh, giới tính),
 * đoạn lời bói (AI viết hoặc người dùng tự sửa) và lịch mua vé AI tạo tiếp từ đoạn đó.
 */
return new class extends Migration
{
    public function up(): void
    {
        DB::table('apps')->updateOrInsert(['code' => 'vietlott'], [
            'name' => 'Vietlott Thống kê',
            'description' => 'Thống kê kết quả Vietlott, ví vé tự dò, xem bói và lịch mua vé',
            'is_active' => true,
            'created_at' => now(),
            'updated_at' => now(),
        ]);

        Schema::create('vietlott_profiles', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->unique()->constrained()->cascadeOnDelete();
            $t->date('birth_date');
            // Giờ sinh HH:MM (không bắt buộc) — dùng để tính canh giờ sinh (Tý, Sửu…).
            $t->time('birth_time')->nullable();
            $t->string('gender', 10);
            // Đoạn lời bói hiện tại: AI viết hoặc người dùng sửa / thay bằng đoạn của mình.
            $t->text('fortune_text')->nullable();
            $t->boolean('fortune_custom')->default(false);
            $t->timestamp('fortune_at')->nullable();
            // Lịch mua vé: đoạn AI viết tiếp + danh sách {date, time, game, draw_time, reason}.
            $t->text('schedule_text')->nullable();
            $t->json('schedule')->nullable();
            $t->timestamp('schedule_at')->nullable();
            $t->timestamps();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('vietlott_profiles');
        DB::table('apps')->where('code', 'vietlott')->delete();
    }
};
