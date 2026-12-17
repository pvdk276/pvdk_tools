<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Hạng mục của khoản chi có chi tiết mà giao dịch thuộc về (khóa trong expense_groups.details[].key).
 * null = chưa phân hạng mục.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('transactions', function (Blueprint $t) {
            $t->string('expense_group_item', 36)->nullable()->after('expense_group_id');
        });
    }

    public function down(): void
    {
        Schema::table('transactions', fn (Blueprint $t) => $t->dropColumn('expense_group_item'));
    }
};
