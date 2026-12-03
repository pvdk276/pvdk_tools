<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    // Ngày đáo hạn theo hợp đồng: kỳ cuối đến hạn đúng ngày này (có thể khác ngày trả hàng tháng).
    public function up(): void
    {
        Schema::table('liabilities', function (Blueprint $t) {
            $t->date('maturity_date')->nullable()->after('term_periods');
        });
        // Khoản vay đang có: lấy theo ngày đáo hạn dự kiến của lịch đang áp dụng.
        DB::table('liabilities')->orderBy('id')->each(function ($l) {
            $end = DB::table('loan_schedule_versions')->where('liability_id', $l->id)->where('status', 'applied')
                ->value('projected_end_date');
            if ($end) {
                DB::table('liabilities')->where('id', $l->id)->update(['maturity_date' => $end]);
            }
        });
    }

    public function down(): void
    {
        Schema::table('liabilities', fn (Blueprint $t) => $t->dropColumn('maturity_date'));
    }
};
