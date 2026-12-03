<?php

use Carbon\CarbonImmutable;
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Thay "số ngày đến hạn sau chốt" bằng "ngày thanh toán sao kê" (ngày trong tháng, 1-31).
 * Hạn thanh toán = ngày đó, đầu tiên sau ngày chốt sao kê.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('credit_cards', function (Blueprint $table) {
            $table->unsignedTinyInteger('payment_due_day')->default(5)->after('statement_day');
        });

        // Quy đổi: ngày chốt (tháng 31 ngày) + số ngày cũ -> ngày trong tháng.
        foreach (DB::table('credit_cards')->get(['id', 'statement_day', 'due_days_after_statement']) as $c) {
            $close = CarbonImmutable::create(2027, 1, min((int) $c->statement_day, 31));
            DB::table('credit_cards')->where('id', $c->id)
                ->update(['payment_due_day' => $close->addDays((int) $c->due_days_after_statement)->day]);
        }

        Schema::table('credit_cards', function (Blueprint $table) {
            $table->dropColumn('due_days_after_statement');
        });
    }

    public function down(): void
    {
        Schema::table('credit_cards', function (Blueprint $table) {
            $table->unsignedSmallInteger('due_days_after_statement')->default(15)->after('statement_day');
        });

        foreach (DB::table('credit_cards')->get(['id', 'statement_day', 'payment_due_day']) as $c) {
            $s = (int) $c->statement_day;
            $d = (int) $c->payment_due_day;
            DB::table('credit_cards')->where('id', $c->id)
                ->update(['due_days_after_statement' => $d > $s ? $d - $s : 31 - $s + $d]);
        }

        Schema::table('credit_cards', function (Blueprint $table) {
            $table->dropColumn('payment_due_day');
        });
    }
};
