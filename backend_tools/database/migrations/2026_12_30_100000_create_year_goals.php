<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Mục tiêu + ghi chú theo năm tài chính.
 * goals: {metric: số mục tiêu}, metric ∈ income, expense, loan, saving, remaining, accumulation, total_assets
 * (cùng khóa với timeline). Đánh giá bằng số thực tế.
 * member_id: null = mục tiêu chung của gia đình; có giá trị = mục tiêu riêng của thành viên đó.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('year_goals', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->unsignedSmallInteger('year');
            $table->foreignId('member_id')->nullable()->constrained('users')->cascadeOnDelete();
            $table->json('goals')->nullable();
            $table->text('note')->nullable();
            $table->timestamps();
            $table->unique(['family_id', 'year', 'member_id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('year_goals');
    }
};
