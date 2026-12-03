<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    // Kế hoạch cố định hàng tháng cho Thẻ (thanh toán thẻ), Vay (trả nợ), Tích lũy (gửi tiền vào tài sản).
    public function up(): void
    {
        Schema::table('recurring_expenses', function (Blueprint $t) {
            $t->foreignId('category_id')->nullable()->change();
            $t->foreignId('liability_id')->nullable()->after('credit_card_id')->constrained();
            $t->foreignId('asset_id')->nullable()->after('liability_id')->constrained();
        });
        Schema::table('recurring_expense_months', function (Blueprint $t) {
            $t->foreignId('category_id')->nullable()->change();
        });

        // Liên kết khoản đã thực hiện với khoản cố định của tháng.
        foreach (['credit_card_payments', 'liability_payments'] as $name) {
            Schema::table($name, function (Blueprint $t) {
                $t->foreignId('recurring_expense_id')->nullable()->constrained();
                $t->date('recurring_period')->nullable();
            });
        }
        if (! Schema::hasColumn('liability_payments', 'cancelled_at')) {
            Schema::table('liability_payments', fn (Blueprint $t) => $t->timestamp('cancelled_at')->nullable());
        }

        // Gửi thêm tiền vào tài sản tích lũy (từ tài khoản).
        Schema::create('asset_contributions', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->foreignId('asset_id')->constrained();
            $table->foreignId('financial_account_id')->nullable()->constrained();
            $table->foreignId('asset_valuation_id')->nullable()->constrained();
            $table->foreignId('recurring_expense_id')->nullable()->constrained();
            $table->date('recurring_period')->nullable();
            $table->date('contribution_date');
            $table->money('amount');
            $table->string('status', 20)->default('confirmed'); // confirmed | cancelled
            $table->timestamp('cancelled_at')->nullable();
            $table->text('note')->nullable();
            $table->timestamps();
            $table->index(['family_id', 'contribution_date']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('asset_contributions');
        foreach (['credit_card_payments', 'liability_payments'] as $name) {
            Schema::table($name, function (Blueprint $t) {
                $t->dropConstrainedForeignId('recurring_expense_id');
                $t->dropColumn('recurring_period');
            });
        }
        Schema::table('recurring_expenses', function (Blueprint $t) {
            $t->dropConstrainedForeignId('liability_id');
            $t->dropConstrainedForeignId('asset_id');
        });
    }
};
