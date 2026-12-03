<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    // Khoản cố định hàng tháng gồm cả thu cố định (vd Lương) và chi cố định.
    public function up(): void
    {
        Schema::table('recurring_expenses', function (Blueprint $t) {
            $t->string('kind', 20)->default('expense')->after('family_id'); // expense | income
            $t->index(['family_id', 'kind']);
        });
    }

    public function down(): void
    {
        Schema::table('recurring_expenses', function (Blueprint $t) {
            $t->dropIndex(['family_id', 'kind']);
            $t->dropColumn('kind');
        });
    }
};
