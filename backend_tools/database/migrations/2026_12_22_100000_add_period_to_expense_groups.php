<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Khoản chi có chi tiết áp dụng cho một tháng tài chính (như khoản chi cố định nhưng chỉ trong tháng đó):
 *  - period: ngày 1 của tháng tài chính áp dụng (null = không gắn tháng, không tính vào kế hoạch);
 *  - paid_at: đã tích "Đã thanh toán" cho cả khoản.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('expense_groups', function (Blueprint $table) {
            $table->date('period')->nullable()->after('start_date');
            $table->timestamp('paid_at')->nullable()->after('period');
            $table->index(['family_id', 'period']);
        });
    }

    public function down(): void
    {
        Schema::table('expense_groups', function (Blueprint $table) {
            $table->dropIndex(['family_id', 'period']);
            $table->dropColumn(['period', 'paid_at']);
        });
    }
};
