<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Còn lại thực tế cuối tháng tài chính nhập tay (ghi đè số tự tính; null = tự tính).
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('finance_periods', function (Blueprint $table) {
            $table->money('remaining_actual')->nullable()->after('remaining_planned');
        });
    }

    public function down(): void
    {
        Schema::table('finance_periods', fn (Blueprint $t) => $t->dropColumn('remaining_actual'));
    }
};
