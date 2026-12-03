<?php

namespace Tests\Feature\Finance;

/** Mục 18.1: Dashboard Kế hoạch/Thực tế/Chênh lệch, checkbox Đã thanh toán, Tích lũy, chi cha – con. */
class DashboardPlanTest extends FinanceTestCase
{
    private function remainingMainId(): int
    {
        return $this->api('get', 'remaining?year=2026&month=12')->json('0.remaining_item_id');
    }

    public function test_paid_checkbox_deducts_from_remaining_actual_and_can_be_undone(): void
    {
        $food = $this->categoryId('expense', 'Ăn uống');
        $this->api('put', 'budgets', ['year' => 2026, 'month' => 12, 'items' => [
            ['category_id' => $food, 'planned_amount' => 3_000_000],
        ]])->assertOk();
        $this->api('put', 'remaining', ['year' => 2026, 'month' => 12, 'items' => [
            ['remaining_item_id' => $this->remainingMainId(), 'planned_amount' => 8_000_000, 'actual_amount' => 10_000_000],
        ]])->assertOk();

        // Giao dịch chi thực tế KHÔNG tự trừ vào Còn lại.
        $this->api('post', 'transactions', [
            'kind' => 'expense', 'category_id' => $food, 'transaction_date' => '2026-12-05', 'amount' => 500_000,
            'payment_method' => 'bank', 'financial_account_id' => $this->bankId,
        ])->assertCreated();
        $d = $this->dashboard();
        $this->assertSame(10_000_000.0, (float) $d['remaining']['actual']);
        $this->assertSame(2_000_000.0, (float) $d['remaining']['difference']);
        $this->assertSame(-2_500_000.0, (float) $d['expense']['difference']);
        $line = collect($d['expense_lines'])->firstWhere('category_id', $food);
        $this->assertFalse($line['paid']);
        $this->assertSame(2_500_000.0, (float) $line['outstanding']);

        // Tích đã thanh toán → trừ vào Còn lại thực tế, còn phải trả = 0, không đụng số dư tài khoản.
        $this->api('post', 'budgets/pay', ['year' => 2026, 'month' => 12, 'category_id' => $food, 'amount' => 3_000_000])->assertOk();
        $this->api('post', 'budgets/pay', ['year' => 2026, 'month' => 12, 'category_id' => $food])->assertUnprocessable();
        $d = $this->dashboard();
        $this->assertSame(7_000_000.0, (float) $d['remaining']['actual']);
        $line = collect($d['expense_lines'])->firstWhere('category_id', $food);
        $this->assertTrue($line['paid']);
        $this->assertSame(0.0, (float) $line['outstanding']);
        $this->assertSame(10_000_000.0 - 500_000, $this->balance($this->bankId));

        // Kế hoạch vẫn sửa được mà không mất trạng thái đã thanh toán.
        $this->api('put', 'budgets', ['year' => 2026, 'month' => 12, 'items' => [
            ['category_id' => $food, 'planned_amount' => 3_200_000],
        ]])->assertOk();
        $this->assertTrue(collect($this->dashboard()['expense_lines'])->firstWhere('category_id', $food)['paid']);

        // Bỏ tích → cộng trả lại.
        $this->api('post', 'budgets/unpay', ['year' => 2026, 'month' => 12, 'category_id' => $food])->assertNoContent();
        $this->assertSame(10_000_000.0, (float) $this->dashboard()['remaining']['actual']);
    }

