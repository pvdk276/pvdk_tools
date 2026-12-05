<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Màu + hoa văn để phân biệt ví (tài khoản tiền) và thẻ tín dụng.
 * color: mã hex #RRGGBB; pattern: none | stripes | dots | grid | waves | rings | zigzag.
 */
return new class extends Migration
{
    public function up(): void
    {
        foreach (['financial_accounts', 'credit_cards'] as $table) {
            Schema::table($table, function (Blueprint $t) {
                $t->string('color', 7)->nullable();
                $t->string('pattern', 20)->nullable();
            });
        }
    }

    public function down(): void
    {
        foreach (['financial_accounts', 'credit_cards'] as $table) {
            Schema::table($table, fn (Blueprint $t) => $t->dropColumn(['color', 'pattern']));
        }
    }
};
