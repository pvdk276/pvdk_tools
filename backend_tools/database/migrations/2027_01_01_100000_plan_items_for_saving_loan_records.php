<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Kế hoạch lẻ tích lũy / vay có ô "Đã thanh toán" như các khoản khác:
 *  - plan_items.kind thêm loan (kế hoạch trả vay thêm), liability_id = khoản vay liên quan (không bắt buộc);
 *  - transactions.plan_record_id: khoản thu/chi ghi khi tích khoản kế hoạch tích lũy / vay
 *    (không dùng plan_item_id vì cột đó là thực tế của kế hoạch thu/chi);
 *  - asset_contributions.plan_item_id: thay đổi giá trị tài sản khi tích kế hoạch tích lũy
 *    (tiền đi qua khoản thu/chi, bản ghi này không ghi bút toán tài khoản).
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('plan_items', function (Blueprint $table) {
            $table->foreignId('liability_id')->nullable()->after('asset_id')->constrained('liabilities')->nullOnDelete();
        });
        Schema::table('transactions', function (Blueprint $table) {
            $table->foreignId('plan_record_id')->nullable()->after('plan_item_id')->constrained('plan_items')->nullOnDelete();
        });
        Schema::table('asset_contributions', function (Blueprint $table) {
            $table->foreignId('plan_item_id')->nullable()->after('recurring_period')->constrained('plan_items')->nullOnDelete();
        });
    }

    public function down(): void
    {
        Schema::table('asset_contributions', fn (Blueprint $t) => $t->dropConstrainedForeignId('plan_item_id'));
        Schema::table('transactions', fn (Blueprint $t) => $t->dropConstrainedForeignId('plan_record_id'));
        Schema::table('plan_items', fn (Blueprint $t) => $t->dropConstrainedForeignId('liability_id'));
    }
};
