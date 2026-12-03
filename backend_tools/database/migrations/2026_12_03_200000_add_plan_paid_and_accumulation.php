<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // Mục 18.1: tích "Đã thanh toán" trên dòng kế hoạch → trừ vào Còn lại thực tế.
        Schema::table('budgets', function (Blueprint $table) {
            $table->timestamp('paid_at')->nullable()->after('note');
            $table->money('paid_amount')->nullable()->after('paid_at'); // số đã trừ vào Còn lại
            $table->foreignId('paid_remaining_item_id')->nullable()->after('paid_amount')->constrained('remaining_items');
        });

        // Mục 18.1: Tích lũy kế hoạch/thực tế theo tháng, do người dùng nhập.
        Schema::table('finance_periods', function (Blueprint $table) {
            $table->money('accumulation_planned')->nullable()->after('status');
            $table->money('accumulation_actual')->nullable()->after('accumulation_planned');
        });
    }

    public function down(): void
    {
        Schema::table('finance_periods', fn (Blueprint $t) => $t->dropColumn(['accumulation_planned', 'accumulation_actual']));
        Schema::table('budgets', function (Blueprint $table) {
            $table->dropConstrainedForeignId('paid_remaining_item_id');
            $table->dropColumn(['paid_at', 'paid_amount']);
        });
    }
};
