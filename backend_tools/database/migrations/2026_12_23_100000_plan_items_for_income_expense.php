<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Kế hoạch thu/chi phát sinh thêm theo từng khoản riêng (nội dung là chính, loại chỉ để thống kê):
 *  - plan_items.kind thêm expense | income, có category_id;
 *  - giao dịch gắn được vào khoản kế hoạch (transactions.plan_item_id) → thực tế của khoản đó.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('plan_items', function (Blueprint $table) {
            $table->foreignId('category_id')->nullable()->after('asset_id')->constrained();
        });
        Schema::table('transactions', function (Blueprint $table) {
            $table->foreignId('plan_item_id')->nullable()->after('expense_group_id')->constrained();
        });
    }

    public function down(): void
    {
        Schema::table('transactions', fn (Blueprint $t) => $t->dropConstrainedForeignId('plan_item_id'));
        Schema::table('plan_items', fn (Blueprint $t) => $t->dropConstrainedForeignId('category_id'));
    }
};
