<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Khoản có chi tiết dùng cho cả chi và thu: kind = expense (khoản chi có chi tiết) | income (khoản thu có chi tiết).
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('expense_groups', function (Blueprint $t) {
            $t->string('kind', 10)->default('expense')->after('family_id');
        });
    }

    public function down(): void
    {
        Schema::table('expense_groups', fn (Blueprint $t) => $t->dropColumn('kind'));
    }
};
