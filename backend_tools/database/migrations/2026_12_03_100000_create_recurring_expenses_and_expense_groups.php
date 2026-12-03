<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // Khoản chi cố định hàng tháng (Internet, học phí, tiền nhà...).
        Schema::create('recurring_expenses', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->string('name');
            $table->foreignId('category_id')->constrained();
            $table->money('amount'); // số dự kiến mỗi tháng
            $table->string('payment_method', 20)->default('bank');
            $table->foreignId('financial_account_id')->nullable()->constrained();
            $table->foreignId('credit_card_id')->nullable()->constrained();
            $table->unsignedTinyInteger('day_of_month')->default(1);
            $table->date('start_period'); // ngày 1 của tháng tài chính bắt đầu áp dụng
            $table->date('end_period')->nullable(); // tháng cuối cùng còn áp dụng
            $table->text('note')->nullable();
            $table->timestamps();
            $table->softDeletes();
        });

        // Khoản chi có chi tiết (vd: "Đi về Tết" gồm nhiều khoản chi con).
        Schema::create('expense_groups', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->string('name');
            $table->money('planned_amount')->nullable();
            $table->date('start_date')->nullable();
            $table->string('status', 20)->default('open'); // open | closed
            $table->text('note')->nullable();
            $table->timestamps();
            $table->softDeletes();
        });

        Schema::table('transactions', function (Blueprint $table) {
            $table->foreignId('recurring_expense_id')->nullable()->after('credit_card_id')->constrained();
            $table->date('recurring_period')->nullable()->after('recurring_expense_id');
            $table->foreignId('expense_group_id')->nullable()->after('recurring_period')->constrained();
            $table->index(['recurring_expense_id', 'recurring_period']);
        });
    }

    public function down(): void
    {
        Schema::table('transactions', function (Blueprint $table) {
            // Xóa khóa ngoại trước: MySQL đang dùng index (recurring_expense_id, recurring_period) cho khóa ngoại.
            $table->dropConstrainedForeignId('expense_group_id');
            $table->dropForeign(['recurring_expense_id']);
            $table->dropIndex(['recurring_expense_id', 'recurring_period']);
            $table->dropColumn('recurring_expense_id');
            $table->dropColumn('recurring_period');
        });
        Schema::dropIfExists('expense_groups');
        Schema::dropIfExists('recurring_expenses');
    }
};
