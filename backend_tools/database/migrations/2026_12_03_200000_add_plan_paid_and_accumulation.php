<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // Mục 18.1: khoản chi nhập vào chỉ được lưu; tích "Đã thanh toán" mới tính là thực tế đã chi.
        Schema::table('transactions', function (Blueprint $table) {
            $table->timestamp('paid_at')->nullable()->after('confirmed_at');
            $table->boolean('paid_deduct_account')->default(false)->after('paid_at'); // đã trừ tài khoản/ghi nợ thẻ
            $table->foreignId('paid_remaining_item_id')->nullable()->after('paid_deduct_account')
                ->constrained('remaining_items'); // đã trừ vào Còn lại thực tế của mục này
        });

        // Khoản chi đã xác nhận trước đây đã trừ tài khoản → coi là đã thanh toán (không trừ Còn lại).
        DB::table('transactions')->where('kind', 'expense')->where('status', 'confirmed')
            ->update(['paid_at' => DB::raw('COALESCE(confirmed_at, created_at)'), 'paid_deduct_account' => true]);

        // Mục 18.1: Tích lũy kế hoạch/thực tế theo tháng, do người dùng nhập.
        Schema::table('finance_periods', function (Blueprint $table) {
            $table->money('accumulation_planned')->nullable()->after('status');
            $table->money('accumulation_actual')->nullable()->after('accumulation_planned');
        });
    }

    public function down(): void
    {
        Schema::table('finance_periods', fn (Blueprint $t) => $t->dropColumn(['accumulation_planned', 'accumulation_actual']));
        Schema::table('transactions', function (Blueprint $table) {
            $table->dropConstrainedForeignId('paid_remaining_item_id');
            $table->dropColumn(['paid_at', 'paid_deduct_account']);
        });
    }
};
