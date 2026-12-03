<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * Tích "Đã thanh toán / Đã nhận" của khoản cố định (mục cha) theo tháng — độc lập với các giao dịch con:
     * tích giao dịch con không làm mục cha tự tích.
     */
    public function up(): void
    {
        Schema::create('recurring_expense_checks', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->foreignId('recurring_expense_id')->constrained();
            $table->date('period');
            $table->json('transaction_ids')->nullable(); // giao dịch được thanh toán/xác nhận bởi lần tích này
            $table->timestamp('checked_at');
            $table->timestamps();
            $table->unique(['recurring_expense_id', 'period']);
        });

        // Dữ liệu cũ: tháng nào mọi giao dịch của khoản cố định đã thanh toán/đã nhận → coi như mục cha đã tích.
        $appId = DB::table('apps')->where('code', 'finance')->value('id');
        $groups = DB::table('transactions as t')->join('recurring_expenses as r', 'r.id', '=', 't.recurring_expense_id')
            ->where('t.status', '!=', 'cancelled')->whereIn('r.kind', ['expense', 'income'])
            ->groupBy('t.recurring_expense_id', 't.recurring_period', 'r.family_id', 'r.user_id')
            ->selectRaw("t.recurring_expense_id, t.recurring_period, r.family_id, r.user_id, count(*) n,
                sum(case when (t.kind = 'expense' and t.paid_at is not null) or (t.kind = 'income' and t.status = 'confirmed') then 1 else 0 end) done,
                group_concat(t.id) ids")
            ->get();
        foreach ($groups as $g) {
            if ($g->recurring_period && (int) $g->done > 0 && (int) $g->done === (int) $g->n) {
                DB::table('recurring_expense_checks')->insert([
                    'app_id' => $appId, 'user_id' => $g->user_id, 'family_id' => $g->family_id,
                    'recurring_expense_id' => $g->recurring_expense_id, 'period' => $g->recurring_period,
                    'transaction_ids' => json_encode(array_map('intval', explode(',', $g->ids))),
                    'checked_at' => now(), 'created_at' => now(), 'updated_at' => now(),
                ]);
            }
        }
    }

    public function down(): void
    {
        Schema::dropIfExists('recurring_expense_checks');
    }
};
