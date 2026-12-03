<?php

namespace Tests\Feature\Finance;

use App\Models\User;
use Laravel\Sanctum\Sanctum;

class AccountingRulesTest extends FinanceTestCase
{
    public function test_every_record_carries_app_id_and_user_id(): void
    {
        $this->assertDatabaseHas('families', ['id' => $this->familyId, 'user_id' => $this->user->id, 'app_id' => 1]);
        $this->assertDatabaseHas('financial_accounts', ['id' => $this->bankId, 'user_id' => $this->user->id, 'app_id' => 1]);
    }

    public function test_cash_and_bank_expense_reduce_account_balance(): void
    {
        $this->api('post', 'transactions', [
            'kind' => 'expense', 'paid' => true, 'deduct_remaining' => false, 'category_id' => $this->categoryId('expense', 'Ăn uống'),
            'transaction_date' => '2026-12-02', 'amount' => 300_000,
            'payment_method' => 'bank', 'financial_account_id' => $this->bankId,
        ])->assertCreated();

        $this->assertSame(9_700_000.0, $this->balance($this->bankId));
        $this->assertSame(300_000.0, (float) $this->dashboard()['expense']['actual']);
    }

    /** Tiêu chí 1: mua bằng thẻ tăng chi tiêu và dư nợ thẻ, không giảm số dư ngân hàng. */
    public function test_credit_card_purchase_increases_expense_and_debt_but_not_cash(): void
    {
        $card = $this->createCard();
        $this->api('post', 'transactions', [
            'kind' => 'expense', 'paid' => true, 'deduct_remaining' => false, 'category_id' => $this->categoryId('expense', 'Mua sắm'),
            'transaction_date' => '2026-12-02', 'amount' => 2_000_000,
            'payment_method' => 'credit_card', 'credit_card_id' => $card,
        ])->assertCreated();

        $this->assertSame(10_000_000.0, $this->balance($this->bankId));
        $this->assertSame(2_000_000.0, (float) $this->api('get', "credit-cards/{$card}")->json('current_debt'));
        $dash = $this->dashboard();
        $this->assertSame(2_000_000.0, (float) $dash['expense']['actual']);
        $this->assertSame(0.0, (float) $dash['cash_flow']['outflow']);
    }

    /** Tiêu chí 2 & 3: thanh toán thẻ giảm tiền và dư nợ, không tăng chi tiêu; thanh toán một phần sao kê. */
    public function test_card_payment_reduces_cash_and_debt_without_new_expense(): void
    {
        $card = $this->createCard();
        $this->api('post', 'transactions', [
            'kind' => 'expense', 'paid' => true, 'deduct_remaining' => false, 'category_id' => $this->categoryId('expense'),
            'transaction_date' => '2026-12-02', 'amount' => 2_000_000,
            'payment_method' => 'credit_card', 'credit_card_id' => $card,
        ]);
        $statement = $this->api('post', "credit-cards/{$card}/statements/generate", ['statement_date' => '2026-12-20'])
            ->assertCreated()->json();
        $this->assertSame(2_000_000.0, (float) $statement['statement_amount']);
        $this->assertSame('2027-01-04', $statement['due_date']);

        $this->api('post', "credit-cards/{$card}/payments", [
            'financial_account_id' => $this->bankId, 'payment_date' => '2026-12-28', 'amount' => 500_000,
            'credit_card_statement_id' => $statement['id'],
        ])->assertCreated();

        $this->assertSame(9_500_000.0, $this->balance($this->bankId));
        $detail = $this->api('get', "credit-cards/{$card}")->json();
        $this->assertSame(1_500_000.0, (float) $detail['current_debt']);
        $this->assertSame('1500000.00', $detail['statements'][0]['remaining_amount']);
        $this->assertSame('partial', $detail['statements'][0]['status']);

        $dash = $this->dashboard();
        $this->assertSame(2_000_000.0, (float) $dash['expense']['actual']); // không bị cộng lần 2
        $this->assertSame(500_000.0, (float) $dash['cash_flow']['outflow']);
    }

    /** Tiêu chí 4: giao dịch sau ngày chốt thuộc kỳ sao kê tiếp theo. */
    public function test_transaction_after_statement_day_goes_to_next_statement(): void
    {
        $card = $this->createCard(['statement_day' => 20]);
        $cat = $this->categoryId('expense');
        foreach (['2026-12-19' => 100_000, '2026-12-21' => 700_000] as $date => $amount) {
            $this->api('post', 'transactions', [
                'kind' => 'expense', 'paid' => true, 'deduct_remaining' => false, 'category_id' => $cat, 'transaction_date' => $date, 'amount' => $amount,
                'payment_method' => 'credit_card', 'credit_card_id' => $card,
            ]);
        }

        $dec = $this->api('post', "credit-cards/{$card}/statements/generate", ['statement_date' => '2026-12-20'])->json();
        $this->assertSame(100_000.0, (float) $dec['statement_amount']);

        $jan = $this->api('post', "credit-cards/{$card}/statements/generate", ['statement_date' => '2027-01-20'])->json();
        $this->assertSame(700_000.0, (float) $jan['statement_amount']);
        $this->assertSame('2026-12-21', $jan['period_start']);
    }

