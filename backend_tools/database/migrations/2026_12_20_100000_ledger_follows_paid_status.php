<?php

use App\Models\Finance\Transaction;
use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

/**
 * Sổ cái ví theo trạng thái thanh toán (không gồm chi bằng thẻ — thẻ trừ ví khi thanh toán sao kê):
 *  - Khoản chi đã tích "Đã thanh toán" / khoản thu đã nhận, có ví → phải có bút toán trừ/cộng ví.
 *  - Khoản chi chưa tích, khoản thu chưa nhận, giao dịch đã hủy → không được có bút toán (hoàn tác nếu có).
 * Chạy lại nhiều lần không thay đổi gì thêm.
 */
return new class extends Migration
{
    public function up(): void
    {
        $morph = (new Transaction)->getMorphClass();

        DB::transaction(function () use ($morph) {
            $rows = DB::table('transactions')->whereIn('kind', ['expense', 'income'])
                ->where('payment_method', '!=', 'credit_card')->orderBy('id')->get();

            foreach ($rows as $t) {
                $entries = DB::table('account_entries')->where('source_type', $morph)->where('source_id', $t->id)
                    ->whereNull('voided_at');
                $expense = $t->kind === 'expense';
                $done = $t->status === 'confirmed' && ($expense ? $t->paid_at !== null : true);

                if (! $done) {
                    // Chưa thanh toán / chưa nhận / đã hủy → hoàn tác trừ ví.
                    if ($entries->exists()) {
                        $entries->update(['voided_at' => now()]);
                    }
                    if ($expense && $t->paid_deduct_account) {
                        DB::table('transactions')->where('id', $t->id)->update(['paid_deduct_account' => false]);
                    }

                    continue;
                }
                if (! $t->financial_account_id) {
                    continue;
                }
                if (! $entries->exists()) {
                    DB::table('account_entries')->insert([
                        'app_id' => $t->app_id,
                        'user_id' => $t->user_id,
                        'family_id' => $t->family_id,
                        'financial_account_id' => $t->financial_account_id,
                        'entry_date' => substr((string) $t->transaction_date, 0, 10),
                        'amount' => $expense ? -$t->amount : $t->amount,
                        'flow_type' => $t->kind,
                        'source_type' => $morph,
                        'source_id' => $t->id,
                        'description' => $t->description,
                        'created_at' => now(),
                        'updated_at' => now(),
                    ]);
                }
                if ($expense && ! $t->paid_deduct_account) {
                    DB::table('transactions')->where('id', $t->id)->update(['paid_deduct_account' => true]);
                }
            }
        });
    }

    public function down(): void
    {
        // Dữ liệu sổ cái: không tự hoàn tác.
    }
};
