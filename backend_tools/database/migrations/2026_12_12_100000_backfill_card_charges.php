<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

/**
 * Chi bằng thẻ tín dụng giờ ghi nợ thẻ ngay khi lưu (không chờ tích "Đã thanh toán").
 * Bù nợ thẻ cho các khoản chi thẻ đã lưu, chưa tích thanh toán và chưa có bút toán thẻ.
 */
return new class extends Migration
{
    public function up(): void
    {
        $txs = DB::table('transactions')
            ->where('kind', 'expense')->where('status', 'confirmed')->where('payment_method', 'credit_card')
            ->whereNotNull('credit_card_id')->whereNull('paid_at')
            ->whereNotExists(fn ($q) => $q->from('credit_card_entries')->whereColumn('credit_card_entries.transaction_id', 'transactions.id')
                ->whereNull('credit_card_entries.voided_at'))
            ->get();
        foreach ($txs as $t) {
            DB::table('credit_card_entries')->insert([
                'app_id' => $t->app_id,
                'user_id' => $t->user_id,
                'family_id' => $t->family_id,
                'credit_card_id' => $t->credit_card_id,
                'transaction_id' => $t->id,
                'entry_date' => $t->transaction_date,
                'entry_type' => $t->expense_nature === 'financial' ? 'fee' : 'purchase',
                'amount' => $t->amount,
                'description' => $t->description,
                'created_at' => now(),
                'updated_at' => now(),
            ]);
        }
    }

    public function down(): void
    {
        // Không đảo: nợ thẻ phản ánh các lần quẹt thẻ thật.
    }
};