    /** Còn lại lũy kế: tháng không nhập thì lấy Còn lại cuối tháng trước; sửa tháng trước lan sang tháng sau. */
    public function test_remaining_carries_over_month_to_month(): void
    {
        $item = $this->remainingMainId();
        $food = $this->categoryId('expense', 'Ăn uống');
        $set = fn (int $y, int $m, array $v) => $this->api('put', 'remaining', ['year' => $y, 'month' => $m, 'items' => [
            ['remaining_item_id' => $item] + $v,
        ]])->assertOk();
        $remaining = fn (int $y, int $m) => $this->dashboard($y, $m)['remaining'];

        $set(2026, 11, ['planned_amount' => 9_000_000, 'actual_amount' => 10_000_000]);

        // Tháng 12 chưa nhập → chuyển từ tháng 11.
        $this->assertSame(10_000_000.0, (float) $remaining(2026, 12)['actual']);
        $this->assertSame(9_000_000.0, (float) $remaining(2026, 12)['planned']);
        $row = collect($this->api('get', 'remaining?year=2026&month=12')->json())->firstWhere('remaining_item_id', $item);
        $this->assertTrue($row['actual_carried']);

        // Đã thanh toán trong tháng 12 → trừ từ số chuyển sang; tháng 11 không đổi; tháng 1 nhận tiếp.
        $this->api('post', 'budgets/pay', ['year' => 2026, 'month' => 12, 'category_id' => $food, 'amount' => 2_000_000])->assertOk();
        $this->assertSame(10_000_000.0, (float) $remaining(2026, 11)['actual']);
        $this->assertSame(8_000_000.0, (float) $remaining(2026, 12)['actual']);
        $this->assertSame(8_000_000.0, (float) $remaining(2027, 1)['actual']);

        // Sửa tháng 11 → lan sang tháng 12 và tháng 1.
        $set(2026, 11, ['actual_amount' => 12_000_000]);
        $this->assertSame(10_000_000.0, (float) $remaining(2026, 12)['actual']);
        $this->assertSame(10_000_000.0, (float) $remaining(2027, 1)['actual']);
        $this->assertSame(9_000_000.0, (float) $remaining(2026, 12)['planned']);

        // Nhập tay tháng 12 = số hiện tại (đã trừ khoản đã thanh toán); tháng 1 nhận theo.
        $set(2026, 12, ['actual_amount' => 5_000_000]);
        $this->assertSame(5_000_000.0, (float) $remaining(2026, 12)['actual']);
        $this->assertSame(5_000_000.0, (float) $remaining(2027, 1)['actual']);

        // Bỏ tích → cộng lại; gửi null → bỏ nhập tay, chuyển lại từ tháng trước.
        $this->api('post', 'budgets/unpay', ['year' => 2026, 'month' => 12, 'category_id' => $food])->assertNoContent();
        $this->assertSame(7_000_000.0, (float) $remaining(2026, 12)['actual']);
        $set(2026, 12, ['actual_amount' => null]);
        $this->assertSame(12_000_000.0, (float) $remaining(2027, 1)['actual']);
    }

    public function test_accumulation_is_entered_per_month(): void
    {
        $this->api('put', 'accumulation', ['year' => 2026, 'month' => 12, 'planned_amount' => 5_000_000, 'actual_amount' => 4_000_000])
            ->assertOk()->assertJsonPath('difference', -1_000_000);
        $acc = $this->dashboard()['accumulation'];
        $this->assertSame(5_000_000.0, (float) $acc['planned']);
        $this->assertSame(4_000_000.0, (float) $acc['actual']);
        $this->assertNull($this->dashboard(2027, 1)['accumulation']['actual_input']);
    }

    public function test_expense_groups_are_parent_child_with_parent_total(): void
    {
        $gid = $this->api('post', 'expense-groups', ['name' => 'Đi về Tết'])->assertCreated()->json('id');
        foreach ([1_000_000, 2_500_000] as $amount) {
            $this->api('post', 'transactions', [
                'kind' => 'expense', 'category_id' => $this->categoryId('expense'), 'transaction_date' => '2026-12-10',
                'amount' => $amount, 'payment_method' => 'bank', 'financial_account_id' => $this->bankId,
                'expense_group_id' => $gid, 'description' => "Chi {$amount}",
            ])->assertCreated();
        }
        $groups = $this->dashboard()['expense_groups'];
        $this->assertCount(1, $groups);
        $this->assertSame('Đi về Tết', $groups[0]['name']);
        $this->assertSame(3_500_000.0, (float) $groups[0]['total']);
        $this->assertCount(2, $groups[0]['items']);
    }
}
