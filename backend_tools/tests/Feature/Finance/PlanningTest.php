<?php

namespace Tests\Feature\Finance;

class PlanningTest extends FinanceTestCase
{
    private function budgetLine(string $name, int $year = 2026, int $month = 12): array
    {
        $cat = $this->categoryId('expense', $name);

        return collect($this->api('get', "budgets?type=expense&year={$year}&month={$month}")->json())->firstWhere('category_id', $cat);
    }

    /**
     * Ô "Chi cố định hàng tháng" trên form: tạo khoản cố định + lưu khoản chi tháng này (chưa thanh toán).
     * Tích "Đã thanh toán" trên checklist mới tính thực tế đã chi (mục 18.1).
     */
    public function test_expense_marked_recurring_becomes_monthly_plan_and_checklist(): void
    {
        $internet = $this->categoryId('expense', 'Internet');
        $this->api('post', 'transactions', [
            'kind' => 'expense', 'category_id' => $internet, 'transaction_date' => '2026-12-05', 'amount' => 300_000,
            'description' => 'Cáp quang FPT', 'payment_method' => 'bank', 'financial_account_id' => $this->bankId,
            'make_recurring' => true,
        ])->assertCreated();

        // Tháng 12: dự kiến 300k; đã nhập nhưng chưa thanh toán → thực tế 0, tài khoản chưa trừ.
        $line = $this->budgetLine('Internet');
        $this->assertSame(300_000.0, (float) $line['recurring_amount']);
        $this->assertSame(300_000.0, (float) $line['planned_amount']);
        $this->assertSame(0.0, (float) $line['actual_amount']);
        $this->assertSame(300_000.0, (float) $line['pending_amount']);
        $dec = $this->api('get', 'recurring-expenses?year=2026&month=12')->json();
        $this->assertFalse($dec['items'][0]['paid']);
        $this->assertTrue($dec['items'][0]['entered']);
        $this->assertSame('Cáp quang FPT', $dec['items'][0]['name']);
        $this->assertSame(10_000_000.0, $this->balance($this->bankId));

        // Tích đã thanh toán tháng 12 (có trừ tài khoản) → thanh toán đúng khoản đã nhập, không tạo thêm.
        $decId = $dec['items'][0]['id'];
        $this->api('post', "recurring-expenses/{$decId}/pay", ['year' => 2026, 'month' => 12])->assertCreated();
        $this->assertSame(300_000.0, (float) $this->budgetLine('Internet')['actual_amount']);
        $this->assertSame(0.0, (float) $this->budgetLine('Internet')['pending_amount']);
        $this->assertSame(10_000_000.0 - 300_000, $this->balance($this->bankId));
        $this->assertCount(1, $this->api('get', 'transactions?year=2026&month=12')->json('data'));

        // Tháng 1: tự có trong dự kiến, chưa chi.
        $jan = $this->api('get', 'recurring-expenses?year=2027&month=1')->json();
        $this->assertFalse($jan['items'][0]['paid']);
        $this->assertFalse($jan['items'][0]['entered']);
        $this->assertSame('2027-01-05', $jan['items'][0]['due_date']);
        $this->assertSame(300_000.0, (float) $this->dashboard(2027, 1)['expense']['planned']);
        $this->assertSame(0.0, (float) $this->budgetLine('Internet', 2027, 1)['actual_amount']);

        // Tích tháng 1 với số tiền khác, KHÔNG trừ tài khoản → thực tế tính, số dư giữ nguyên.
        $id = $jan['items'][0]['id'];
        $this->api('post', "recurring-expenses/{$id}/pay", ['year' => 2027, 'month' => 1, 'amount' => 320_000, 'deduct_account' => false])->assertCreated();
        $this->api('post', "recurring-expenses/{$id}/pay", ['year' => 2027, 'month' => 1])->assertUnprocessable();
        $this->assertSame(320_000.0, (float) $this->budgetLine('Internet', 2027, 1)['actual_amount']);
        $this->assertSame(10_000_000.0 - 300_000, $this->balance($this->bankId));

        // Bỏ tích tháng 12 → hoàn số dư, khoản chi vẫn được lưu (chưa thanh toán).
        $this->api('post', "recurring-expenses/{$decId}/unpay", ['year' => 2026, 'month' => 12])->assertNoContent();
        $dec = $this->api('get', 'recurring-expenses?year=2026&month=12')->json('items.0');
        $this->assertFalse($dec['paid']);
        $this->assertTrue($dec['entered']);
        $this->assertSame(10_000_000.0, $this->balance($this->bankId));

        // Ngừng từ tháng 2: tháng 2 không còn, tháng 1 vẫn còn.
        $this->api('post', "recurring-expenses/{$id}/stop", ['year' => 2027, 'month' => 2])->assertOk();
        $this->assertCount(0, $this->api('get', 'recurring-expenses?year=2027&month=2')->json('items'));
        $this->assertCount(1, $this->api('get', 'recurring-expenses?year=2027&month=1')->json('items'));
    }

