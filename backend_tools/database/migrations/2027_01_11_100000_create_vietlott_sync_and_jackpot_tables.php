<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * app_vietlot:
 * - Ví vé và sự kiện lịch đồng bộ giữa các máy của một tài khoản (app lưu trên máy trước rồi đồng bộ:
 *   uid do app sinh, client_updated_at để bản sửa mới hơn thắng, xóa mềm để máy khác xóa theo).
 * - Lịch sử giá trị Jackpot lấy từ trang kết quả vietlott.vn (dùng chung, không theo người dùng).
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('vietlott_tickets', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->string('uid', 64);
            $t->string('game', 16);
            $t->unsignedInteger('draw_id');
            $t->json('numbers');
            $t->unsignedTinyInteger('special')->nullable();
            $t->boolean('seen')->default(false);
            $t->timestamp('client_created_at', 3)->nullable();
            $t->timestamp('client_updated_at', 3);
            $t->timestamps(3);
            $t->softDeletes();
            $t->unique(['user_id', 'uid']);
            $t->index(['user_id', 'updated_at']);
        });

        Schema::create('vietlott_events', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->string('uid', 64);
            $t->date('date');
            $t->string('title', 255);
            // Phút trong ngày (0–1439); null = cả ngày.
            $t->unsignedSmallInteger('time')->nullable();
            $t->string('note', 1000)->default('');
            $t->boolean('remind')->default(true);
            $t->timestamp('client_updated_at', 3);
            $t->timestamps(3);
            $t->softDeletes();
            $t->unique(['user_id', 'uid']);
            $t->index(['user_id', 'updated_at']);
        });

        Schema::create('vietlott_jackpots', function (Blueprint $t) {
            $t->id();
            $t->string('game', 16);
            $t->unsignedInteger('draw_id');
            $t->date('draw_date');
            // Giá trị giải lớn nhất của kỳ (Jackpot / Jackpot 1 / Độc Đắc), đồng.
            $t->unsignedBigInteger('jackpot');
            // Power 6/55: Jackpot 2.
            $t->unsignedBigInteger('jackpot2')->nullable();
            // Số người trúng giải lớn nhất (0 = tiếp tục tích lũy sang kỳ sau).
            $t->unsignedInteger('winners')->nullable();
            $t->unsignedInteger('winners2')->nullable();
            $t->timestamps();
            $t->unique(['game', 'draw_id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('vietlott_jackpots');
        Schema::dropIfExists('vietlott_events');
        Schema::dropIfExists('vietlott_tickets');
    }
};
