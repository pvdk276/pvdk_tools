<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Thói quen nhập liệu của từng người, học từ giao dịch họ lưu sau khi AI điền sẵn
 * (ghi nhanh, chat, quét hóa đơn). AI dùng lại để gợi ý chính xác hơn lần sau.
 *
 * - habit_key: từ khóa nội dung đã chuẩn hóa (vd "an pho", "co.op"), hoặc "*:{nguồn}" = mặc định chung theo nguồn
 *   (vd "*:receipt_transfer" — ảnh chuyển khoản thường trả bằng ngân hàng).
 * - field / value: trường đã chọn (category_id, payment_method, financial_account_id, credit_card_id) và giá trị.
 * - score: điểm tại thời điểm last_used_at (chọn lại +1, chủ động sửa +3 và vượt giá trị cũ); điểm hiện tại
 *   giảm một nửa mỗi 90 ngày không dùng — xem AiHabitService.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('ai_habits', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained()->cascadeOnDelete();
            $table->foreignId('member_id')->constrained('users')->cascadeOnDelete();
            $table->string('kind', 10);
            $table->string('habit_key', 100);
            $table->string('field', 40);
            $table->string('value', 40);
            $table->decimal('score', 12, 4)->default(0);
            $table->unsignedInteger('uses')->default(0);
            $table->timestamp('last_used_at')->nullable();
            $table->timestamps();
            $table->unique(['family_id', 'member_id', 'kind', 'habit_key', 'field', 'value'], 'ai_habits_unique');
            $table->index(['family_id', 'member_id', 'kind', 'habit_key'], 'ai_habits_lookup');
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('ai_habits');
    }
};
