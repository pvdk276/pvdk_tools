<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('liabilities', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->string('name');
            $table->string('lender');
            $table->string('contract_no')->nullable();
            $table->date('disbursed_at');
            $table->money('original_principal');
            // Dư nợ gốc tại thời điểm bắt đầu theo dõi trên app (khoản vay cũ có thể đã trả một phần).
            $table->money('tracking_principal');
            $table->date('tracking_start_date');
            $table->decimal('annual_interest_rate', 7, 4);
            $table->string('interest_type', 20)->default('fixed'); // fixed | floating
            $table->string('day_count', 20)->default('actual_365'); // actual_365 | actual_360 | 30_360
            $table->string('repayment_method', 20); // equal_principal | annuity | custom
            $table->unsignedTinyInteger('payment_day');
            $table->date('first_payment_date');
            $table->unsignedSmallInteger('term_periods'); // số kỳ còn lại tính từ first_payment_date
            $table->decimal('prepayment_fee_rate', 7, 4)->nullable(); // % trên số gốc trả trước
            $table->string('status', 20)->default('active'); // active | settled | paused | closed
            $table->text('note')->nullable();
            $table->timestamps();
            $table->softDeletes();
        });

        Schema::create('loan_schedule_versions', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('liability_id')->constrained();
            $table->unsignedInteger('version_number');
            $table->date('effective_date');
            $table->string('calculation_method', 20);
            $table->string('reason')->nullable();
            $table->json('input_snapshot');
            $table->money('total_remaining_interest')->default(0);
            $table->date('projected_end_date')->nullable();
            $table->boolean('is_bank_official')->default(false);
            $table->string('status', 20); // preview | applied | superseded | cancelled
            $table->timestamp('applied_at')->nullable();
            $table->timestamps();
            $table->unique(['liability_id', 'version_number']);
        });

        Schema::create('liability_schedules', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('liability_id')->constrained();
            $table->foreignId('schedule_version_id')->constrained('loan_schedule_versions');
            $table->unsignedSmallInteger('period_no');
            $table->date('due_date');
            $table->unsignedSmallInteger('interest_days')->nullable();
            $table->money('opening_principal');
            $table->money('planned_principal');
            $table->money('planned_interest');
            $table->money('planned_fee')->default(0);
            $table->money('planned_total');
            $table->money('actual_principal')->default(0);
            $table->money('actual_interest')->default(0);
            $table->money('actual_fee')->default(0);
            $table->date('paid_date')->nullable();
            $table->money('closing_principal');
            $table->string('status', 20)->default('unpaid'); // unpaid | partial | paid | locked
            $table->boolean('is_manual')->default(false);
            $table->text('note')->nullable();
            $table->timestamps();
            $table->index(['schedule_version_id', 'period_no']);
        });

        Schema::create('liability_payments', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->foreignId('liability_id')->constrained();
            $table->foreignId('liability_schedule_id')->nullable()->constrained();
            $table->foreignId('financial_account_id')->nullable()->constrained();
            $table->foreignId('schedule_version_id')->nullable()->constrained('loan_schedule_versions');
            $table->string('payment_type', 20); // regular | prepayment | settlement
            $table->string('recalculation_method', 20)->nullable(); // reduce_payment | reduce_term | custom
            $table->date('payment_date');
            $table->money('principal_paid')->default(0);
            $table->money('interest_paid')->default(0);
            $table->money('fee_paid')->default(0);
            $table->money('total_paid');
            $table->string('status', 20)->default('confirmed'); // draft | confirmed | cancelled
            $table->timestamp('confirmed_at')->nullable();
            $table->text('note')->nullable();
            $table->timestamps();
        });

        // Nhật ký chỉnh sửa thủ công từng kỳ trả nợ.
        Schema::create('liability_schedule_edits', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('liability_schedule_id')->constrained();
            $table->json('before');
            $table->json('after');
            $table->string('reason')->nullable();
            $table->timestamps();
        });
    }

    public function down(): void
    {
        foreach (['liability_schedule_edits', 'liability_payments', 'liability_schedules', 'loan_schedule_versions', 'liabilities'] as $t) {
            Schema::dropIfExists($t);
        }
    }
};
