<?php

use App\Models\Finance\Family;
use App\Models\Finance\RecurringExpense;
use App\Services\Finance\TransactionService;
use Carbon\CarbonImmutable;
use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

/**
 * Tính lại tháng ghi nhận (report_date) của khoản chi bằng thẻ theo tháng tài chính
 * (ngày bắt đầu tháng của gia đình), kèm tháng của khoản chi cha (recurring_period).
 */
return new class extends Migration
{
    public function up(): void
    {
        $families = Family::all()->keyBy('id');
        DB::table('transactions')->where('kind', 'expense')->where('payment_method', 'credit_card')
            ->whereNotNull('credit_card_id')->orderBy('id')
            ->each(function ($t) use ($families) {
                $family = $families[$t->family_id] ?? null;
                if (! $family) {
                    return;
                }
                $txDate = CarbonImmutable::parse($t->transaction_date)->toDateString();
                $report = TransactionService::reportDate($family, (array) $t);
                $update = ['report_date' => $report];
                if ($t->recurring_expense_id) {
                    [$y, $m] = $family->periodOf(CarbonImmutable::parse($txDate));
                    $next = CarbonImmutable::create($y, $m, 1)->addMonth();
                    $wasShifted = $t->recurring_period
                        && CarbonImmutable::parse($t->recurring_period)->toDateString() === RecurringExpense::periodKey($next->year, $next->month);
                    if ($report !== $txDate) {
                        [$ry, $rm] = $family->periodOf(CarbonImmutable::parse($report));
                        $update['recurring_period'] = RecurringExpense::periodKey($ry, $rm);
                    } elseif ($wasShifted) {
                        $update['recurring_period'] = RecurringExpense::periodKey($y, $m); // về tháng của ngày chi
                    }
                }
                DB::table('transactions')->where('id', $t->id)->update($update);
            });
    }

    public function down(): void
    {
        // Không hoàn tác: dữ liệu tính lại được từ ngày giao dịch.
    }
};
