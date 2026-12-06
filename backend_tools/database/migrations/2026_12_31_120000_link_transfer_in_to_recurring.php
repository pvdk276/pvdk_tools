<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

/**
 * Chuyển tiền cố định: bên nhận (khoản thu) cũng gắn khoản cố định như bên chuyển,
 * để hiện là thu kế hoạch đã nhận của người nhận. Bổ sung cho các lần chuyển đã tạo trước đó.
 */
return new class extends Migration
{
    public function up(): void
    {
        DB::table('transactions as o')
            ->where('o.kind', 'expense')->whereNotNull('o.recurring_expense_id')->whereNotNull('o.transfer_pair_id')
            ->orderBy('o.id')
            ->select(['o.transfer_pair_id', 'o.recurring_expense_id', 'o.recurring_period'])
            ->each(fn ($o) => DB::table('transactions')->where('id', $o->transfer_pair_id)->where('kind', 'income')
                ->whereNull('recurring_expense_id')
                ->update(['recurring_expense_id' => $o->recurring_expense_id, 'recurring_period' => $o->recurring_period]));
    }

    public function down(): void
    {
        // Không hoàn tác: bên nhận gắn khoản cố định là dữ liệu hợp lệ.
    }
};
