<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Chi tiết ghi chú {name, amount} cho khoản chi có chi tiết: chỉ để ghi chú, không ảnh hưởng số tiền. */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('expense_groups', fn (Blueprint $t) => $t->json('details')->nullable());
    }

    public function down(): void
    {
        Schema::table('expense_groups', fn (Blueprint $t) => $t->dropColumn('details'));
    }
};
