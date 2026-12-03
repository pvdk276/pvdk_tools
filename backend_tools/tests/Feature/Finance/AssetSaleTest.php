<?php

namespace Tests\Feature\Finance;

use Illuminate\Support\Carbon;

/** Bán tài sản: bán từng phần, giá bán, ngày bán; tích lũy các tháng trước tính đúng số còn nắm giữ. */
class AssetSaleTest extends FinanceTestCase
{
    public function test_partial_and_full_sale_with_history(): void
    {
        Carbon::setTestNow('2026-12-15');
        $gold = $this->api('post', 'assets', [
            'name' => 'Vàng SJC', 'asset_type' => 'gold', 'unit' => 'chỉ', 'quantity' => 10,
            'original_unit_price' => 8_000_000, 'acquired_at' => '2026-08-05',
        ])->assertCreated()->json('id');
        $this->api('post', "assets/{$gold}/valuations", ['valuation_date' => '2026-09-20', 'unit_price' => 8_500_000])->assertOk();

        // Bán 4 chỉ ngày 15/10 giá 9tr, nhận tiền vào ngân hàng.
        $res = $this->api('post', "assets/{$gold}/sales", [
            'sale_date' => '2026-10-15', 'quantity' => 4, 'unit_price' => 9_000_000, 'financial_account_id' => $this->bankId,
        ])->assertCreated()->json();
        $this->assertSame(6.0, (float) $res['quantity']);
        $this->assertSame('holding', $res['status']);
        $this->assertSame(4_000_000.0, (float) $res['realized_profit']); // 4 × (9tr − 8tr)
        $this->assertSame(10_000_000.0 + 36_000_000, $this->balance($this->bankId));

        // Không bán quá số đang nắm giữ.
        $this->api('post', "assets/{$gold}/sales", ['sale_date' => '2026-11-10', 'quantity' => 7, 'unit_price' => 9_000_000])
            ->assertUnprocessable()->assertJsonValidationErrors('quantity');

        // Bán nốt 6 chỉ ngày 10/11, không ghi vào tài khoản → bán hết.
        $res = $this->api('post', "assets/{$gold}/sales", ['sale_date' => '2026-11-10', 'quantity' => 6, 'unit_price' => 9_200_000])
            ->assertCreated()->json();
        $this->assertSame('sold', $res['status']);
        $this->assertSame('2026-11-10', $res['sold_at']);
        $this->assertCount(2, $res['sales']);

        // Tích lũy lũy kế theo số còn nắm giữ cuối mỗi tháng.
        $acc = fn (int $m) => (float) $this->dashboard(2026, $m)['accumulation']['actual'];
        $this->assertSame(80_000_000.0, $acc(8));   // 10 × giá gốc
        $this->assertSame(85_000_000.0, $acc(9));   // 10 × 8,5tr (định giá 20/9)
        $this->assertSame(51_000_000.0, $acc(10));  // còn 6 × 8,5tr
        $this->assertSame(0.0, $acc(11));           // đã bán hết
        $this->assertSame(0.0, $acc(12));

        // Hoàn tác lần bán 4 chỉ → số lượng và số dư trả lại.
        $saleId = collect($res['sales'])->firstWhere('sale_date', '2026-10-15')['id'];
        $res = $this->api('post', "assets/{$gold}/sales/{$saleId}/cancel")->assertOk()->json();
        $this->assertSame(4.0, (float) $res['quantity']);
        $this->assertSame('holding', $res['status']);
        $this->assertSame(10_000_000.0, $this->balance($this->bankId));
        $this->assertSame(85_000_000.0, $acc(10));  // lần bán tháng 10 đã hoàn tác
        $this->assertSame(34_000_000.0, $acc(11));  // còn 4 × 8,5tr
        Carbon::setTestNow();
    }

    public function test_manual_sold_flag_keeps_sale_date(): void
    {
        Carbon::setTestNow('2026-12-15');
        $id = $this->api('post', 'assets', [
            'name' => 'Cổ phiếu', 'asset_type' => 'stock', 'quantity' => 100,
            'original_unit_price' => 50_000, 'acquired_at' => '2026-06-01',
        ])->json('id');
        $this->api('put', "assets/{$id}", ['status' => 'sold', 'sold_at' => '2026-10-01'])->assertOk()->assertJsonPath('sold_at', '2026-10-01');
        $this->assertSame(5_000_000.0, (float) $this->dashboard(2026, 9)['accumulation']['actual']);
        $this->assertSame(0.0, (float) $this->dashboard(2026, 10)['accumulation']['actual']);
        Carbon::setTestNow();
    }

    /** Đơn giá nhập số lẻ; sửa/xoá lần định giá đã cập nhật. */
    public function test_decimal_price_and_edit_valuation(): void
    {
        Carbon::setTestNow('2026-12-15');
        $usd = $this->api('post', 'assets', [
            'name' => 'Cổ phiếu ABC', 'asset_type' => 'stock', 'unit' => 'cp', 'quantity' => 100,
            'original_unit_price' => 12.345678, 'acquired_at' => '2026-08-05',
        ])->assertCreated()->json('id');
        $res = $this->api('post', "assets/{$usd}/valuations", ['valuation_date' => '2026-11-20', 'unit_price' => 15.5])->assertOk()->json();
        $this->assertSame(12.345678, (float) $res['original_unit_price']);
        $this->assertSame(1550.0, (float) $res['current_value']);

        $v = collect($res['valuations'])->firstWhere('valuation_date', '2026-11-20');
        $res = $this->api('put', "assets/{$usd}/valuations/{$v['id']}", ['unit_price' => 16.25, 'quantity' => 120, 'note' => 'sửa'])->assertOk()->json();
        $this->assertSame(16.25, (float) $res['current_unit_price']);
        $this->assertSame(120.0, (float) $res['quantity']);
        $this->assertSame(1950.0, (float) collect($res['valuations'])->firstWhere('id', $v['id'])['total_value']);

        // Xoá lần định giá mới nhất → quay về lần trước.
        $res = $this->api('delete', "assets/{$usd}/valuations/{$v['id']}")->assertOk()->json();
        $this->assertSame(12.345678, (float) $res['current_unit_price']);
        $this->assertSame(100.0, (float) $res['quantity']);
        $only = $res['valuations'][0]['id'];
        $this->api('delete', "assets/{$usd}/valuations/{$only}")->assertUnprocessable();
        Carbon::setTestNow();
    }
}
