<?php

namespace Tests\Feature\Finance;

use App\Models\User;

/** Mục 18.3: thu/chi gắn thành viên, Dashboard tách theo thành viên và có tổng. */
class MemberTest extends FinanceTestCase
{
    private function expense(array $extra = []): \Illuminate\Testing\TestResponse
    {
        return $this->api('post', 'transactions', $extra + [
            'kind' => 'expense', 'paid' => true, 'deduct_remaining' => false, 'category_id' => $this->categoryId('expense'), 'transaction_date' => '2026-12-05',
            'amount' => 100_000, 'payment_method' => 'bank', 'financial_account_id' => $this->bankId,
        ]);
    }

    public function test_transactions_carry_member_and_dashboard_splits_by_member(): void
    {
        $wife = User::factory()->create(['name' => 'Lan']);
        $this->api('post', 'members', ['email' => $wife->email])->assertOk();

        // Mặc định: người nhập là thành viên thực hiện.
        $this->expense()->assertCreated()->assertJsonPath('data.performer.id', $this->user->id);
        $this->expense(['amount' => 250_000, 'performed_by' => $wife->id])->assertCreated();
        $this->api('post', 'transactions', [
            'kind' => 'income', 'category_id' => $this->categoryId('income'), 'transaction_date' => '2026-12-01',
            'amount' => 5_000_000, 'financial_account_id' => $this->bankId, 'performed_by' => $wife->id,
        ])->assertCreated();

        // Không cho gán người ngoài gia đình.
        $stranger = User::factory()->create();
        $this->expense(['performed_by' => $stranger->id])->assertUnprocessable()->assertJsonValidationErrors('performed_by');

        // Danh sách giao dịch có thông tin thành viên.
        $list = $this->api('get', 'transactions?year=2026&month=12')->assertOk()->json('data');
        $this->assertSame('Lan', collect($list)->firstWhere('amount', '250000.00')['performer']['name']);

        $by = $this->dashboard()['by_member'];
        $me = collect($by['items'])->firstWhere('id', $this->user->id);
        $lan = collect($by['items'])->firstWhere('id', $wife->id);
        $this->assertSame(100_000.0, (float) $me['expense']);
        $this->assertSame(250_000.0, (float) $lan['expense']);
        $this->assertSame(5_000_000.0, (float) $lan['income']);
        $this->assertSame(350_000.0, (float) $by['total']['expense']);
        $this->assertSame(5_000_000.0, (float) $by['total']['income']);
        $this->assertNull(collect($by['items'])->firstWhere('id', null));
        $this->assertSame(1, $lan['count'] - 1); // 1 chi + 1 thu
        $this->assertSame(250_000.0, (float) $lan['top_expense'][0]['amount']);
        $this->assertSame(5_000_000.0, (float) $lan['top_income'][0]['amount']);
        $this->assertEqualsWithDelta(71.4, $lan['expense_share'], 0.1);

        // Giao dịch đã xác nhận vẫn đổi được thành viên.
        $id = collect($list)->firstWhere('amount', '250000.00')['id'];
        $this->api('put', "transactions/{$id}", ['performed_by' => $this->user->id])->assertOk();
        $by = $this->dashboard()['by_member'];
        $this->assertSame(350_000.0, (float) collect($by['items'])->firstWhere('id', $this->user->id)['expense']);
    }
}
