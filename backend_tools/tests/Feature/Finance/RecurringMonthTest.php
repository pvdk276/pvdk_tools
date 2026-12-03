<?php

namespace Tests\Feature\Finance;

use Carbon\CarbonImmutable;

/** Dữ liệu chi cố định tách theo tháng: sửa cài đặt không ảnh hưởng tháng cũ, tháng nào cũng sửa riêng được. */
class RecurringMonthTest extends FinanceTestCase
{
    private function create(): int
    {
        $this->travelTo(CarbonImmutable::parse('2026-12-10'));

        return $this->api('post', 'recurring-expenses', [
            'name' => 'Internet', 'category_id' => $this->categoryId('expense', 'Internet'), 'amount' => 300_000,
            'payment_method' => 'bank', 'financial_account_id' => $this->bankId,
            'day_of_month' => 5, 'start_year' => 2026, 'start_month' => 12,
        ])->assertCreated()->json('id');
    }

    private function item(int $y, int $m): ?array
    {
        return $this->api('get', "recurring-expenses?year={$y}&month={$m}")->json('items.0');
    }

    public function test_editing_template_keeps_past_months(): void
    {
        $id = $this->create();
        $this->travelTo(CarbonImmutable::parse('2027-02-10'));

        $this->api('put', "recurring-expenses/{$id}", ['amount' => 400_000, 'name' => 'Internet mới'])->assertOk();

        // Tháng 12, 1 đã qua: giữ nguyên 300k.
        $this->assertSame(300_000.0, (float) $this->item(2026, 12)['amount']);
        $this->assertSame('Internet', $this->item(2027, 1)['name']);
        $this->assertSame(300_000.0, (float) $this->dashboard(2027, 1)['expense']['planned']);
        // Từ tháng hiện tại: theo cài đặt mới.
        $this->assertSame(400_000.0, (float) $this->item(2027, 2)['amount']);
        $this->assertSame(400_000.0, (float) $this->item(2027, 5)['amount']);

        // Ngừng từ tháng 3 → tháng cũ vẫn còn.
        $this->api('post', "recurring-expenses/{$id}/stop", ['year' => 2027, 'month' => 3])->assertOk();
        $this->assertNull($this->item(2027, 3));
        $this->assertSame(300_000.0, (float) $this->item(2026, 12)['amount']);
    }

    public function test_month_can_be_edited_skipped_and_reset(): void
    {
        $id = $this->create();
        $this->travelTo(CarbonImmutable::parse('2027-02-10'));

        // Sửa riêng tháng cũ.
        $this->api('put', "recurring-expenses/{$id}/month", ['year' => 2027, 'month' => 1, 'amount' => 350_000, 'day_of_month' => 20])->assertOk();
        $jan = $this->item(2027, 1);
        $this->assertSame(350_000.0, (float) $jan['amount']);
        $this->assertTrue($jan['is_custom']);
        $this->assertSame('2027-01-20', $jan['due_date']);
        $this->assertSame(300_000.0, (float) $this->item(2026, 12)['amount']);
        $this->assertSame(300_000.0, (float) $this->item(2027, 2)['amount']);

        // Thanh toán theo số của tháng đó.
        $this->api('post', "recurring-expenses/{$id}/pay", ['year' => 2027, 'month' => 1])->assertCreated();
        $this->assertSame(350_000.0, (float) $this->item(2027, 1)['transaction']['amount']);

        // Bỏ khoản trong tháng 12 → không tính vào kế hoạch, không thanh toán được.
        $this->api('put', "recurring-expenses/{$id}/month", ['year' => 2026, 'month' => 12, 'is_skipped' => true])->assertOk();
        $dec = $this->api('get', 'recurring-expenses?year=2026&month=12')->json();
        $this->assertTrue($dec['items'][0]['is_skipped']);
        $this->assertSame(0.0, (float) $dec['planned_total']);
        $this->assertSame(0.0, (float) $this->dashboard(2026, 12)['expense']['planned']);
        $this->api('post', "recurring-expenses/{$id}/pay", ['year' => 2026, 'month' => 12])->assertUnprocessable();

        // Tháng hiện tại: sửa riêng rồi bỏ sửa riêng; tháng cũ không bỏ sửa riêng được.
        $this->api('put', "recurring-expenses/{$id}/month", ['year' => 2027, 'month' => 2, 'amount' => 999_000])->assertOk();
        $this->assertSame(999_000.0, (float) $this->item(2027, 2)['amount']);
        $this->api('put', "recurring-expenses/{$id}", ['amount' => 410_000])->assertOk();
        $this->assertSame(999_000.0, (float) $this->item(2027, 2)['amount']);
        $this->api('delete', "recurring-expenses/{$id}/month?year=2027&month=2")->assertNoContent();
        $this->assertSame(410_000.0, (float) $this->item(2027, 2)['amount']);
        $this->api('delete', "recurring-expenses/{$id}/month?year=2027&month=1")->assertUnprocessable();
    }

    /** Thời hạn: chỉ áp dụng từ tháng bắt đầu đến tháng kết thúc; sửa được thời hạn. */
    public function test_recurring_with_end_month(): void
    {
        $this->travelTo(CarbonImmutable::parse('2026-12-10'));
        $id = $this->api('post', 'recurring-expenses', [
            'name' => 'Trả góp', 'category_id' => $this->categoryId('expense', 'Internet'), 'amount' => 1_000_000,
            'payment_method' => 'bank', 'financial_account_id' => $this->bankId, 'day_of_month' => 5,
            'start_year' => 2026, 'start_month' => 12, 'end_year' => 2027, 'end_month' => 2,
        ])->assertCreated()->json('id');
        $this->assertNotNull($this->item(2027, 2));
        $this->assertNull($this->item(2027, 3));

        // Kéo dài đến 4/2027, sau đó bỏ thời hạn.
        $this->api('put', "recurring-expenses/{$id}", ['end_year' => 2027, 'end_month' => 4])->assertOk();
        $this->assertNotNull($this->item(2027, 4));
        $this->assertNull($this->item(2027, 5));
        $this->api('put', "recurring-expenses/{$id}", ['end_year' => null, 'end_month' => null])->assertOk();
        $this->assertNotNull($this->item(2028, 6));

        // Tháng kết thúc trước tháng bắt đầu → lỗi.
        $this->api('put', "recurring-expenses/{$id}", ['end_year' => 2026, 'end_month' => 11])->assertUnprocessable();
    }
}
