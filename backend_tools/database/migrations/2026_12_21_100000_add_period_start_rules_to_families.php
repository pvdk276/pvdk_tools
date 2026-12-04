<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Lịch sử ngày bắt đầu tháng tài chính: [{from: năm*12+tháng, day}].
 * Đổi ngày bắt đầu không làm thay đổi khoảng ngày của các tháng cũ.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('families', function (Blueprint $table) {
            $table->json('period_start_rules')->nullable()->after('month_start_day');
        });
    }

    public function down(): void
    {
        Schema::table('families', fn (Blueprint $t) => $t->dropColumn('period_start_rules'));
    }
};
