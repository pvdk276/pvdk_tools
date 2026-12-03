<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    // Kế hoạch trả nợ trước hạn của một kỳ: phần gốc trả thêm và phí trả trước (đã cộng vào số dự kiến của kỳ).
    public function up(): void
    {
        Schema::table('liability_schedules', function (Blueprint $t) {
            $t->money('prepay_principal')->default(0)->after('planned_total');
            $t->money('prepay_fee')->default(0)->after('prepay_principal');
        });
    }

    public function down(): void
    {
        Schema::table('liability_schedules', fn (Blueprint $t) => $t->dropColumn(['prepay_principal', 'prepay_fee']));
    }
};
