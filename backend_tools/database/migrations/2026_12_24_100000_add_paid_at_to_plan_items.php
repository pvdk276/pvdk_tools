<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Khoản kế hoạch chi/thu: tích "Đã thanh toán" / "Đã nhận" (như khoản cố định). */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('plan_items', fn (Blueprint $t) => $t->timestamp('paid_at')->nullable()->after('note'));
    }

    public function down(): void
    {
        Schema::table('plan_items', fn (Blueprint $t) => $t->dropColumn('paid_at'));
    }
};
