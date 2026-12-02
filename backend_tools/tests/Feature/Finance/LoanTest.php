<?php

namespace Tests\Feature\Finance;

class LoanTest extends FinanceTestCase
{
    private function createLoan(array $overrides = []): array
    {
        return $this->api('post', 'loans', $overrides + [
            'name' => 'Vay mua nhà', 'lender' => 'BIDV',
            'disbursed_at' => '2026-12-16', 'original_principal' => 1_200_000_000,
            'annual_interest_rate' => 9, 'repayment_method' => 'equal_principal',
            'first_payment_date' => '2027-01-16', 'term_periods' => 120,
            'prepayment_fee_rate' => 1,
        ])->assertCreated()->json();
    }

    public function test_create_loan_generates_schedule_and_disbursement_is_not_income(): void
    {
        $loan = $this->createLoan(['receive_account_id' => $this->bankId]);
        $detail = $this->api('get', "loans/{$loan['id']}")->json();
        $rows = $detail['schedule_version']['rows'];

        $this->assertCount(120, $rows);
        $this->assertSame(10_000_000.0, (float) $rows[0]['planned_principal']);
        $this->assertSame('2027-01-16', $rows[0]['due_date']);
        // 1.2 tỷ × 9% × 31/365
        $this->assertSame(round(1_200_000_000 * 0.09 * 31 / 365), (float) $rows[0]['planned_interest']);
        $this->assertSame(1_200_000_000.0, round(array_sum(array_column($rows, 'planned_principal'))));
        $this->assertSame(0.0, (float) end($rows)['closing_principal']);

        $this->assertSame(1_210_000_000.0, $this->balance($this->bankId));
        $this->assertSame(0.0, (float) $this->dashboard()['income']['actual']);
        $this->assertSame(1_200_000_000.0, (float) $this->api('get', 'reports/net-worth')->json('loan_debt'));
    }

    public function test_annuity_schedule_has_equal_payments_and_clears_balance(): void
    {
        $loan = $this->createLoan(['repayment_method' => 'annuity', 'day_count' => '30_360', 'term_periods' => 12, 'original_principal' => 120_000_000, 'annual_interest_rate' => 12]);
        $rows = $this->api('get', "loans/{$loan['id']}")->json('schedule_version.rows');

        $this->assertCount(12, $rows);
        $this->assertSame(10_661_855.0, (float) $rows[0]['planned_total']);
        $this->assertSame((float) $rows[0]['planned_total'], (float) $rows[5]['planned_total']);
        $this->assertSame(0.0, (float) end($rows)['closing_principal']);
    }

    /** Tiêu chí 5 & 6: trả gốc giảm dư nợ, không là chi tiêu tiêu dùng; lãi là chi phí tài chính. */
    public function test_regular_payment_splits_principal_and_interest(): void
    {
        $loan = $this->createLoan();
        $this->api('post', "loans/{$loan['id']}/payments", [
            'financial_account_id' => $this->bankId, 'payment_date' => '2026-12-16',
            'principal_paid' => 1_000_000, 'interest_paid' => 400_000, 'fee_paid' => 0,
        ])->assertCreated();

        $this->assertSame(8_600_000.0, $this->balance($this->bankId));
        $this->assertSame(1_199_000_000.0, (float) $this->api('get', "loans/{$loan['id']}")->json('outstanding_principal'));

        $dash = $this->dashboard();
        $this->assertSame(0.0, (float) $dash['expense']['consumption']);
        $this->assertSame(400_000.0, (float) $dash['expense']['financial']);
        $this->assertSame(1_400_000.0, (float) $dash['cash_flow']['outflow']);
    }

