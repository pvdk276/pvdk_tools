<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Chi tiết ghi chú cho kế hoạch (khoản cố định, kế hoạch phát sinh): danh sách {name, amount} tự do,
 * giống chi tiết của giao dịch — chỉ để ghi chú, không ảnh hưởng số tiền kế hoạch.
 */
return new class extends Migration
{
    public function up(): void
    {
        foreach (['recurring_expenses', 'plan_items'] as $table) {
            Schema::table($table, fn (Blueprint $t) => $t->json('details')->nullable());
        }
    }

    public function down(): void
    {
        foreach (['recurring_expenses', 'plan_items'] as $table) {
            Schema::table($table, fn (Blueprint $t) => $t->dropColumn('details'));
        }
    }
};