    /** Hủy giao dịch: đảo bút toán, không xóa cứng. */
    public function test_cancel_transaction_reverses_effects(): void
    {
        $tx = $this->api('post', 'transactions', [
            'kind' => 'expense', 'paid' => true, 'deduct_remaining' => false, 'category_id' => $this->categoryId('expense'),
            'transaction_date' => '2026-12-02', 'amount' => 1_000_000,
            'payment_method' => 'bank', 'financial_account_id' => $this->bankId,
        ])->json('data.id');

        $this->api('post', "transactions/{$tx}/cancel", ['reason' => 'Nhập nhầm'])->assertOk();
        $this->assertSame(10_000_000.0, $this->balance($this->bankId));
        $this->assertDatabaseHas('transactions', ['id' => $tx, 'status' => 'cancelled']);
        $this->assertSame(0.0, (float) $this->dashboard()['expense']['actual']);
    }

    public function test_draft_does_not_post_until_confirmed(): void
    {
        $tx = $this->api('post', 'transactions', [
            'kind' => 'income', 'category_id' => $this->categoryId('income'),
            'transaction_date' => '2026-12-05', 'amount' => 20_000_000,
            'financial_account_id' => $this->bankId, 'status' => 'draft',
        ])->json('data.id');
        $this->assertSame(10_000_000.0, $this->balance($this->bankId));

        $this->api('post', "transactions/{$tx}/confirm")->assertOk();
        $this->assertSame(30_000_000.0, $this->balance($this->bankId));
        $this->assertSame(20_000_000.0, (float) $this->dashboard()['income']['actual']);
    }

    /** Chuyển khoản nội bộ không phải thu/chi và không tính vào dòng tiền vào/ra. */
    public function test_internal_transfer_is_not_income_or_expense(): void
    {
        $cash = collect($this->api('get', 'accounts')->json())->firstWhere('type', 'cash')['id'];
        $this->api('post', 'transactions', [
            'kind' => 'transfer', 'transaction_date' => '2026-12-03', 'amount' => 2_000_000,
            'financial_account_id' => $this->bankId, 'to_account_id' => $cash,
        ])->assertCreated();

        $this->assertSame(8_000_000.0, $this->balance($this->bankId));
        $this->assertSame(2_000_000.0, $this->balance($cash));
        $dash = $this->dashboard();
        $this->assertSame(0.0, (float) $dash['income']['actual']);
        $this->assertSame(0.0, (float) $dash['expense']['actual']);
        $this->assertSame(0.0, (float) $dash['cash_flow']['inflow']);
    }

    /** Tiêu chí 7 & 8: còn lại nhập độc lập; thực tế chi tổng hợp từ giao dịch. */
    public function test_remaining_is_independent_and_budget_actual_comes_from_transactions(): void
    {
        $cat = $this->categoryId('expense', 'Ăn uống');
        $this->api('put', 'budgets', ['year' => 2026, 'month' => 12, 'items' => [
            ['category_id' => $cat, 'planned_amount' => 5_000_000],
        ]])->assertOk();
        $this->api('post', 'transactions', [
            'kind' => 'expense', 'paid' => true, 'deduct_remaining' => false, 'category_id' => $cat, 'transaction_date' => '2026-12-10', 'amount' => 6_000_000,
            'payment_method' => 'bank', 'financial_account_id' => $this->bankId,
        ]);

        $line = collect($this->api('get', 'budgets?type=expense&year=2026&month=12')->json())->firstWhere('category_id', $cat);
        $this->assertSame(5_000_000, (int) $line['planned_amount']);
        $this->assertSame(6_000_000, (int) $line['actual_amount']);
        $this->assertSame(1_000_000, (int) $line['difference']);

        $item = $this->api('get', 'remaining?year=2026&month=12')->json('0.remaining_item_id');
        $this->api('put', 'remaining', ['year' => 2026, 'month' => 12, 'items' => [
            ['remaining_item_id' => $item, 'planned_amount' => 3_000_000, 'actual_amount' => 1_234_000],
        ]])->assertOk();

        $dash = $this->dashboard();
        $this->assertSame(1_234_000.0, (float) $dash['remaining']['actual']);
        $this->assertSame(-6_000_000.0, (float) $dash['remaining']['reference_income_minus_expense']);
        $this->assertCount(1, $dash['over_budget']);
    }

