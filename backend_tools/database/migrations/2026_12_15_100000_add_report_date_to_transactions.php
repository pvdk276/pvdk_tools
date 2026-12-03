<?php

use App\Models\Finance\Family;
use App\Services\Finance\TransactionService;
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * Ngày tính vào báo cáo tháng (report_date):
     *  - Thường = ngày giao dịch.
     *  - Chi bằng thẻ sau ngày chốt sao kê → tính vào tháng sau (ngày đầu tháng tài chính kế tiếp).
     * Khoản chi con bằng thẻ có sao kê tháng sau → chuyển sang khoản cha của tháng sau.
     * Đồng thời: chi bằng thẻ luôn là đã thanh toán (nợ thẻ ghi khi lưu; trừ Còn lại khi thanh toán thẻ).
     */
    public function up(): void
    {
        Schema::table('transactions', function (Blueprint $t) {
            $t->date('report_date')->nullable()->after('transaction_date');
            $t->index(['family_id', 'report_date']);
        });
        DB::table('transactions')->update(['report_date' => DB::raw('transaction_date')]);

        $families = Family::all()->keyBy('id');
        DB::table('transactions')->where('kind', 'expense')->where('payment_method', 'credit_card')
            ->whereNotNull('credit_card_id')->orderBy('id')
            ->each(function ($t) use ($families) {
                $family = $families[$t->family_id] ?? null;
                if (! $family) {
                    return;
                }
                $update = ['report_date' => TransactionService::reportDate($family, (array) $t)];
                // Sao kê tháng sau → thuộc khoản chi cha (cố định) của tháng sau.
                if ($t->recurring_expense_id && $update['report_date'] !== $t->transaction_date) {
                    [$y, $m] = $family->periodOf(\Carbon\CarbonImmutable::parse($update['report_date']));
                    $update['recurring_period'] = \App\Models\Finance\RecurringExpense::periodKey($y, $m);
                }
                if ($t->status === 'confirmed' && $t->paid_at === null) {
                    $update += ['paid_at' => now(), 'paid_deduct_account' => true, 'paid_remaining_item_id' => null];
                }
                DB::table('transactions')->where('id', $t->id)->update($update);
            });
    }

    public function down(): void
    {
        Schema::table('transactions', function (Blueprint $t) {
            $t->dropIndex(['family_id', 'report_date']);
            $t->dropColumn('report_date');
        });
    }
};
