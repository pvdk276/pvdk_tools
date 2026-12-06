<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Thành viên phụ trách kế hoạch: chủ hộ gán khoản cố định / kế hoạch thu-chi phát sinh cho một thành viên.
 * null = kế hoạch chung của gia đình.
 */
return new class extends Migration
{
    public function up(): void
    {
        foreach (['recurring_expenses', 'plan_items'] as $table) {
            Schema::table($table, function (Blueprint $t) {
                $t->foreignId('assignee_id')->nullable()->constrained('users')->nullOnDelete();
            });
        }
    }

    public function down(): void
    {
        foreach (['recurring_expenses', 'plan_items'] as $table) {
            Schema::table($table, fn (Blueprint $t) => $t->dropConstrainedForeignId('assignee_id'));
        }
    }
};
