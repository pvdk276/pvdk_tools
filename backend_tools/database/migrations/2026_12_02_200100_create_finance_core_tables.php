<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('families', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->string('name');
            $table->string('base_currency', 3)->default('VND');
            $table->timestamps();
            $table->softDeletes();
        });

        Schema::create('family_members', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->foreignId('member_id')->constrained('users');
            $table->string('role', 20)->default('member'); // owner | admin | member
            $table->timestamps();
            $table->unique(['family_id', 'member_id']);
        });

        Schema::create('finance_periods', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->unsignedSmallInteger('year');
            $table->unsignedTinyInteger('month');
            $table->string('status', 20)->default('open'); // open | closed
            $table->timestamps();
            $table->unique(['family_id', 'year', 'month']);
        });

        // Danh mục thu/chi (type = expense | income)
        Schema::create('categories', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->string('type', 10);
            $table->string('name');
            $table->string('icon', 50)->nullable();
            $table->boolean('is_hidden')->default(false);
            $table->unsignedInteger('sort_order')->default(0);
            $table->timestamps();
            $table->index(['family_id', 'type']);
        });

        // Ngân sách dự kiến theo danh mục/kỳ. Thực tế luôn tổng hợp từ giao dịch đã xác nhận.
        Schema::create('budgets', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->foreignId('finance_period_id')->constrained();
            $table->foreignId('category_id')->constrained();
            $table->money('planned_amount')->default(0);
            $table->text('note')->nullable();
            $table->timestamps();
            $table->unique(['finance_period_id', 'category_id']);
        });

        Schema::create('remaining_items', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->string('name');
            $table->boolean('is_hidden')->default(false);
            $table->unsignedInteger('sort_order')->default(0);
            $table->timestamps();
        });

        // Còn lại: dữ liệu độc lập do người dùng nhập, không tự tính bằng Thu - Chi.
        Schema::create('remaining_records', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->foreignId('finance_period_id')->constrained();
            $table->foreignId('remaining_item_id')->constrained();
            $table->money('planned_amount')->nullable();
            $table->money('actual_amount')->nullable();
            $table->text('note')->nullable();
            $table->timestamps();
            $table->unique(['finance_period_id', 'remaining_item_id']);
        });

        Schema::create('financial_accounts', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->string('name');
            $table->string('type', 20); // cash | bank | ewallet
            $table->string('currency', 3)->default('VND');
            $table->money('opening_balance')->default(0);
            $table->date('opening_date')->nullable();
            $table->string('status', 20)->default('active'); // active | inactive
            $table->text('note')->nullable();
            $table->timestamps();
            $table->softDeletes();
        });

        Schema::create('credit_cards', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->string('card_name');
            $table->string('bank_name');
            $table->string('network', 20)->nullable(); // visa | mastercard | jcb | amex | other
            $table->string('last_four_digits', 4)->nullable();
            $table->money('credit_limit')->default(0);
            $table->unsignedTinyInteger('statement_day'); // ngày chốt sao kê (1-31, tự kẹp theo số ngày trong tháng)
            $table->unsignedSmallInteger('due_days_after_statement')->default(15);
            $table->decimal('interest_rate', 7, 4)->nullable(); // %/năm
            $table->money('opening_debt')->default(0); // dư nợ khi bắt đầu theo dõi
            $table->string('status', 20)->default('active');
            $table->text('note')->nullable();
            $table->timestamps();
            $table->softDeletes();
        });

        // Giao dịch thu/chi/chuyển khoản nội bộ.
        Schema::create('transactions', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->string('kind', 10); // expense | income | transfer
            $table->string('expense_nature', 20)->nullable(); // consumption | financial
            $table->foreignId('category_id')->nullable()->constrained();
            $table->date('transaction_date');
            $table->string('description')->nullable();
            $table->money('amount');
            $table->string('currency', 3)->default('VND');
            $table->string('payment_method', 20)->nullable(); // cash | bank | ewallet | credit_card | other
            $table->foreignId('financial_account_id')->nullable()->constrained();
            $table->foreignId('to_account_id')->nullable()->constrained('financial_accounts');
            $table->foreignId('credit_card_id')->nullable()->constrained();
            $table->foreignId('performed_by')->nullable()->constrained('users');
            $table->string('reference_no')->nullable();
            $table->string('status', 20)->default('confirmed'); // draft | confirmed | cancelled
            $table->timestamp('confirmed_at')->nullable();
            $table->timestamp('cancelled_at')->nullable();
            $table->string('cancel_reason')->nullable();
            $table->text('note')->nullable();
            $table->timestamps();
            $table->index(['family_id', 'kind', 'status', 'transaction_date']);
        });

        // Sổ cái tài khoản tiền: nguồn duy nhất để tính số dư. Số dư = opening_balance + SUM(amount chưa void).
        Schema::create('account_entries', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->foreignId('financial_account_id')->constrained();
            $table->date('entry_date');
            $table->money('amount'); // + vào, - ra
            $table->string('flow_type', 30); // income | expense | transfer_in | transfer_out | card_payment | loan_payment | loan_disbursement | adjustment
            $table->morphs('source');
            $table->string('description')->nullable();
            $table->timestamp('voided_at')->nullable();
            $table->timestamps();
            $table->index(['financial_account_id', 'entry_date']);
        });

        Schema::create('credit_card_statements', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->foreignId('credit_card_id')->constrained();
            $table->date('period_start');
            $table->date('period_end');
            $table->date('statement_date');
            $table->date('due_date');
            $table->money('statement_amount');
            $table->money('minimum_due')->nullable();
            $table->money('paid_amount')->default(0);
            $table->string('source', 20)->default('generated'); // generated | manual
            $table->timestamps();
            $table->unique(['credit_card_id', 'statement_date']);
        });

        Schema::create('credit_card_payments', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->foreignId('credit_card_id')->constrained();
            $table->foreignId('financial_account_id')->constrained();
            $table->date('payment_date');
            $table->money('amount');
            $table->string('status', 20)->default('confirmed');
            $table->timestamp('cancelled_at')->nullable();
            $table->text('note')->nullable();
            $table->timestamps();
        });

        Schema::create('credit_card_payment_allocations', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('credit_card_payment_id')->constrained();
            $table->foreignId('credit_card_statement_id')->constrained();
            $table->money('amount');
            $table->timestamps();
        });

        // Biến động dư nợ thẻ: + tăng nợ (purchase, fee, interest), - giảm nợ (payment, refund, adjustment âm).
        Schema::create('credit_card_entries', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->foreignId('credit_card_id')->constrained();
            $table->foreignId('transaction_id')->nullable()->constrained();
            $table->foreignId('credit_card_payment_id')->nullable()->constrained();
            $table->foreignId('credit_card_statement_id')->nullable()->constrained();
            $table->date('entry_date');
            $table->string('entry_type', 20); // purchase | fee | interest | refund | adjustment | payment
            $table->money('amount');
            $table->string('description')->nullable();
            $table->timestamp('voided_at')->nullable();
            $table->timestamps();
            $table->index(['credit_card_id', 'entry_date']);
        });

        Schema::create('assets', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->string('name');
            $table->string('asset_type', 20); // term_deposit | gold | foreign_currency | stock | real_estate | other
            $table->string('unit', 30)->nullable();
            $table->decimal('quantity', 20, 6)->default(1);
            $table->money('original_unit_price');
            $table->money('current_unit_price');
            $table->string('currency', 3)->default('VND');
            $table->date('acquired_at')->nullable();
            $table->boolean('include_in_net_worth')->default(true);
            $table->string('status', 20)->default('holding'); // holding | sold
            $table->text('note')->nullable();
            $table->timestamps();
            $table->softDeletes();
        });

        Schema::create('asset_valuations', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('asset_id')->constrained();
            $table->date('valuation_date');
            $table->decimal('quantity', 20, 6);
            $table->money('unit_price');
            $table->money('total_value');
            $table->text('note')->nullable();
            $table->timestamps();
        });
    }

    public function down(): void
    {
        foreach ([
            'asset_valuations', 'assets', 'credit_card_entries', 'credit_card_payment_allocations',
            'credit_card_payments', 'credit_card_statements', 'account_entries', 'transactions',
            'credit_cards', 'financial_accounts', 'remaining_records', 'remaining_items', 'budgets',
            'categories', 'finance_periods', 'family_members', 'families',
        ] as $table) {
            Schema::dropIfExists($table);
        }
    }
};