    /** Dự kiến = chi cố định + dự kiến nhập thêm; không ghi đè nhau. */
    public function test_planned_combines_recurring_and_extra(): void
    {
        $food = $this->categoryId('expense', 'Ăn uống');
        $this->api('post', 'recurring-expenses', [
            'name' => 'Gạo hàng tháng', 'category_id' => $food, 'amount' => 500_000,
            'payment_method' => 'cash', 'financial_account_id' => collect($this->api('get', 'accounts')->json())->firstWhere('type', 'cash')['id'],
            'day_of_month' => 1, 'start_year' => 2026, 'start_month' => 12,
        ])->assertCreated();
        $this->api('put', 'budgets', ['year' => 2026, 'month' => 12, 'items' => [
            ['category_id' => $food, 'planned_amount' => 4_000_000],
        ]])->assertOk();

        $line = $this->budgetLine('Ăn uống');
        $this->assertSame(500_000.0, (float) $line['recurring_amount']);
        $this->assertSame(4_000_000.0, (float) $line['extra_planned']);
        $this->assertSame(4_500_000.0, (float) $line['planned_amount']);
        $this->assertSame(4_500_000.0, (float) $this->dashboard()['expense']['planned']);
    }

    /** Khoản chi có chi tiết: tổng = các chi tiết, không bị cộng trùng. */
    public function test_expense_group_with_sub_items(): void
    {
        $group = $this->api('post', 'expense-groups', ['name' => 'Đi về Tết', 'planned_amount' => 15_000_000])
            ->assertCreated()->json('id');

        foreach ([['Xăng xe', 2_000_000, 'Vé xe khách'], ['Mua sắm', 5_000_000, 'Quà biếu'], ['Ăn uống', 1_500_000, 'Ăn dọc đường']] as [$cat, $amount, $desc]) {
            $this->api('post', 'transactions', [
                'kind' => 'expense', 'paid' => true, 'deduct_remaining' => false, 'category_id' => $this->categoryId('expense', $cat), 'transaction_date' => '2026-12-20',
                'amount' => $amount, 'description' => $desc, 'payment_method' => 'bank',
                'financial_account_id' => $this->bankId, 'expense_group_id' => $group,
            ])->assertCreated();
        }

        $g = $this->api('get', "expense-groups/{$group}")->assertOk()->json();
        $this->assertSame(8_500_000.0, (float) $g['actual_amount']);
        $this->assertSame(3, $g['items_count']);
        $this->assertCount(3, $g['transactions']);
        $this->assertSame('Mua sắm', $g['by_category'][0]['name']);

        // Báo cáo chỉ tính các chi tiết (không cộng thêm khoản cha).
        $this->assertSame(8_500_000.0, (float) $this->dashboard()['expense']['actual']);
        $this->assertCount(3, $this->api('get', "transactions?expense_group_id={$group}")->json('data'));

        // Không xóa được khoản chi còn chi tiết.
        $this->api('delete', "expense-groups/{$group}")->assertStatus(422);
    }

    public function test_group_and_recurring_scoped_to_family(): void
    {
        $other = $this->postJson('/api/finance/families', ['name' => 'Nhà B'])->json('id');
        $groupB = $this->postJson("/api/finance/families/{$other}/expense-groups", ['name' => 'Của nhà B'])->json('id');

        $this->api('post', 'transactions', [
            'kind' => 'expense', 'paid' => true, 'deduct_remaining' => false, 'category_id' => $this->categoryId('expense'), 'transaction_date' => '2026-12-20',
            'amount' => 1000, 'payment_method' => 'bank', 'financial_account_id' => $this->bankId, 'expense_group_id' => $groupB,
        ])->assertUnprocessable();
        $this->api('get', "expense-groups/{$groupB}")->assertNotFound();
    }
}