    /** 16.11: tính lại tạo preview, không ghi đè; áp dụng tạo phiên bản mới, lịch cũ vẫn tra cứu được. */
    public function test_recalculate_creates_preview_and_apply_supersedes(): void
    {
        $loan = $this->createLoan();
        $before = $this->api('get', "loans/{$loan['id']}")->json('schedule_version');

        $preview = $this->api('post', "loans/{$loan['id']}/recalculate", [
            'mode' => 'reduce_payment', 'annual_interest_rate' => 7, 'reason' => 'Lãi suất thả nổi giảm',
        ])->assertCreated()->json();

        $this->assertSame('preview', $preview['version']['status']);
        $this->assertSame($before['id'], $this->api('get', "loans/{$loan['id']}")->json('schedule_version.id'));
        $this->assertGreaterThan(0, $preview['comparison']['interest_saved']);

        $this->api('post', "loans/{$loan['id']}/versions/{$preview['version']['id']}/apply")->assertOk();
        $versions = collect($this->api('get', "loans/{$loan['id']}/versions")->json());
        $this->assertSame('superseded', $versions->firstWhere('id', $before['id'])['status']);
        $this->assertSame('applied', $versions->firstWhere('id', $preview['version']['id'])['status']);
        $this->assertSame(7.0, (float) $this->api('get', "loans/{$loan['id']}")->json('annual_interest_rate'));
    }

    /** 16.11 (6,7,8): trả trước một phần, rút ngắn kỳ hạn; kỳ đã trả giữ nguyên. */
    public function test_partial_prepayment_reduce_term_keeps_paid_rows(): void
    {
        $loan = $this->createLoan(['original_principal' => 800_000_000]);
        $this->api('post', "loans/{$loan['id']}/payments", [
            'financial_account_id' => $this->bankId, 'payment_date' => '2027-01-16',
            'principal_paid' => 6_666_667, 'interest_paid' => 6_115_068,
        ])->assertCreated();
        $this->api('post', 'transactions', [
            'kind' => 'income', 'category_id' => $this->categoryId('income'), 'transaction_date' => '2027-02-01',
            'amount' => 200_000_000, 'financial_account_id' => $this->bankId,
        ]);
        $balanceBefore = $this->balance($this->bankId);

        $res = $this->api('post', "loans/{$loan['id']}/prepayments", [
            'payment_date' => '2027-02-10', 'principal_amount' => 100_000_000,
            'financial_account_id' => $this->bankId, 'mode' => 'reduce_term',
        ])->assertCreated()->json();

        $this->assertSame(1_000_000.0, (float) $res['prepayment']['fee_paid']);
        $this->assertSame('draft', $res['prepayment']['status']);
        $this->assertSame($balanceBefore, $this->balance($this->bankId)); // chưa trừ tiền khi chưa xác nhận
        $this->assertLessThan(119, $res['comparison']['new']['remaining_periods']);
        $this->assertGreaterThan(0, $res['comparison']['periods_reduced']);

        $rows = $res['version']['rows'];
        $this->assertSame('paid', $rows[0]['status']);
        $this->assertSame(693_333_333.0, (float) $rows[1]['opening_principal']);

        $this->api('post', "loans/{$loan['id']}/versions/{$res['version']['id']}/apply")->assertOk();
        $this->assertSame($balanceBefore - 101_000_000, $this->balance($this->bankId));
        $this->assertSame(693_333_333.0, (float) $this->api('get', "loans/{$loan['id']}")->json('outstanding_principal'));
    }

    public function test_cancel_preview_cancels_draft_prepayment(): void
    {
        $loan = $this->createLoan();
        $res = $this->api('post', "loans/{$loan['id']}/prepayments", [
            'payment_date' => '2027-01-01', 'principal_amount' => 50_000_000, 'fee_amount' => 0,
            'financial_account_id' => $this->bankId, 'mode' => 'reduce_payment',
        ])->json();
        $this->api('post', "loans/{$loan['id']}/versions/{$res['version']['id']}/cancel")->assertOk();

        $this->assertDatabaseHas('liability_payments', ['id' => $res['prepayment']['id'], 'status' => 'cancelled']);
        $this->assertSame(1_200_000_000.0, (float) $this->api('get', "loans/{$loan['id']}")->json('outstanding_principal'));
    }

