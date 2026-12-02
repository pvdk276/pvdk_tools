<?php

namespace Tests\Feature\Finance;

use Illuminate\Support\Carbon;

class MonthStartDayTest extends FinanceTestCase
{
    private function income(string $date, int $amount): void
    {
        $this->api('post', 'transactions', [
            'kind' => 'income', 'category_id' => $this->categoryId('income'), 'transaction_date' => $date,
            'amount' => $amount, 'financial_account_id' => $this->bankId,
        ])->assertCreated();
    }

    public function test_period_runs_from_start_day_to_day_before_next_start(): void
    {
        $this->api('put', '', ['month_start_day' => 15])->assertOk()->assertJsonPath('month_start_day', 15);

        $this->income('2027-01-14', 1_000);   // thuộc tháng 12/2026
        $this->income('2027-01-15', 20_000);  // ngày đầu tháng 1/2027
        $this->income('2027-02-14', 300_000); // ngày cuối tháng 1/2027
        $this->income('2027-02-15', 4_000_000); // tháng 2/2027

        $jan = $this->dashboard(2027, 1);
        $this->assertSame(['year' => 2027, 'month' => 1, 'start' => '2027-01-15', 'end' => '2027-02-14'], $jan['period']);
        $this->assertSame(320_000.0, (float) $jan['income']['actual']);
        $this->assertSame(1_000.0, (float) $this->dashboard(2026, 12)['income']['actual']);
        $this->assertSame(4_000_000.0, (float) $this->dashboard(2027, 2)['income']['actual']);

        $list = $this->api('get', 'transactions?year=2027&month=1')->json('data');
        $this->assertCount(2, $list);

        $line = collect($this->api('get', 'budgets?type=income&year=2027&month=1')->json())->sum('actual_amount');
        $this->assertSame(320_000.0, (float) $line);

        // Năm tài chính 2027 = 15/01/2027 → 14/01/2028
        $year = $this->api('get', 'reports/period?year=2027')->json();
        $this->assertSame('2027-01-15', $year['from']);
        $this->assertSame('2028-01-14', $year['to']);
        $this->assertSame(4_320_000.0, (float) $year['income']);
    }

    public function test_start_day_is_clamped_to_short_months_and_current_period(): void
    {
        $this->api('put', '', ['month_start_day' => 31])->assertOk();
        $feb = $this->dashboard(2027, 2)['period'];
        $this->assertSame('2027-02-28', $feb['start']);
        $this->assertSame('2027-03-30', $feb['end']);

        $this->api('put', '', ['month_start_day' => 15]);
        Carbon::setTestNow('2027-02-10');
        $this->assertSame(['year' => 2027, 'month' => 1, 'start' => '2027-01-15', 'end' => '2027-02-14'],
            $this->api('get', '')->json('current_period'));
        Carbon::setTestNow();

        $this->api('put', '', ['month_start_day' => 32])->assertUnprocessable();
    }
}
