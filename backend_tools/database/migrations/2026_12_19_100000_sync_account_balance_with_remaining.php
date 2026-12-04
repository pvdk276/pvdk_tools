<?php

use App\Models\Finance\Transaction;
use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

/**
 * Số dư ví phải khớp Còn lại thực tế: mọi khoản chi/thu đã tính vào Còn lại cũng phải đi qua ví.
 * Trước đây có 2 nguồn lệch:
 *  - khoản chi tích "Đã thanh toán" nhưng chọn không trừ tài khoản;
 *  - giao dịch "Chênh lệch Còn lại" (nhập tay Còn lại thực tế) không gắn tài khoản.
 * Ghi bút toán sổ cái còn thiếu cho các giao dịch này (gắn ví hoạt động đầu tiên nếu chưa có ví).
 */
return new class extends Migration
{
    public function up(): void
    {
        $morph = (new Transaction)->getMorphClass();
        $mainAccount = fn (int $familyId) => DB::table('financial_accounts')->where('family_id', $familyId)
            ->where('status', 'active')->whereNull('deleted_at')->orderBy('id')->value('id');

        DB::transaction(function () use ($morph, $mainAccount) {
            $rows = DB::table('transactions')->where('status', 'confirmed')
                ->where(fn ($q) => $q
                    // Chi đã thanh toán, không bằng thẻ, chưa trừ tài khoản.
                    ->where(fn ($q) => $q->where('kind', 'expense')->whereNotNull('paid_at')
                        ->where('paid_deduct_account', false)->where('payment_method', '!=', 'credit_card'))
                    // Thu "Chênh lệch Còn lại" chưa vào tài khoản.
                    ->orWhere(fn ($q) => $q->where('kind', 'income')->whereNull('financial_account_id')))
                ->orderBy('id')->get();

            foreach ($rows as $t) {
                $hasEntry = DB::table('account_entries')->where('source_type', $morph)->where('source_id', $t->id)
                    ->whereNull('voided_at')->exists();
                $accountId = $t->financial_account_id ?: $mainAccount($t->family_id);
                if ($hasEntry || ! $accountId) {
                    continue;
                }
                $expense = $t->kind === 'expense';
                DB::table('account_entries')->insert([
                    'app_id' => $t->app_id,
                    'user_id' => $t->user_id,
                    'family_id' => $t->family_id,
                    'financial_account_id' => $accountId,
                    'entry_date' => substr((string) $t->transaction_date, 0, 10),
                    'amount' => $expense ? -$t->amount : $t->amount,
                    'flow_type' => $expense ? 'expense' : 'income',
                    'source_type' => $morph,
                    'source_id' => $t->id,
                    'description' => $t->description,
                    'created_at' => now(),
                    'updated_at' => now(),
                ]);
                DB::table('transactions')->where('id', $t->id)->update(array_filter([
                    'financial_account_id' => $accountId,
                    // "Khác" không gắn ví → đổi thành chuyển khoản để khớp với ví đã trừ.
                    'payment_method' => $t->payment_method === 'other' ? 'bank' : null,
                    'paid_deduct_account' => $expense ? true : null,
                ], fn ($v) => $v !== null));
            }
        });
    }

    public function down(): void
    {
        // Dữ liệu sổ cái: không tự hoàn tác.
    }
};
