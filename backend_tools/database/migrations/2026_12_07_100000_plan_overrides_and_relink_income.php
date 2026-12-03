<?php

use App\Models\Finance\Family;
use App\Models\Finance\RecurringExpense;
use App\Models\Finance\Transaction;
use Carbon\CarbonImmutable;
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // Kế hoạch Còn lại cuối tháng nhập tay (ghi đè số tự tính); các tháng sau lấy số này làm đầu kỳ.
        Schema::table('finance_periods', function (Blueprint $table) {
            $table->money('remaining_planned')->nullable()->after('status');
        });

        // Sửa dữ liệu: khoản "Đã thu" thu cố định trước đây bị mất liên kết với khoản cố định (lỗi không tự tích).
        // Chỉ gắn lại khi trùng tên và tháng đó chưa có giao dịch nào gắn với khoản cố định.
        $items = RecurringExpense::withTrashed()->where('kind', 'income')->get()->groupBy('family_id');
        foreach ($items as $familyId => $list) {
            $family = Family::find($familyId);
            if (! $family) {
                continue;
            }
            $byName = $list->keyBy('name');
            Transaction::where('family_id', $familyId)->where('kind', 'income')->where('status', '!=', 'cancelled')
                ->whereNull('recurring_expense_id')->whereIn('description', $byName->keys())->orderBy('id')->get()
                ->each(function (Transaction $tx) use ($family, $byName) {
                    $item = $byName[$tx->description];
                    [$y, $m] = $family->periodOf(CarbonImmutable::parse($tx->transaction_date));
                    $key = RecurringExpense::periodKey($y, $m);
                    $taken = Transaction::where('recurring_expense_id', $item->id)->whereDate('recurring_period', $key)
                        ->where('status', '!=', 'cancelled')->exists();
                    if (! $taken) {
                        $tx->update(['recurring_expense_id' => $item->id, 'recurring_period' => $key]);
                    }
                });
        }
    }

    public function down(): void
    {
        Schema::table('finance_periods', fn (Blueprint $t) => $t->dropColumn('remaining_planned'));
    }
};