    public function test_full_settlement_marks_loan_settled(): void
    {
        $loan = $this->createLoan(['original_principal' => 5_000_000, 'term_periods' => 5]);
        $res = $this->api('post', "loans/{$loan['id']}/prepayments", [
            'payment_date' => '2027-01-01', 'principal_amount' => 5_000_000, 'fee_amount' => 0,
            'financial_account_id' => $this->bankId, 'mode' => 'reduce_payment',
        ])->assertCreated()->json();
        $this->assertSame('settlement', $res['prepayment']['payment_type']);

        $this->api('post', "loans/{$loan['id']}/versions/{$res['version']['id']}/apply")->assertOk();
        $this->assertSame('settled', $this->api('get', "loans/{$loan['id']}")->json('status'));
    }

    /** 16.7: sửa thủ công kỳ, lưu lịch sử; yêu cầu lý do khi đổi số tiền. */
    public function test_manual_edit_requires_reason_and_is_logged(): void
    {
        $loan = $this->createLoan();
        $row = $this->api('get', "loans/{$loan['id']}")->json('schedule_version.rows.0');

        $this->api('put', "loans/{$loan['id']}/schedules/{$row['id']}", ['planned_interest' => 8_000_000])->assertUnprocessable();
        $edited = $this->api('put', "loans/{$loan['id']}/schedules/{$row['id']}", [
            'planned_interest' => 8_000_000, 'reason' => 'Theo lịch ngân hàng',
        ])->assertOk()->json();

        $this->assertTrue($edited['is_manual']);
        $this->assertSame(18_000_000.0, (float) $edited['planned_total']);
        $this->assertDatabaseHas('liability_schedule_edits', ['liability_schedule_id' => $row['id'], 'reason' => 'Theo lịch ngân hàng']);

        $preview = $this->api('post', "loans/{$loan['id']}/recalculate", ['mode' => 'reduce_payment'])->json();
        $this->assertNotEmpty($preview['warnings']);
    }

    /** Lãi tính trên dư nợ ban đầu (lãi phẳng): tiền lãi các kỳ không giảm theo dư nợ. */
    public function test_flat_interest_on_original_principal(): void
    {
        $loan = $this->createLoan([
            'original_principal' => 120_000_000, 'annual_interest_rate' => 12, 'term_periods' => 12,
            'day_count' => '30_360', 'interest_method' => 'flat',
        ]);
        $rows = $this->api('get', "loans/{$loan['id']}")->json('schedule_version.rows');

        $this->assertSame(1_200_000.0, (float) $rows[0]['planned_interest']);
        $this->assertSame(1_200_000.0, (float) $rows[11]['planned_interest']);
        $this->assertSame(11_200_000.0, (float) $rows[5]['planned_total']);

        // So sánh: dư nợ giảm dần thì lãi kỳ cuối chỉ còn trên 10tr dư nợ
        $reducing = $this->createLoan([
            'original_principal' => 120_000_000, 'annual_interest_rate' => 12, 'term_periods' => 12,
            'day_count' => '30_360', 'interest_method' => 'reducing_balance',
        ]);
        $this->assertSame(100_000.0, (float) $this->api('get', "loans/{$reducing['id']}")->json('schedule_version.rows.11.planned_interest'));

        $this->createLoanRaw(['repayment_method' => 'annuity', 'interest_method' => 'flat'])->assertUnprocessable();
    }

