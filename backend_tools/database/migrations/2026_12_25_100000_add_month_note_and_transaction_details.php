<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * - Ghi chú cho từng tháng tài chính (finance_periods.note).
 * - Chi tiết ghi chú của giao dịch (transactions.details): danh sách {name, amount} tự do, chỉ để ghi chú,
 *   không ảnh hưởng số tiền giao dịch.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('finance_periods', fn (Blueprint $t) => $t->text('note')->nullable());
        Schema::table('transactions', fn (Blueprint $t) => $t->json('details')->nullable()->after('note'));
    }

    public function down(): void
    {
        Schema::table('finance_periods', fn (Blueprint $t) => $t->dropColumn('note'));
        Schema::table('transactions', fn (Blueprint $t) => $t->dropColumn('details'));
    }
};
