<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('families', function (Blueprint $table) {
            // Ngày bắt đầu tháng tài chính (1-31, tự kẹp theo số ngày của tháng).
            // VD 15: "tháng 1" = 15/01 → 14/02.
            $table->unsignedTinyInteger('month_start_day')->default(1)->after('base_currency');
        });
    }

    public function down(): void
    {
        Schema::table('families', fn (Blueprint $t) => $t->dropColumn('month_start_day'));
    }
};
