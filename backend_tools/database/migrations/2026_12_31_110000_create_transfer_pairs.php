<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Chuyển tiền = cặp giao dịch liên kết: chi (người chuyển) + thu (người nhận). Sửa/hủy một bên → cả hai.
 * Chuyển sang thẻ tín dụng: bên nhận gắn với lần thanh toán thẻ.
 * Khoản chi cố định có thể là chuyển tiền hàng tháng (tài khoản/thẻ nhận + người nhận).
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('transactions', function (Blueprint $t) {
            $t->foreignId('transfer_pair_id')->nullable()->constrained('transactions')->nullOnDelete();
            $t->foreignId('credit_card_payment_id')->nullable()->constrained('credit_card_payments')->nullOnDelete();
        });
        Schema::table('recurring_expenses', function (Blueprint $t) {
            $t->foreignId('to_account_id')->nullable()->constrained('financial_accounts')->nullOnDelete();
            $t->foreignId('to_credit_card_id')->nullable()->constrained('credit_cards')->nullOnDelete();
            $t->foreignId('receiver_id')->nullable()->constrained('users')->nullOnDelete();
        });
    }

    public function down(): void
    {
        Schema::table('recurring_expenses', function (Blueprint $t) {
            $t->dropConstrainedForeignId('receiver_id');
            $t->dropConstrainedForeignId('to_credit_card_id');
            $t->dropConstrainedForeignId('to_account_id');
        });
        Schema::table('transactions', function (Blueprint $t) {
            $t->dropConstrainedForeignId('credit_card_payment_id');
            $t->dropConstrainedForeignId('transfer_pair_id');
        });
    }
};