    /** Tiêu chí 10: dấu hiệu trùng được cảnh báo, không tự chặn. */
    public function test_duplicate_transaction_is_warned(): void
    {
        $payload = [
            'kind' => 'expense', 'paid' => true, 'deduct_remaining' => false, 'category_id' => $this->categoryId('expense'), 'transaction_date' => '2026-12-02',
            'amount' => 150_000, 'payment_method' => 'cash',
            'financial_account_id' => collect($this->api('get', 'accounts')->json())->firstWhere('type', 'cash')['id'],
        ];
        $this->assertSame([], $this->api('post', 'transactions', $payload)->json('warnings'));
        $this->assertNotEmpty($this->api('post', 'transactions', $payload)->assertCreated()->json('warnings'));
    }

    /** Tiêu chí 11: người dùng gia đình A không truy cập được dữ liệu gia đình B. */
    public function test_other_family_cannot_access_data(): void
    {
        $tx = $this->api('post', 'transactions', [
            'kind' => 'income', 'category_id' => $this->categoryId('income'), 'transaction_date' => '2026-12-01',
            'amount' => 1_000, 'financial_account_id' => $this->bankId,
        ])->json('data.id');

        $other = User::factory()->create();
        Sanctum::actingAs($other);
        $otherFamily = $this->postJson('/api/finance/families', ['name' => 'Nhà B'])->json('id');

        $this->getJson("/api/finance/families/{$this->familyId}/transactions")->assertForbidden();
        $this->getJson("/api/finance/families/{$otherFamily}/transactions/{$tx}")->assertNotFound();
        $this->getJson("/api/finance/families/{$otherFamily}/accounts/{$this->bankId}")->assertNotFound();
        // Không thể dùng tài khoản của gia đình khác trong giao dịch
        $this->postJson("/api/finance/families/{$otherFamily}/transactions", [
            'kind' => 'income', 'category_id' => 999, 'transaction_date' => '2026-12-01',
            'amount' => 1_000, 'financial_account_id' => $this->bankId,
        ])->assertUnprocessable();
    }

    public function test_card_fee_is_financial_expense_and_increases_debt(): void
    {
        $card = $this->createCard();
        $this->api('post', 'transactions', [
            'kind' => 'expense', 'paid' => true, 'deduct_remaining' => false, 'expense_nature' => 'financial',
            'category_id' => $this->categoryId('expense', 'Phí & lãi tài chính'),
            'transaction_date' => '2026-12-02', 'amount' => 500_000,
            'payment_method' => 'credit_card', 'credit_card_id' => $card,
        ])->assertCreated();

        $dash = $this->dashboard();
        $this->assertSame(500_000.0, (float) $dash['expense']['financial']);
        $this->assertSame(0.0, (float) $dash['expense']['consumption']);
        $this->assertSame(500_000.0, (float) $this->api('get', "credit-cards/{$card}")->json('current_debt'));
    }

    public function test_asset_valuation_history_and_net_worth(): void
    {
        $asset = $this->api('post', 'assets', [
            'name' => 'Vàng SJC', 'asset_type' => 'gold', 'unit' => 'chỉ', 'quantity' => 5,
            'original_unit_price' => 8_000_000, 'acquired_at' => '2026-01-10',
        ])->assertCreated()->json('id');
        $res = $this->api('post', "assets/{$asset}/valuations", ['valuation_date' => '2026-12-01', 'unit_price' => 9_000_000])->json();

        $this->assertSame(45_000_000.0, (float) $res['current_value']);
        $this->assertSame(5_000_000.0, (float) $res['profit']);
        $this->assertSame(12.5, (float) $res['profit_rate']);
        $this->assertCount(2, $res['valuations']);

        $card = $this->createCard();
        $this->api('post', 'transactions', [
            'kind' => 'expense', 'paid' => true, 'deduct_remaining' => false, 'category_id' => $this->categoryId('expense'), 'transaction_date' => '2026-12-02',
            'amount' => 3_000_000, 'payment_method' => 'credit_card', 'credit_card_id' => $card,
        ]);
        $nw = $this->api('get', 'reports/net-worth')->json();
        $this->assertSame(55_000_000.0, (float) $nw['total_assets']); // 10tr bank + 45tr vàng, không cộng hạn mức thẻ
        $this->assertSame(3_000_000.0, (float) $nw['total_debt']);
        $this->assertSame(52_000_000.0, (float) $nw['net_worth']);
    }
}
