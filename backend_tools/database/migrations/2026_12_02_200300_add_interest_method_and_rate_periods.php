<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('liabilities', function (Blueprint $table) {
            // reducing_balance: lãi tính trên dư nợ giảm dần | flat: lãi tính trên dư nợ ban đầu (lãi phẳng)
            $table->string('interest_method', 20)->default('reducing_balance')->after('day_count');
        });

        // Lãi suất theo từng tháng: áp dụng cho các kỳ có ngày đến hạn từ effective_from trở đi.
        Schema::create('liability_rate_periods', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('liability_id')->constrained();
            $table->date('effective_from');
            $table->decimal('annual_rate', 7, 4);
            $table->string('note')->nullable();
            $table->timestamps();
            $table->unique(['liability_id', 'effective_from']);
        });

        Schema::table('liability_schedules', function (Blueprint $table) {
            $table->decimal('applied_rate', 7, 4)->nullable()->after('interest_days');
        });
    }

    public function down(): void
    {
        Schema::table('liability_schedules', fn (Blueprint $t) => $t->dropColumn('applied_rate'));
        Schema::dropIfExists('liability_rate_periods');
        Schema::table('liabilities', fn (Blueprint $t) => $t->dropColumn('interest_method'));
    }
};
