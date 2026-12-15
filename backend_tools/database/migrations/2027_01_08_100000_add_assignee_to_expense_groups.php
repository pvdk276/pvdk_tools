<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Thành viên phụ trách khoản chi có chi tiết (giống khoản cố định / kế hoạch phát sinh).
 * null = kế hoạch chung của gia đình.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('expense_groups', function (Blueprint $t) {
            $t->foreignId('assignee_id')->nullable()->constrained('users')->nullOnDelete();
        });
    }

    public function down(): void
    {
        Schema::table('expense_groups', fn (Blueprint $t) => $t->dropConstrainedForeignId('assignee_id'));
    }
};
