<?php

namespace Tests\Feature\Finance;

use Carbon\CarbonImmutable;

/** Báo cáo năm: kế hoạch – thực tế – chênh lệch, chọn được năm quá khứ / tương lai. */
class YearReportTest extends FinanceTestCase
{
    public function test_year_report_plan_actual_difference(): void
    {
        $this->travelTo(CarbonImmutable::parse('2026-12-10'));
        $food = $this->categoryId('expense', 'Ăn uống');
        $this->api('post', 'recurring-expenses', [
            'name' => 'Internet', 'category_id' => $this->categoryId('expense', 'Internet'), 'amount' => 300_000,
            'payment_method' => 'bank', 'financial_account_id' => $this->bankId, 'day_of_month' => 5,
            'start_year' => 2026, 'start_month' => 11,
        ])->assertCreated();
        $this->api('put', 'budgets', ['year' => 2026, 'month' => 12, 'items' => [
            ['category_id' => $food, 'planned_amount' => 4_000_000],
        ]])->assertOk();
        $this->api('post', 'transactions', [
            'kind' => 'expense', 'category_id' => $food, 'transaction_date' => '2026-12-05', 'amount' => 4_500_000,
            'payment_method' => 'bank', 'financial_account_id' => $this->bankId, 'paid' => true, 'deduct_remaining' => false,
        ])->assertCreated();

        $r = $this->api('get', 'reports/year?year=2026')->assertOk()->json();
        $this->assertSame('current', $r['status']);
        $dec = $r['months'][11];
        $this->assertSame(4_300_000.0, (float) $dec['expense']['planned']);
        $this->assertSame(4_500_000.0, (float) $dec['expense']['actual']);
        $this->assertSame(200_000.0, (float) $dec['expense']['difference']);
        $this->assertSame(300_000.0, (float) $r['months'][10]['expense']['planned']); // tháng 11
        $this->assertSame(4_600_000.0, (float) $r['totals']['expense']['planned']);
        $this->assertSame(4_500_000.0, (float) $r['totals']['expense']['actual']);
        $line = collect($r['expense_categories'])->firstWhere('category_id', $food);
        $this->assertSame(500_000.0, (float) $line['difference']);
        $this->assertNotNull($r['by_member']);

        // Năm tương lai: chỉ có kế hoạch.
        $n = $this->api('get', 'reports/year?year=2027')->assertOk()->json();
        $this->assertSame('future', $n['status']);
        $this->assertSame(3_600_000.0, (float) $n['totals']['expense']['planned']);
        $this->assertNull($n['totals']['expense']['actual']);
        $this->assertNull($n['months'][0]['expense']['actual']);
        $this->assertNull($n['by_member']);

        // Năm quá khứ.
        $this->assertSame('past', $this->api('get', 'reports/year?year=2025')->json('status'));
    }
}
