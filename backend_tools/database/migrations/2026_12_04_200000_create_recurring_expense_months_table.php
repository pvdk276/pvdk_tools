<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // Dữ liệu riêng từng tháng của khoản chi cố định: tháng đã qua được chốt lại,
        // sửa cài đặt chung không ảnh hưởng; tháng nào cũng sửa riêng được.
        Schema::create('recurring_expense_months', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->foreignId('recurring_expense_id')->constrained();
            $table->date('period'); // ngày 1 của tháng tài chính
            $table->string('name');
            $table->foreignId('category_id')->constrained();
            $table->money('amount');
            $table->string('payment_method', 20)->default('bank');
            $table->foreignId('financial_account_id')->nullable()->constrained();
            $table->foreignId('credit_card_id')->nullable()->constrained();
            $table->unsignedTinyInteger('day_of_month')->default(1);
            $table->text('note')->nullable();
            $table->boolean('is_custom')->default(false); // người dùng sửa riêng tháng này
            $table->boolean('is_skipped')->default(false); // bỏ khoản này trong tháng
            $table->timestamps();
            $table->unique(['recurring_expense_id', 'period']);
            $table->index(['family_id', 'period']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('recurring_expense_months');
    }
};