    /** Lãi suất theo từng tháng: ưu đãi 12 tháng đầu 7%, sau đó thả nổi 10%. */
    public function test_rate_periods_apply_per_month_and_annuity_is_recomputed(): void
    {
        $loan = $this->createLoan([
            'original_principal' => 600_000_000, 'annual_interest_rate' => 7, 'term_periods' => 60,
            'repayment_method' => 'annuity', 'day_count' => '30_360',
            'rate_periods' => [
                ['effective_from' => '2027-01-01', 'annual_rate' => 7],
                ['effective_from' => '2028-01-01', 'annual_rate' => 10, 'note' => 'Hết ưu đãi'],
            ],
        ]);
        $rows = $this->api('get', "loans/{$loan['id']}")->json('schedule_version.rows');

        $this->assertSame(7.0, (float) $rows[11]['applied_rate']);  // 16/12/2027
        $this->assertSame(10.0, (float) $rows[12]['applied_rate']); // 16/01/2028
        $this->assertSame((float) $rows[0]['planned_total'], (float) $rows[11]['planned_total']);
        $this->assertGreaterThan((float) $rows[11]['planned_total'], (float) $rows[12]['planned_total']);
        $this->assertSame((float) $rows[12]['planned_total'], (float) $rows[30]['planned_total']);
        $this->assertSame(0.0, (float) end($rows)['closing_principal']);
        $this->assertSame(600_000_000.0, round(array_sum(array_column($rows, 'planned_principal'))));
    }

    /** Đổi lãi suất theo tháng không ghi đè lịch hiện tại; "Tính toán lại" tạo preview theo lãi mới. */
    public function test_changing_rate_periods_then_recalculate(): void
    {
        $loan = $this->createLoan(['day_count' => '30_360']);
        $before = $this->api('get', "loans/{$loan['id']}")->json('schedule_version');

        $this->api('put', "loans/{$loan['id']}/rate-periods", ['rate_periods' => [
            ['effective_from' => '2027-06-15', 'annual_rate' => 6],
        ]])->assertOk()->assertJsonPath('0.effective_from', '2027-06-01');
        $this->assertSame($before['id'], $this->api('get', "loans/{$loan['id']}")->json('schedule_version.id'));

        $preview = $this->api('post', "loans/{$loan['id']}/recalculate", ['mode' => 'reduce_payment'])->assertCreated()->json();
        $rows = $preview['version']['rows'];
        $this->assertSame(9.0, (float) $rows[4]['applied_rate']); // 16/05/2027
        $this->assertSame(6.0, (float) $rows[5]['applied_rate']); // 16/06/2027
        $this->assertGreaterThan(0, $preview['comparison']['interest_saved']);

        $this->api('put', "loans/{$loan['id']}/rate-periods", ['rate_periods' => [
            ['effective_from' => '2027-06-01', 'annual_rate' => 6],
            ['effective_from' => '2027-06-20', 'annual_rate' => 7],
        ]])->assertUnprocessable();
    }

    private function createLoanRaw(array $overrides)
    {
        return $this->api('post', 'loans', $overrides + [
            'name' => 'Vay', 'lender' => 'BIDV', 'disbursed_at' => '2026-12-16', 'original_principal' => 100_000_000,
            'annual_interest_rate' => 9, 'repayment_method' => 'equal_principal',
            'first_payment_date' => '2027-01-16', 'term_periods' => 12,
        ]);
    }

    public function test_import_bank_schedule_requires_matching_principal(): void
    {
        $loan = $this->createLoan(['original_principal' => 3_000_000, 'term_periods' => 3]);
        $rows = [
            ['due_date' => '2027-01-16', 'planned_principal' => 1_000_000, 'planned_interest' => 20_000],
            ['due_date' => '2027-02-16', 'planned_principal' => 1_000_000, 'planned_interest' => 15_000],
        ];
        $this->api('post', "loans/{$loan['id']}/import-schedule", ['rows' => $rows])->assertUnprocessable();

        $rows[] = ['due_date' => '2027-03-16', 'planned_principal' => 1_000_000, 'planned_interest' => 8_000];
        $res = $this->api('post', "loans/{$loan['id']}/import-schedule", ['rows' => $rows, 'is_bank_official' => true])
            ->assertCreated()->json();
        $this->assertTrue($res['version']['is_bank_official']);
        $this->assertSame(43_000.0, (float) $res['version']['total_remaining_interest']);
    }
}
