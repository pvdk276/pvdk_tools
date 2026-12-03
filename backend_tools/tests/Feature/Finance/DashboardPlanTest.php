<?php

namespace Tests\Feature\Finance;

use Illuminate\Support\Carbon;

/** Mục 18.1: Dashboard Kế hoạch/Thực tế/Chênh lệch, checkbox Đã thanh toán, Tích lũy, chi cha – con. */
class DashboardPlanTest extends FinanceTestCase
{
    private function remainingMainId(): int
    {
        return $this->api('get', 'remaining?year=2026&month=12')->json('0.remaining_item_id');
    }

    private function saveExpense(int $amount, string $date = '2026-12-05'): int
    {
        return $this->api('post', 'transactions', [
            'kind' => 'expense', 'category_id' => $this->categoryId('expense', 'Ăn uống'), 'transaction_date' => $date,
            'amount' => $amount, 'payment_method' => 'bank', 'financial_account_id' => $this->bankId,
        ])->assertCreated()->json('data.id');
    }

    /** Nhập khoản chi chỉ lưu; tích "Đã thanh toán" mới là thực tế đã chi và trừ Còn lại (mục 18.1). */
    public function test_expense_is_only_saved_until_paid_checkbox(): void
    {
        $food = $this->categoryId('expense', 'Ăn uống');
        $this->api('put', 'budgets', ['year' => 2026, 'month' => 12, 'items' => [
            ['category_id' => $food, 'planned_amount' => 3_000_000],
        ]])->assertOk();
        $this->api('put', 'remaining', ['year' => 2026, 'month' => 12, 'items' => [
            ['remaining_item_id' => $this->remainingMainId(), 'planned_amount' => 8_000_000, 'actual_amount' => 10_000_000],
        ]])->assertOk();

        // Chỉ lưu: chưa là thực tế, chưa trừ tài khoản, chưa trừ Còn lại.
        $tx = $this->saveExpense(500_000);
        $d = $this->dashboard();
        $this->assertSame(0.0, (float) $d['expense']['actual']);
        $this->assertSame(500_000.0, (float) $d['expense']['pending']);
        $this->assertSame(10_000_000.0, (float) $d['remaining']['actual']);
        $this->assertSame(10_000_000.0, $this->balance($this->bankId));
        $this->assertCount(1, $d['unpaid_expenses']);
        $line = collect($d['expense_lines'])->firstWhere('category_id', $food);
        $this->assertSame(500_000.0, (float) $line['pending_amount']);

        // Khoản chưa thanh toán vẫn sửa được số tiền.
        $this->api('put', "transactions/{$tx}", ['amount' => 600_000])->assertOk()->assertJsonPath('status', 'confirmed');

        // Tích, không trừ tài khoản → thực tế + trừ Còn lại, số dư giữ nguyên.
        $this->api('post', "transactions/{$tx}/pay", ['deduct_account' => false])->assertOk();
        $this->api('post', "transactions/{$tx}/pay")->assertUnprocessable();
        $d = $this->dashboard();
        $this->assertSame(600_000.0, (float) $d['expense']['actual']);
        $this->assertSame(0.0, (float) $d['expense']['pending']);
        $this->assertSame(9_400_000.0, (float) $d['remaining']['actual']);
        $this->assertSame(-2_400_000.0, (float) $d['expense']['difference']);
        $this->assertSame(10_000_000.0, $this->balance($this->bankId));
        $this->assertCount(0, $d['unpaid_expenses']);

        // Bỏ tích → hoàn lại; tích lại có trừ tài khoản.
        $this->api('post', "transactions/{$tx}/unpay")->assertOk();
        $this->assertSame(10_000_000.0, (float) $this->dashboard()['remaining']['actual']);
        $this->api('post', "transactions/{$tx}/pay", ['deduct_account' => true])->assertOk();
        $this->assertSame(10_000_000.0 - 600_000, $this->balance($this->bankId));
        $this->assertSame(9_400_000.0, (float) $this->dashboard()['remaining']['actual']);

        // Hủy khoản đã thanh toán → hoàn cả tài khoản và Còn lại.
        $this->api('post', "transactions/{$tx}/cancel")->assertOk();
        $this->assertSame(10_000_000.0, $this->balance($this->bankId));
        $this->assertSame(10_000_000.0, (float) $this->dashboard()['remaining']['actual']);
    }

    /** Còn lại lũy kế: tháng không nhập thì lấy Còn lại cuối tháng trước; sửa tháng trước lan sang tháng sau. */
    public function test_remaining_carries_over_month_to_month(): void
    {
        $item = $this->remainingMainId();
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

        // Thanh toán trong tháng 12 → trừ từ số chuyển sang; tháng 11 không đổi; tháng 1 nhận tiếp.
        $tx = $this->saveExpense(2_000_000, '2026-12-10');
        $this->api('post', "transactions/{$tx}/pay")->assertOk();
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
        $this->api('post', "transactions/{$tx}/unpay")->assertOk();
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

    /** Tích lũy lũy kế: thực tế = tổng tài sản tích lũy tính đến cuối tháng; kế hoạch chuyển từ tháng trước. */
    public function test_accumulation_is_cumulative_from_assets(): void
    {
        Carbon::setTestNow('2026-12-15');
        $gold = $this->api('post', 'assets', [
            'name' => 'Vàng SJC', 'asset_type' => 'gold', 'quantity' => 5,
            'original_unit_price' => 8_000_000, 'acquired_at' => '2026-09-10',
        ])->assertCreated()->json('id');
        $this->api('post', "assets/{$gold}/valuations", ['valuation_date' => '2026-11-20', 'unit_price' => 9_000_000])->assertOk();
        $this->api('post', 'assets', [
            'name' => 'Tiết kiệm 6 tháng', 'asset_type' => 'term_deposit', 'quantity' => 1,
            'original_unit_price' => 100_000_000, 'acquired_at' => '2026-12-01',
        ])->assertCreated();

        $acc = fn (int $y, int $m) => $this->dashboard($y, $m)['accumulation'];
        $this->assertSame(0.0, (float) $acc(2026, 8)['actual']);            // chưa có tài sản
        $this->assertSame(40_000_000.0, (float) $acc(2026, 10)['actual']);   // vàng theo giá gốc
        $this->assertSame(45_000_000.0, (float) $acc(2026, 11)['actual']);   // định giá 20/11
        $this->assertSame(145_000_000.0, (float) $acc(2026, 12)['actual']);  // + tiết kiệm, giá hiện tại

        // Kế hoạch nhập tháng 11 → tháng 12 lấy theo; nhập tay thực tế chỉ áp dụng tháng đó.
        $this->api('put', 'accumulation', ['year' => 2026, 'month' => 11, 'planned_amount' => 150_000_000])->assertOk();
        $this->assertSame(150_000_000.0, (float) $acc(2026, 12)['planned']);
        $this->assertTrue($acc(2026, 12)['planned_carried']);
        $this->assertSame(-5_000_000.0, (float) $acc(2026, 12)['difference']);
        Carbon::setTestNow();
    }

    public function test_expense_groups_are_parent_child_with_parent_total(): void
    {
        $gid = $this->api('post', 'expense-groups', ['name' => 'Đi về Tết'])->assertCreated()->json('id');
        foreach ([1_000_000, 2_500_000] as $amount) {
            $this->api('post', 'transactions', [
                'kind' => 'expense', 'paid' => true, 'deduct_remaining' => false, 'category_id' => $this->categoryId('expense'), 'transaction_date' => '2026-12-10',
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
