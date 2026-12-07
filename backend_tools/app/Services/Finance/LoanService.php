<?php

namespace App\Services\Finance;

use App\Models\Finance\Family;
use App\Models\Finance\FinancialAccount;
use App\Models\Finance\Liability;
use App\Models\Finance\LiabilityPayment;
use App\Models\Finance\LiabilitySchedule;
use App\Models\Finance\LiabilityScheduleEdit;
use App\Models\Finance\LoanScheduleVersion;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;
use InvalidArgumentException;

/**
 * Nghiệp vụ khoản vay:
 *  - Trả gốc: giảm dư nợ, KHÔNG phải chi tiêu tiêu dùng.
 *  - Lãi/phí: chi phí tài chính.
 *  - Toàn bộ số tiền trả: giảm tài khoản tiền.
 *  - Tính lại lịch luôn tạo bản preview; chỉ áp dụng khi người dùng xác nhận.
 */
class LoanService
{
    public function __construct(
        private LedgerService $ledger,
        private LoanScheduleCalculator $calculator,
    ) {}

    public function create(Family $family, array $data): Liability
    {
        return DB::transaction(function () use ($family, $data) {
            $data['tracking_principal'] ??= $data['original_principal'];
            $data['tracking_start_date'] ??= $data['disbursed_at'];
            // Ngày trả hàng tháng = ngày của kỳ trả đầu tiên.
            $data['payment_day'] = CarbonImmutable::parse($data['first_payment_date'])->day;
            $data['interest_method'] ??= 'reducing_balance';

            $loan = $family->liabilities()->create(
                collect($data)->except(['receive_account_id', 'custom_rows', 'rate_periods'])->all()
            );
            if (! empty($data['rate_periods'])) {
                $this->setRatePeriods($loan, $data['rate_periods']);
            }

            // Nhận khoản vay: tài khoản tăng, nợ tăng — không phải thu nhập.
            if (! empty($data['receive_account_id'])) {
                $account = $this->account($family, $data['receive_account_id'], 'receive_account_id');
                $this->ledger->post($account, (float) $loan->original_principal, $loan->disbursed_at->toDateString(),
                    'loan_disbursement', $loan, "Giải ngân {$loan->name}");
            }

            $rows = $this->buildRows($loan, $data['custom_rows'] ?? []);

            $version = $this->storeVersion($loan, $rows, [
                'reason' => 'Tạo khoản vay',
                'calculation_method' => $loan->repayment_method,
                'effective_date' => $loan->tracking_start_date->toDateString(),
                'input_snapshot' => $this->snapshot($loan),
            ]);
            $version->update(['status' => 'applied', 'applied_at' => now()]);

            return $loan;
        });
    }

    /** Ghi nhận thanh toán kỳ trả nợ (định kỳ). */
    public function recordPayment(Liability $loan, array $data): LiabilityPayment
    {
        $account = $this->account($loan->family_id, $data['financial_account_id']);

        return DB::transaction(function () use ($loan, $data, $account) {
            $principal = round((float) ($data['principal_paid'] ?? 0), 2);
            $interest = round((float) ($data['interest_paid'] ?? 0), 2);
            $fee = round((float) ($data['fee_paid'] ?? 0), 2);
            if ($principal > $loan->outstandingPrincipal() + 0.001) {
                throw ValidationException::withMessages(['principal_paid' => 'Số gốc trả vượt quá dư nợ gốc hiện tại.']);
            }

            $row = isset($data['liability_schedule_id'])
                ? $this->appliedRows($loan)->whereKey($data['liability_schedule_id'])->first()
                : $this->appliedRows($loan)->whereIn('status', ['unpaid', 'partial'])->orderBy('period_no')->first();

            $payment = $loan->payments()->create([
                'family_id' => $loan->family_id,
                'liability_schedule_id' => $row?->id,
                'financial_account_id' => $account->id,
                'payment_type' => 'regular',
                'payment_date' => $data['payment_date'],
                'principal_paid' => $principal,
                'interest_paid' => $interest,
                'fee_paid' => $fee,
                'total_paid' => round($principal + $interest + $fee, 2),
                'status' => 'confirmed',
                'confirmed_at' => now(),
                'note' => $data['note'] ?? null,
            ]);

            $this->ledger->post($account, -(float) $payment->total_paid, $data['payment_date'], 'loan_payment', $payment,
                "Trả nợ {$loan->name}");

            if ($row) {
                $row->actual_principal = (float) $row->actual_principal + $principal;
                $row->actual_interest = (float) $row->actual_interest + $interest;
                $row->actual_fee = (float) $row->actual_fee + $fee;
                $row->paid_date = $data['payment_date'];
                $row->status = $row->actual_total + 0.001 >= (float) $row->planned_total ? 'paid' : 'partial';
                $row->save();
            }

            if ($loan->outstandingPrincipal() <= 0) {
                $loan->update(['status' => 'settled']);
            }

            return $payment;
        });
    }

    /** Hủy một lần trả nợ thường: hoàn tài khoản, trả lại số đã ghi vào kỳ của lịch. */
    public function cancelPayment(LiabilityPayment $payment): LiabilityPayment
    {
        if ($payment->status === 'cancelled') {
            return $payment;
        }

        return DB::transaction(function () use ($payment) {
            $this->ledger->voidFor($payment);
            if ($payment->liability_schedule_id && $row = LiabilitySchedule::find($payment->liability_schedule_id)) {
                $row->actual_principal = max(0, (float) $row->actual_principal - (float) $payment->principal_paid);
                $row->actual_interest = max(0, (float) $row->actual_interest - (float) $payment->interest_paid);
                $row->actual_fee = max(0, (float) $row->actual_fee - (float) $payment->fee_paid);
                $row->status = $row->actual_total > 0.001 ? 'partial' : 'unpaid';
                if ($row->status === 'unpaid') {
                    $row->paid_date = null;
                }
                $row->save();
            }
            $payment->update(['status' => 'cancelled', 'cancelled_at' => now()]);
            $loan = $payment->liability;
            if ($loan->status === 'settled' && $loan->outstandingPrincipal() > 0) {
                $loan->update(['status' => 'active']);
            }

            return $payment->fresh();
        });
    }

    /**
     * Tính lại lịch trả nợ → tạo phiên bản preview (chưa áp dụng).
     *
     * @return array{version: LoanScheduleVersion, comparison: array, warnings: array}
     */
    public function recalculate(Liability $loan, array $data, ?float $principalReduction = null, ?LiabilityPayment $prepayment = null): array
    {
        $current = $loan->appliedVersion()->firstOrFail();
        $currentRows = $current->rows()->get();
        $kept = $currentRows->filter(fn (LiabilitySchedule $r) => $r->isLocked());
        $future = $currentRows->reject(fn (LiabilitySchedule $r) => $r->isLocked())->values();

        $warnings = [];
        if ($current->is_bank_official) {
            $warnings[] = 'Lịch hiện tại là lịch chính thức từ ngân hàng; lịch mới sẽ thay thế khi áp dụng.';
        }
        if ($future->contains('is_manual', true)) {
            $warnings[] = 'Có kỳ tương lai đã chỉnh sửa thủ công; các giá trị này sẽ bị tính lại.';
        }
        if ($future->contains(fn (LiabilitySchedule $r) => (float) $r->prepay_principal > 0)) {
            $warnings[] = 'Có kế hoạch trả trước ở kỳ tương lai; lịch mới sẽ không còn khoản trả trước này.';
        }
        if ($kept->contains('status', 'partial')) {
            $warnings[] = 'Có kỳ đang thanh toán một phần; kỳ này được giữ nguyên, không bị ghi đè.';
        }

        $method = $data['repayment_method'] ?? $loan->repayment_method;
        if ($method === 'custom') {
            throw ValidationException::withMessages(['repayment_method' => 'Lịch tùy chỉnh cần nhập trực tiếp các kỳ.']);
        }
        $rate = (float) ($data['annual_interest_rate'] ?? $loan->annual_interest_rate);
        $mode = $data['mode'] ?? 'reduce_payment';
        $outstanding = round($loan->outstandingPrincipal() - (float) $principalReduction, 2);
        if ($outstanding < 0) {
            throw ValidationException::withMessages(['principal_amount' => 'Số gốc trả trước vượt quá dư nợ gốc.']);
        }

        $lastKept = $kept->sortBy('period_no')->last();
        $firstFuture = $future->first();
        $nextPeriodNo = ($lastKept?->period_no ?? 0) + 1;
        $firstDue = $data['first_due_date']
            ?? $firstFuture?->due_date?->toDateString()
            ?? $this->calculator->dueDate(
                CarbonImmutable::parse($lastKept?->due_date ?? $loan->first_payment_date), 1, $loan->payment_day
            )->toDateString();
        $accrualStart = $lastKept?->due_date?->toDateString() ?? $loan->tracking_start_date->toDateString();

        $params = [
            'principal' => $outstanding,
            'annual_rate' => $rate,
            'rate_periods' => $loan->rateSchedule(),
            'method' => $method,
            'interest_method' => $data['interest_method'] ?? $loan->interest_method,
            'day_count' => $data['day_count'] ?? $loan->day_count,
            'accrual_start' => $accrualStart,
            'first_due_date' => $firstDue,
            'payment_day' => $loan->payment_day,
            'mode' => $mode,
            'start_period_no' => $nextPeriodNo,
        ];
        if ($mode === 'reduce_payment') {
            $params['periods'] = (int) ($data['remaining_periods'] ?? max(1, $future->count()));
            $params['maturity_date'] = $data['maturity_date'] ?? $loan->maturity_date?->toDateString();
        } else {
            $params['fixed_amount'] = (float) ($data['fixed_amount']
                ?? ($method === 'annuity' ? $firstFuture?->planned_total : $firstFuture?->planned_principal)
                ?? 0);
        }

        $newRows = $this->calc(fn () => $this->calculator->calculate($params));

        $version = DB::transaction(function () use ($loan, $kept, $newRows, $data, $method, $params, $current) {
            $keptRows = $kept->map(fn (LiabilitySchedule $r) => $r->only([
                'period_no', 'due_date', 'interest_days', 'applied_rate', 'opening_principal', 'planned_principal', 'planned_interest',
                'planned_fee', 'planned_total', 'prepay_principal', 'prepay_fee', 'actual_principal', 'actual_interest', 'actual_fee', 'paid_date',
                'closing_principal', 'status', 'is_manual', 'note',
            ]))->map(fn ($r) => array_merge($r, [
                'due_date' => $r['due_date']->toDateString(),
                'paid_date' => $r['paid_date']?->toDateString(),
            ]))->values()->all();

            return $this->storeVersion($loan, array_merge($keptRows, $newRows), [
                'reason' => $data['reason'] ?? 'Tính toán lại',
                'calculation_method' => $method,
                'effective_date' => $data['effective_date'] ?? now()->toDateString(),
                'input_snapshot' => $params + [
                    'base_version_id' => $current->id,
                    'repayment_method' => $method,
                    'annual_interest_rate' => $params['annual_rate'],
                    'day_count' => $params['day_count'],
                    'interest_method' => $params['interest_method'],
                ],
            ]);
        });

        return [
            'version' => $version->load('rows'),
            'comparison' => $this->compare($current, $version, $prepayment),
            'warnings' => $warnings,
        ];
    }

    /** Tất toán trước hạn một phần / toàn bộ: tạo sự kiện trả trước (nháp) + lịch preview. */
    public function prepay(Liability $loan, array $data): array
    {
        $this->account($loan->family_id, $data['financial_account_id']);
        $principal = round((float) $data['principal_amount'], 2);
        $outstanding = $loan->outstandingPrincipal();
        if ($principal <= 0 || $principal > $outstanding + 0.001) {
            throw ValidationException::withMessages(['principal_amount' => 'Số gốc trả trước phải lớn hơn 0 và không vượt dư nợ gốc.']);
        }
        $isFull = abs($principal - $outstanding) < 0.01;
        $fee = isset($data['fee_amount'])
            ? round((float) $data['fee_amount'], 2)
            : round($principal * (float) $loan->prepayment_fee_rate / 100, 0);
        $interest = round((float) ($data['interest_amount'] ?? 0), 2);

        return DB::transaction(function () use ($loan, $data, $principal, $fee, $interest, $isFull) {
            $payment = $loan->payments()->create([
                'family_id' => $loan->family_id,
                'financial_account_id' => $data['financial_account_id'],
                'payment_type' => $isFull ? 'settlement' : 'prepayment',
                'recalculation_method' => $data['mode'] ?? 'reduce_payment',
                'payment_date' => $data['payment_date'],
                'principal_paid' => $principal,
                'interest_paid' => $interest,
                'fee_paid' => $fee,
                'total_paid' => round($principal + $interest + $fee, 2),
                'status' => 'draft',
                'note' => $data['note'] ?? null,
            ]);

            $result = $this->recalculate($loan, [
                'mode' => $data['mode'] ?? 'reduce_payment',
                'effective_date' => $data['payment_date'],
                'reason' => $isFull ? 'Tất toán toàn bộ trước hạn' : 'Tất toán trước hạn một phần',
            ], $principal, $payment);

            $payment->update(['schedule_version_id' => $result['version']->id]);

            return $result + ['prepayment' => $payment->fresh()];
        });
    }

    /** Nhập lịch trả nợ (từ ngân hàng hoặc tùy chỉnh) → preview. */
    public function importSchedule(Liability $loan, array $rows, bool $bankOfficial, ?string $reason): array
    {
        $current = $loan->appliedVersion()->firstOrFail();
        $kept = $current->rows()->get()->filter->isLocked();
        $startNo = ($kept->max('period_no') ?? 0) + 1;
        $newRows = $this->customRows($rows, $loan->outstandingPrincipal(), $startNo);

        $version = DB::transaction(function () use ($loan, $kept, $newRows, $bankOfficial, $reason, $current) {
            $keptRows = $kept->map(fn ($r) => collect($r->getAttributes())
                ->only(['period_no', 'due_date', 'interest_days', 'applied_rate', 'opening_principal', 'planned_principal',
                    'planned_interest', 'planned_fee', 'planned_total', 'prepay_principal', 'prepay_fee', 'actual_principal', 'actual_interest',
                    'actual_fee', 'paid_date', 'closing_principal', 'status', 'is_manual', 'note'])->all())
                ->values()->all();

            $version = $this->storeVersion($loan, array_merge($keptRows, $newRows), [
                'reason' => $reason ?? ($bankOfficial ? 'Nhập lịch ngân hàng' : 'Lịch tùy chỉnh'),
                'calculation_method' => 'custom',
                'effective_date' => now()->toDateString(),
                'input_snapshot' => ['base_version_id' => $current->id, 'repayment_method' => 'custom'],
            ]);
            $version->update(['is_bank_official' => $bankOfficial]);

            return $version;
        });

        return ['version' => $version->load('rows'), 'comparison' => $this->compare($current, $version), 'warnings' => []];
    }

    /**
     * Thiết lập lãi suất theo từng tháng (thay toàn bộ danh sách). Không tự ghi đè lịch đang áp dụng:
     * người dùng nhấn "Tính toán lại" để xem trước lịch theo lãi suất mới.
     */
    public function setRatePeriods(Liability $loan, array $periods): Liability
    {
        $months = array_map(fn ($r) => CarbonImmutable::parse($r['effective_from'])->startOfMonth()->toDateString(), $periods);
        if (count($months) !== count(array_unique($months))) {
            throw ValidationException::withMessages(['rate_periods' => 'Mỗi tháng chỉ được thiết lập một mức lãi suất.']);
        }

        DB::transaction(function () use ($loan, $periods) {
            $loan->ratePeriods()->delete();
            foreach ($periods as $r) {
                $loan->ratePeriods()->create([
                    'effective_from' => CarbonImmutable::parse($r['effective_from'])->startOfMonth()->toDateString(),
                    'annual_rate' => $r['annual_rate'],
                    'note' => $r['note'] ?? null,
                ]);
            }
        });

        return $loan->fresh();
    }

    /** Xác nhận áp dụng phiên bản preview. */
    public function applyVersion(LoanScheduleVersion $version): LoanScheduleVersion
    {
        if ($version->status !== 'preview') {
            throw ValidationException::withMessages(['version' => 'Chỉ áp dụng được lịch ở trạng thái xem trước.']);
        }
        $loan = $version->liability;

        return DB::transaction(function () use ($version, $loan) {
            $current = $loan->appliedVersion()->lockForUpdate()->first();
            $baseId = $version->input_snapshot['base_version_id'] ?? null;
            $stale = ($current && $baseId && $current->id !== $baseId)
                || $loan->payments()->where('status', 'confirmed')
                    ->where('created_at', '>', $version->created_at)->exists();
            if ($stale) {
                throw ValidationException::withMessages(['version' => 'Lịch xem trước đã cũ (có thay đổi sau khi tính). Vui lòng tính lại.']);
            }

            $current?->update(['status' => 'superseded']);
            $version->update(['status' => 'applied', 'applied_at' => now()]);
            if ($current) {
                $this->relinkPayments($current, $version);
            }

            $snap = $version->input_snapshot;
            $loan->update(array_filter([
                'repayment_method' => $snap['repayment_method'] ?? null,
                'annual_interest_rate' => $snap['annual_interest_rate'] ?? null,
                'day_count' => $snap['day_count'] ?? null,
                'interest_method' => $snap['interest_method'] ?? null,
                'maturity_date' => $snap['maturity_date'] ?? null,
            ], fn ($v) => $v !== null));

            $prepayment = $loan->payments()->where('schedule_version_id', $version->id)->where('status', 'draft')->first();
            if ($prepayment) {
                $account = $this->account($loan->family_id, $prepayment->financial_account_id);
                $prepayment->update(['status' => 'confirmed', 'confirmed_at' => now()]);
                $this->ledger->post($account, -(float) $prepayment->total_paid, $prepayment->payment_date->toDateString(),
                    'loan_payment', $prepayment, ($prepayment->payment_type === 'settlement' ? 'Tất toán ' : 'Trả trước ').$loan->name);
            }

            if ($loan->outstandingPrincipal() <= 0) {
                $loan->update(['status' => 'settled']);
            }

            return $version->fresh('rows');
        });
    }

    /**
     * Lịch trả nợ từ thông tin HIỆN TẠI của khoản vay (khoản vay có thể đã tất toán một phần trước đó):
     *  - Gốc = dư nợ gốc hiện tại (tracking_principal), không suy từ số tiền vay ban đầu.
     *  - Kỳ tới = kỳ đến hạn đầu tiên sau kỳ đã trả gần nhất (tracking_start_date) và từ ngày tạo khoản vay trên app.
     *  - Số kỳ còn lại = từ kỳ tới đến ngày đáo hạn (không có ngày đáo hạn thì theo tổng số kỳ).
     *  - Số thứ tự kỳ đếm theo tháng từ ngày trả kỳ đầu của hợp đồng (chỉ để hiển thị).
     */
    public function buildRows(Liability $loan, array $customRows = []): array
    {
        if ($loan->repayment_method === 'custom') {
            return $this->customRows($customRows, (float) $loan->tracking_principal);
        }
        $first = CarbonImmutable::parse($loan->first_payment_date);
        $start = CarbonImmutable::parse($loan->tracking_start_date);
        $created = CarbonImmutable::parse($loan->created_at ?? now())->startOfDay();
        $payDay = (int) $loan->payment_day;
        $due = fn (int $i) => $this->calculator->dueDate($first, $i, $payDay);
        // Ngày "kỳ trả gần nhất" ở quá khứ → kỳ đó đã trả; nếu ở tương lai (chưa tới) → kỳ đó vẫn phải trả.
        $paidUpTo = fn (CarbonImmutable $d) => $start->lessThan($created) ? $d->lessThanOrEqualTo($start) : $d->lessThan($start);
        $k = 0;
        while ($k < 1200 && ($due($k)->lessThan($created) || $paidUpTo($due($k)))) {
            $k++;
        }
        $firstDue = $due($k);
        $prev = $k > 0 ? $due($k - 1) : null;
        // Lãi kỳ tới: từ kỳ trước (ngân hàng tính đủ kỳ); khoản vay mới: từ ngày giải ngân.
        $accrual = $prev === null ? $start : ($start->greaterThan($prev) && $start->lessThan($firstDue) ? $start : $prev);
        $periods = $loan->maturity_date
            ? ($loan->maturity_date->year * 12 + $loan->maturity_date->month) - ($firstDue->year * 12 + $firstDue->month) + 1
            : $loan->term_periods - $k;
        if ($periods < 1) {
            throw ValidationException::withMessages(['maturity_date' => 'Ngày đáo hạn phải sau kỳ trả tới ('.$firstDue->format('d/m/Y').').']);
        }

        return $this->calc(fn () => $this->calculator->calculate([
            'principal' => $loan->tracking_principal,
            'annual_rate' => $loan->annual_interest_rate,
            'rate_periods' => $loan->rateSchedule(),
            'method' => $loan->repayment_method,
            'interest_method' => $loan->interest_method,
            'day_count' => $loan->day_count,
            'accrual_start' => $accrual->toDateString(),
            'first_due_date' => $firstDue->toDateString(),
            'payment_day' => $payDay,
            'periods' => $periods,
            'start_period_no' => $k + 1,
            'maturity_date' => $loan->maturity_date?->toDateString(),
            'mode' => 'reduce_payment',
        ]));
    }

    /** Tạo lại toàn bộ lịch theo thông tin khoản vay và áp dụng ngay (chỉ khi chưa ghi nhận thanh toán nào). */
    public function rebuild(Liability $loan, string $reason = 'Cập nhật thông tin khoản vay'): LoanScheduleVersion
    {
        if ($loan->payments()->where('status', 'confirmed')->exists()) {
            throw ValidationException::withMessages(['schedule' => 'Khoản vay đã có thanh toán ghi trên app: hãy dùng "Khớp với ngân hàng" hoặc "Tính toán lại".']);
        }
        if ($loan->repayment_method === 'custom') {
            throw ValidationException::withMessages(['schedule' => 'Lịch tùy chỉnh: hãy nhập lại lịch trả nợ.']);
        }
        $rows = $this->buildRows($loan);

        return DB::transaction(function () use ($loan, $rows, $reason) {
            $current = $loan->appliedVersion()->first();
            $version = $this->storeVersion($loan, $rows, [
                'reason' => $reason,
                'calculation_method' => $loan->repayment_method,
                'effective_date' => $loan->tracking_start_date->toDateString(),
                'input_snapshot' => $this->snapshot($loan),
            ]);
            $loan->versions()->where('status', 'preview')->update(['status' => 'cancelled']);
            $current?->update(['status' => 'superseded']);
            $version->update(['status' => 'applied', 'applied_at' => now()]);

            return $version->fresh('rows');
        });
    }

    /**
     * Khớp khoản vay với ngân hàng chỉ từ: ngày trả kỳ tới, số tiền phải trả kỳ tới (gốc + lãi), ngày đáo hạn.
     *  - Số kỳ còn lại = số tháng từ kỳ tới đến đáo hạn (tính cả hai đầu).
     *  - Kỳ tới là kỳ nào trong lịch: theo tháng của ngày trả kỳ tới (không cần biết số kỳ).
     *  - Dư nợ gốc suy ngược từ số tiền kỳ tới (hoặc dùng số người dùng nhập nếu có).
     * Lịch mới áp dụng ngay. Các kỳ trước chưa ghi nhận được xem như đã trả (khóa, không tạo giao dịch, không trừ tiền).
     */
    public function syncWithBank(Liability $loan, array $data): LoanScheduleVersion
    {
        $current = $loan->appliedVersion()->firstOrFail();
        $rows = $current->rows()->orderBy('period_no')->get();
        $method = $data['repayment_method'] ?? $loan->repayment_method;
        if ($method === 'custom') {
            throw ValidationException::withMessages(['repayment_method' => 'Lịch tùy chỉnh: hãy nhập lịch ngân hàng trực tiếp.']);
        }
        $askedDue = CarbonImmutable::parse($data['next_due_date']);
        $maturity = CarbonImmutable::parse($data['maturity_date']);
        $paymentDay = (int) ($data['payment_day'] ?? $askedDue->day);
        $periods = ($maturity->year * 12 + $maturity->month) - ($askedDue->year * 12 + $askedDue->month) + 1;
        if ($periods < 1) {
            throw ValidationException::withMessages(['maturity_date' => 'Ngày đáo hạn phải từ tháng của kỳ trả tới trở đi.']);
        }

        // Kỳ tới là kỳ số mấy: đếm theo tháng từ ngày trả kỳ đầu của hợp đồng.
        $first = CarbonImmutable::parse($loan->first_payment_date);
        $asked = $askedDue->greaterThanOrEqualTo($first->startOfMonth())
            ? ($askedDue->year * 12 + $askedDue->month) - ($first->year * 12 + $first->month) + 1
            : 1;

        $rateSchedule = $loan->rateSchedule();
        $rate = isset($data['annual_interest_rate'])
            ? (float) $data['annual_interest_rate']
            : $this->calculator->rateFor($askedDue, $rateSchedule, (float) $loan->annual_interest_rate);
        $dayCount = $data['day_count'] ?? $loan->day_count;
        $outstanding = isset($data['outstanding_principal'])
            ? round((float) $data['outstanding_principal'], 0)
            : $this->principalFromPayment((float) $data['next_amount'], $method, $rate, $dayCount, $askedDue, $paymentDay, $periods);
        if ($outstanding <= 0) {
            throw ValidationException::withMessages(['next_amount' => 'Số tiền kỳ tới không đủ để tính dư nợ (nhỏ hơn tiền lãi?).']);
        }

        // Kỳ đã ghi nhận thanh toán trên app được giữ nguyên; lịch mới bắt đầu sau kỳ đã trả cuối cùng.
        $recorded = $rows->whereIn('status', ['paid', 'partial']);
        $next = max($asked, (int) $recorded->max('period_no') + 1);
        $shift = $next - $asked;
        if ($shift > 0) {
            $outstanding = round($outstanding - (float) $rows->whereBetween('period_no', [$asked, $next - 1])->sum('actual_principal'), 0);
        }
        $firstDue = $this->calculator->dueDate($askedDue, $shift, $paymentDay);

        $params = [
            'principal' => $outstanding,
            'annual_rate' => $rate,
            'rate_periods' => $rateSchedule,
            'method' => $method,
            'interest_method' => $data['interest_method'] ?? $loan->interest_method,
            'day_count' => $dayCount,
            'accrual_start' => $this->calculator->dueDate($firstDue, -1, $paymentDay)->toDateString(),
            'first_due_date' => $firstDue->toDateString(),
            'payment_day' => $paymentDay,
            'periods' => max(1, $periods - $shift),
            'maturity_date' => $maturity->toDateString(),
            'mode' => 'reduce_payment',
            'start_period_no' => $next,
        ];
        $newRows = $this->calc(fn () => $this->calculator->calculate($params));

        return DB::transaction(function () use ($loan, $current, $rows, $next, $newRows, $params, $method, $rate, $paymentDay, $outstanding, $periods) {
            // Chỉ giữ các kỳ đã ghi nhận thanh toán trên app; các kỳ trước kỳ tới coi như đã trả, không cần lưu.
            $kept = $rows->where('period_no', '<', $next)->whereIn('status', ['paid', 'partial'])
                ->map(fn (LiabilitySchedule $r) => collect($r->getAttributes())->only(['period_no', 'due_date', 'interest_days',
                    'applied_rate', 'opening_principal', 'planned_principal', 'planned_interest', 'planned_fee', 'planned_total',
                    'prepay_principal', 'prepay_fee', 'actual_principal', 'actual_interest', 'actual_fee', 'paid_date', 'closing_principal', 'status', 'is_manual',
                    'note'])->all())->values()->all();

            // Dư nợ gốc theo ngân hàng đã gồm các lần trả đã ghi trên app → cộng lại để dư nợ trên app khớp ngân hàng.
            $paid = (float) $loan->payments()->where('status', 'confirmed')->sum('principal_paid');
            $loan->update([
                'tracking_principal' => round($outstanding + $paid, 2),
                'tracking_start_date' => $params['accrual_start'],
                'annual_interest_rate' => $rate,
                'repayment_method' => $method,
                'interest_method' => $params['interest_method'],
                'day_count' => $params['day_count'],
                'payment_day' => $paymentDay,
                'term_periods' => $next - 1 + $params['periods'],
                'maturity_date' => $params['maturity_date'],
                'status' => $outstanding > 0 ? 'active' : 'settled',
            ]);

            $version = $this->storeVersion($loan, array_merge($kept, $newRows), [
                'reason' => 'Khớp với ngân hàng: kỳ tới '.$params['first_due_date'].', còn '.$periods.' kỳ, dư nợ '.number_format($outstanding),
                'calculation_method' => $method,
                'effective_date' => now()->toDateString(),
                'input_snapshot' => $params + ['base_version_id' => $current->id, 'repayment_method' => $method,
                    'annual_interest_rate' => $rate, 'day_count' => $params['day_count'], 'interest_method' => $params['interest_method']],
            ]);
            $loan->versions()->where('status', 'preview')->update(['status' => 'cancelled']);
            $current->update(['status' => 'superseded']);
            $version->update(['status' => 'applied', 'applied_at' => now()]);
            $this->relinkPayments($current, $version);

            return $version->fresh('rows');
        });
    }

    /**
     * Suy ngược dư nợ gốc từ số tiền phải trả kỳ tới.
     *  - Gốc đều: P = B/n + B × lãi suất × số ngày/cơ sở  →  B = P / (1/n + lãi kỳ)
     *  - Annuity: P = B × r / (1 − (1+r)^−n), r = lãi năm/12  →  B = P × (1 − (1+r)^−n) / r
     */
    private function principalFromPayment(float $payment, string $method, float $rate, string $dayCount, CarbonImmutable $due, int $paymentDay, int $n): float
    {
        if ($method === 'annuity') {
            $r = $rate / 100 / 12;

            return round($r == 0.0 ? $payment * $n : $payment * (1 - (1 + $r) ** (-$n)) / $r, 0);
        }
        $prev = $this->calculator->dueDate($due, -1, $paymentDay);
        $days = $dayCount === '30_360' ? 30 : max(0, (int) $prev->diffInDays($due));
        $basis = $dayCount === 'actual_365' ? 365 : 360;

        return round($payment / (1 / $n + $rate / 100 * $days / $basis), 0);
    }

    /** Chuyển các lần trả đã gắn với kỳ của lịch cũ sang kỳ cùng số của lịch mới. */
    private function relinkPayments(LoanScheduleVersion $old, LoanScheduleVersion $new): void
    {
        $oldNo = LiabilitySchedule::where('schedule_version_id', $old->id)->pluck('period_no', 'id');
        $newId = LiabilitySchedule::where('schedule_version_id', $new->id)->pluck('id', 'period_no');
        LiabilityPayment::whereIn('liability_schedule_id', $oldNo->keys())->get()
            ->each(function (LiabilityPayment $p) use ($oldNo, $newId) {
                $target = $newId[$oldNo[$p->liability_schedule_id]] ?? null;
                if ($target) {
                    $p->update(['liability_schedule_id' => $target]);
                }
            });
    }

    public function cancelVersion(LoanScheduleVersion $version): LoanScheduleVersion
    {
        if ($version->status !== 'preview') {
            throw ValidationException::withMessages(['version' => 'Chỉ hủy được lịch đang xem trước.']);
        }

        return DB::transaction(function () use ($version) {
            $version->update(['status' => 'cancelled']);
            LiabilityPayment::where('schedule_version_id', $version->id)->where('status', 'draft')
                ->update(['status' => 'cancelled']);

            return $version->fresh();
        });
    }

    /**
     * Xoá một bản trong lịch sử tính toán (không phải bản đang áp dụng).
     * Không xoá được bản là "lịch gốc" của kế hoạch trả trước còn hiệu lực (cần để hủy kế hoạch đó).
     */
    public function deleteVersion(LoanScheduleVersion $version): void
    {
        if ($version->status === 'applied') {
            throw ValidationException::withMessages(['version' => 'Không xoá được lịch đang áp dụng.']);
        }
        $loan = $version->liability;
        $current = $loan->appliedVersion()->first();
        if ($current) {
            $planned = $current->rows()->where('prepay_principal', '>', 0)->whereNotIn('status', ['paid', 'locked'])->pluck('period_no');
            $protected = $loan->versions()->where('version_number', '<=', $current->version_number)
                ->whereIn('status', ['applied', 'superseded'])->get()
                ->filter(fn (LoanScheduleVersion $v) => $planned->contains($v->input_snapshot['prepay_plan']['schedule_period_no'] ?? null))
                ->map(fn (LoanScheduleVersion $v) => $v->input_snapshot['base_version_id'] ?? null);
            if ($protected->contains($version->id)) {
                throw ValidationException::withMessages(['version' => 'Đây là lịch gốc của kế hoạch trả trước đang có: hãy hủy kế hoạch đó trước.']);
            }
        }

        DB::transaction(function () use ($version, $current) {
            $rowIds = LiabilitySchedule::where('schedule_version_id', $version->id)->pluck('period_no', 'id');
            // Thanh toán còn gắn kỳ của bản này → chuyển sang kỳ cùng số của lịch đang áp dụng.
            $currentRows = $current ? LiabilitySchedule::where('schedule_version_id', $current->id)->pluck('id', 'period_no') : collect();
            LiabilityPayment::whereIn('liability_schedule_id', $rowIds->keys())->get()
                ->each(fn (LiabilityPayment $p) => $p->update(['liability_schedule_id' => $currentRows[$rowIds[$p->liability_schedule_id]] ?? null]));
            LiabilityPayment::where('schedule_version_id', $version->id)->where('status', 'draft')->update(['status' => 'cancelled']);
            LiabilityPayment::where('schedule_version_id', $version->id)->update(['schedule_version_id' => null]);
            DB::table('liability_schedule_edits')->whereIn('liability_schedule_id', $rowIds->keys())->delete();
            LiabilitySchedule::where('schedule_version_id', $version->id)->delete();
            $version->delete();
        });
    }

    /**
     * Áp dụng lại một bản cũ vào hiện tại: giữ các kỳ đã thanh toán của lịch đang áp dụng,
     * các kỳ sau lấy theo bản cũ. Tạo bản xem trước mới để so sánh rồi xác nhận áp dụng.
     *
     * @return array{version: LoanScheduleVersion, comparison: array, warnings: array}
     */
    public function restoreVersion(LoanScheduleVersion $version): array
    {
        if (! in_array($version->status, ['superseded', 'cancelled'], true)) {
            throw ValidationException::withMessages(['version' => $version->status === 'applied'
                ? 'Lịch này đang được áp dụng.' : 'Bản xem trước: dùng "Xác nhận áp dụng".']);
        }
        $loan = $version->liability;
        $current = $loan->appliedVersion()->firstOrFail();
        $kept = $current->rows()->get()->filter->isLocked();
        $startNo = ($kept->max('period_no') ?? 0) + 1;
        $restore = $version->rows()->where('period_no', '>=', $startNo)->get();
        if ($restore->isEmpty()) {
            throw ValidationException::withMessages(['version' => 'Bản v'.$version->version_number.' không còn kỳ nào sau kỳ đã thanh toán gần nhất.']);
        }

        $warnings = [];
        $outstanding = $loan->outstandingPrincipal();
        $opening = (float) $restore->first()->opening_principal;
        if (abs($opening - $outstanding) >= 1) {
            $warnings[] = 'Dư nợ đầu kỳ '.$restore->first()->period_no.' của bản v'.$version->version_number.' ('
                .number_format($opening, 0, ',', '.').' đ) khác dư nợ gốc hiện tại ('.number_format($outstanding, 0, ',', '.')
                .' đ). Lịch có thể không khớp thực tế.';
        }

        $new = DB::transaction(function () use ($loan, $version, $current, $kept, $restore) {
            $rows = array_merge(
                $kept->map(fn ($r) => $this->rowAttrs($r))->values()->all(),
                $restore->map(fn ($r) => array_merge($this->rowAttrs($r), [
                    'status' => 'unpaid', 'actual_principal' => 0, 'actual_interest' => 0, 'actual_fee' => 0, 'paid_date' => null,
                ]))->values()->all(),
            );
            $snap = collect($version->input_snapshot ?? [])->except('prepay_plan')->all();
            $new = $this->storeVersion($loan, $rows, [
                'reason' => 'Áp dụng lại lịch v'.$version->version_number,
                'calculation_method' => $version->calculation_method,
                'effective_date' => now()->toDateString(),
                'input_snapshot' => ['base_version_id' => $current->id, 'restored_from' => $version->id] + $snap,
            ]);
            $new->update(['is_bank_official' => $version->is_bank_official]);

            return $new;
        });

        return ['version' => $new->load('rows'), 'comparison' => $this->compare($current, $new), 'warnings' => $warnings];
    }

    /** Chỉnh sửa thủ công một kỳ chưa thanh toán của lịch đang áp dụng (có lưu lịch sử). */
    public function editRow(LiabilitySchedule $row, array $data): LiabilitySchedule
    {
        if ($row->version->status !== 'applied' || $row->isLocked()) {
            throw ValidationException::withMessages(['row' => 'Chỉ sửa được kỳ chưa thanh toán của lịch đang áp dụng.']);
        }
        $amountChanged = collect(['planned_principal', 'planned_interest', 'planned_fee'])
            ->contains(fn ($f) => array_key_exists($f, $data) && (float) $data[$f] !== (float) $row->$f);
        if ($amountChanged && empty($data['reason'])) {
            throw ValidationException::withMessages(['reason' => 'Vui lòng nhập lý do khi thay đổi số tiền.']);
        }

        return DB::transaction(function () use ($row, $data) {
            $fields = ['due_date', 'planned_principal', 'planned_interest', 'planned_fee', 'note'];
            $before = collect($row->only($fields))->map(fn ($v) => $v instanceof \DateTimeInterface ? $v->format('Y-m-d') : $v)->all();

            $row->fill(array_intersect_key($data, array_flip($fields)));
            $row->planned_total = round((float) $row->planned_principal + (float) $row->planned_interest + (float) $row->planned_fee, 2);
            $row->is_manual = true;
            $row->save();

            // Cập nhật dư nợ đầu/cuối kỳ cho các kỳ từ kỳ này trở đi.
            $opening = (float) $row->opening_principal;
            foreach ($row->version->rows()->where('period_no', '>=', $row->period_no)->get() as $r) {
                $r->opening_principal = $opening;
                $r->closing_principal = round($opening - (float) $r->planned_principal, 2);
                $r->save();
                $opening = (float) $r->closing_principal;
            }

            LiabilityScheduleEdit::create([
                'liability_schedule_id' => $row->id,
                'before' => $before,
                'after' => collect($row->fresh()->only($fields))->map(fn ($v) => $v instanceof \DateTimeInterface ? $v->format('Y-m-d') : $v)->all(),
                'reason' => $data['reason'] ?? null,
            ]);

            return $row->fresh();
        });
    }

    /**
     * Kế hoạch trả nợ trước hạn ở một kỳ: kỳ đó trả gốc + lãi của tháng + gốc trả thêm (+ phí trả trước),
     * các kỳ sau tính lại từ dư nợ mới (giảm tiền hàng tháng hoặc rút ngắn kỳ hạn).
     * Tạo lịch xem trước; áp dụng xong thì kế hoạch các tháng phản ánh lịch mới. Tiền chỉ bị trừ khi tích "Đã thanh toán".
     */
    public function planPrepay(Liability $loan, LiabilitySchedule $row, array $data): array
    {
        $current = $loan->appliedVersion()->firstOrFail();
        if ($row->schedule_version_id !== $current->id || $row->isLocked()) {
            throw ValidationException::withMessages(['schedule' => 'Chỉ lập kế hoạch trả trước cho kỳ chưa thanh toán của lịch đang áp dụng.']);
        }
        if ((float) $row->prepay_principal > 0) {
            throw ValidationException::withMessages(['schedule' => 'Kỳ này đã có kế hoạch trả trước. Hãy hủy kế hoạch cũ trước.']);
        }
        if ($loan->repayment_method === 'custom') {
            throw ValidationException::withMessages(['schedule' => 'Lịch tùy chỉnh không tự tính lại được: hãy nhập lại lịch trả nợ.']);
        }
        $rows = $current->rows()->get();
        $later = $rows->where('period_no', '>', $row->period_no)->values();
        if ($later->contains(fn (LiabilitySchedule $r) => $r->isLocked())) {
            throw ValidationException::withMessages(['schedule' => 'Có kỳ sau đã thanh toán, không lập kế hoạch trả trước cho kỳ này được.']);
        }
        if ($later->contains(fn (LiabilitySchedule $r) => (float) $r->prepay_principal > 0)) {
            throw ValidationException::withMessages(['schedule' => 'Kỳ sau đã có kế hoạch trả trước. Hãy hủy kế hoạch đó trước.']);
        }
        $extra = round((float) $data['extra_principal'], 2);
        $maxExtra = (float) $row->closing_principal;
        if ($extra <= 0 || $extra > $maxExtra + 0.001) {
            throw ValidationException::withMessages(['extra_principal' => 'Số trả thêm phải lớn hơn 0 và không vượt dư nợ sau kỳ ('.number_format($maxExtra).').']);
        }
        $fee = isset($data['fee_amount'])
            ? round((float) $data['fee_amount'], 2)
            : round($extra * (float) $loan->prepayment_fee_rate / 100, 0);
        $mode = $data['mode'] ?? 'reduce_payment';

        $target = $this->rowAttrs($row);
        $target['planned_principal'] = round((float) $row->planned_principal + $extra, 2);
        $target['planned_fee'] = round((float) $row->planned_fee + $fee, 2);
        $target['planned_total'] = round($target['planned_principal'] + (float) $row->planned_interest + $target['planned_fee'], 2);
        $target['closing_principal'] = round((float) $row->closing_principal - $extra, 2);
        $target['prepay_principal'] = $extra;
        $target['prepay_fee'] = $fee;

        $params = ['mode' => $mode];
        $newRows = [];
        if ($target['closing_principal'] > 0.001) {
            $next = $later->first();
            $params = [
                'principal' => $target['closing_principal'],
                'annual_rate' => (float) $loan->annual_interest_rate,
                'rate_periods' => $loan->rateSchedule(),
                'method' => $loan->repayment_method,
                'interest_method' => $loan->interest_method,
                'day_count' => $loan->day_count,
                'accrual_start' => $row->due_date->toDateString(),
                'first_due_date' => $next?->due_date?->toDateString()
                    ?? $this->calculator->dueDate($row->due_date->toImmutable(), 1, $loan->payment_day)->toDateString(),
                'payment_day' => $loan->payment_day,
                'mode' => $mode,
                'start_period_no' => $row->period_no + 1,
            ];
            if ($mode === 'reduce_payment') {
                $params['periods'] = max(1, $later->count());
                $params['maturity_date'] = $loan->maturity_date?->toDateString() ?? $later->last()?->due_date?->toDateString();
            } else {
                $params['fixed_amount'] = (float) ($loan->repayment_method === 'annuity' ? $next?->planned_total : $next?->planned_principal)
                    ?: (float) $row->planned_principal;
            }
            $newRows = $this->calc(fn () => $this->calculator->calculate($params));
        }

        $plan = [
            'period_no' => $row->period_no,
            'due_date' => $row->due_date->toDateString(),
            'regular_principal' => (float) $row->planned_principal,
            'interest' => (float) $row->planned_interest,
            'extra_principal' => $extra,
            'fee' => $fee,
            'total' => $target['planned_total'],
            'mode' => $mode,
        ];

        $version = DB::transaction(function () use ($loan, $rows, $row, $target, $newRows, $params, $current, $plan) {
            $before = $rows->where('period_no', '<', $row->period_no)->map(fn ($r) => $this->rowAttrs($r))->values()->all();

            return $this->storeVersion($loan, array_merge($before, [$target], $newRows), [
                'reason' => 'Kế hoạch trả trước kỳ '.$row->period_no.': trả thêm '.number_format($plan['extra_principal']),
                'calculation_method' => $loan->repayment_method,
                'effective_date' => $plan['due_date'],
                'input_snapshot' => collect($params)->except(['maturity_date'])->all() + [
                    'base_version_id' => $current->id,
                    'repayment_method' => $loan->repayment_method,
                    'prepay_plan' => $plan + ['schedule_period_no' => $row->period_no],
                ],
            ]);
        });

        return [
            'version' => $version->load('rows'),
            'comparison' => $this->compare($current, $version),
            'warnings' => [],
            'prepay_plan' => $plan,
        ];
    }

    /**
     * Hủy kế hoạch trả trước của một kỳ (chưa thanh toán): kỳ đó và các kỳ sau trở lại như lịch trước khi lập kế hoạch.
     * Áp dụng ngay, lưu thành phiên bản mới.
     */
    public function cancelPrepayPlan(Liability $loan, LiabilitySchedule $row): LoanScheduleVersion
    {
        $current = $loan->appliedVersion()->firstOrFail();
        if ($row->schedule_version_id !== $current->id || (float) $row->prepay_principal <= 0) {
            throw ValidationException::withMessages(['schedule' => 'Kỳ này không có kế hoạch trả trước.']);
        }
        if ($row->isLocked()) {
            throw ValidationException::withMessages(['schedule' => 'Kỳ đã thanh toán: hãy bỏ đánh dấu thanh toán trước.']);
        }
        $rows = $current->rows()->get();
        $later = $rows->where('period_no', '>', $row->period_no);
        if ($later->contains(fn (LiabilitySchedule $r) => $r->isLocked() || (float) $r->prepay_principal > 0)) {
            throw ValidationException::withMessages(['schedule' => 'Các kỳ sau đã thanh toán hoặc có kế hoạch trả trước khác: hãy hủy kế hoạch kỳ sau trước.']);
        }
        // Lịch gốc: phiên bản trước khi lập kế hoạch cho kỳ này.
        $planVersion = $loan->versions()->where('version_number', '<=', $current->version_number)
            ->whereIn('status', ['applied', 'superseded'])->orderByDesc('version_number')->get()
            ->first(fn (LoanScheduleVersion $v) => ($v->input_snapshot['prepay_plan']['schedule_period_no'] ?? null) === $row->period_no);
        $baseId = $planVersion?->input_snapshot['base_version_id'] ?? null;
        $base = $baseId ? LoanScheduleVersion::find($baseId) : null;
        if (! $base) {
            throw ValidationException::withMessages(['schedule' => 'Không tìm thấy lịch trước khi lập kế hoạch. Hãy dùng "Tính toán lại" ở màn khoản vay.']);
        }
        $restore = $base->rows()->where('period_no', '>=', $row->period_no)->get();

        return DB::transaction(function () use ($loan, $current, $rows, $row, $restore) {
            $before = $rows->where('period_no', '<', $row->period_no)->map(fn ($r) => $this->rowAttrs($r))->values()->all();
            $after = $restore->map(fn ($r) => array_merge($this->rowAttrs($r), [
                'status' => 'unpaid', 'actual_principal' => 0, 'actual_interest' => 0, 'actual_fee' => 0, 'paid_date' => null,
                'prepay_principal' => 0, 'prepay_fee' => 0,
            ]))->values()->all();

            $version = $this->storeVersion($loan, array_merge($before, $after), [
                'reason' => 'Hủy kế hoạch trả trước kỳ '.$row->period_no,
                'calculation_method' => $loan->repayment_method,
                'effective_date' => now()->toDateString(),
                'input_snapshot' => ['base_version_id' => $current->id, 'repayment_method' => $loan->repayment_method],
            ]);
            $current->update(['status' => 'superseded']);
            $version->update(['status' => 'applied', 'applied_at' => now()]);
            $this->relinkPayments($current, $version);

            return $version->fresh('rows');
        });
    }

    // ---------------------------------------------------------------------

    /** Các trường của một kỳ để sao chép sang phiên bản lịch mới. */
    private function rowAttrs(LiabilitySchedule $r): array
    {
        return collect($r->getAttributes())->only(['period_no', 'due_date', 'interest_days', 'applied_rate', 'opening_principal',
            'planned_principal', 'planned_interest', 'planned_fee', 'planned_total', 'prepay_principal', 'prepay_fee',
            'actual_principal', 'actual_interest', 'actual_fee', 'paid_date', 'closing_principal', 'status', 'is_manual', 'note'])->all();
    }

    private function storeVersion(Liability $loan, array $rows, array $attrs): LoanScheduleVersion
    {
        $number = (int) $loan->versions()->max('version_number') + 1;
        $future = array_filter($rows, fn ($r) => ! in_array($r['status'] ?? 'unpaid', ['paid', 'locked', 'partial'], true));

        $version = $loan->versions()->create($attrs + [
            'version_number' => $number,
            'status' => 'preview',
            'total_remaining_interest' => round(array_sum(array_column($future, 'planned_interest')), 2),
            'projected_end_date' => $rows ? end($rows)['due_date'] : null,
        ]);

        foreach ($rows as $r) {
            $version->rows()->create($r + ['liability_id' => $loan->id]);
        }

        return $version;
    }

    private function compare(LoanScheduleVersion $old, LoanScheduleVersion $new, ?LiabilityPayment $prepayment = null): array
    {
        $summ = function (LoanScheduleVersion $v) {
            $future = $v->rows()->whereNotIn('status', ['paid', 'locked', 'partial'])->get();

            return [
                'outstanding_principal' => (float) ($future->first()?->opening_principal ?? 0),
                // Kỳ có trả trước không phải số trả hàng tháng thông thường.
                'monthly_payment' => (float) ($future->first(fn ($r) => (float) $r->prepay_principal <= 0)?->planned_total ?? 0),
                'total_remaining_interest' => round((float) $future->sum('planned_interest'), 2),
                'remaining_periods' => $future->count(),
                'end_date' => $v->rows()->max('due_date'),
            ];
        };
        $a = $summ($old);
        $b = $summ($new);

        return [
            'current' => $a + ['prepayment_fee' => 0],
            'new' => $b + ['prepayment_fee' => (float) ($prepayment?->fee_paid ?? 0)],
            'interest_saved' => round($a['total_remaining_interest'] - $b['total_remaining_interest'], 2),
            'periods_reduced' => $a['remaining_periods'] - $b['remaining_periods'],
            'payment_reduced' => round($a['monthly_payment'] - $b['monthly_payment'], 2),
            'assumption' => 'Số liệu ước tính theo lãi suất và quy tắc tính ngày đã cấu hình; số thực tế theo xác nhận của ngân hàng.',
        ];
    }

    private function customRows(array $rows, float $principal, int $startNo = 1): array
    {
        if (empty($rows)) {
            throw ValidationException::withMessages(['custom_rows' => 'Vui lòng nhập ít nhất một kỳ trả nợ.']);
        }
        usort($rows, fn ($a, $b) => strcmp($a['due_date'], $b['due_date']));
        $balance = round($principal, 2);
        $out = [];
        foreach (array_values($rows) as $i => $r) {
            $p = round((float) $r['planned_principal'], 2);
            $int = round((float) ($r['planned_interest'] ?? 0), 2);
            $fee = round((float) ($r['planned_fee'] ?? 0), 2);
            $out[] = [
                'period_no' => $startNo + $i,
                'due_date' => $r['due_date'],
                'interest_days' => null,
                'opening_principal' => $balance,
                'planned_principal' => $p,
                'planned_interest' => $int,
                'planned_fee' => $fee,
                'planned_total' => round($p + $int + $fee, 2),
                'closing_principal' => round($balance - $p, 2),
                'is_manual' => true,
            ];
            $balance = round($balance - $p, 2);
        }
        if (abs($balance) > 1) {
            throw ValidationException::withMessages(['custom_rows' => 'Tổng gốc các kỳ ('.number_format($principal - $balance).') phải bằng dư nợ gốc ('.number_format($principal).').']);
        }

        return $out;
    }

    private function snapshot(Liability $loan): array
    {
        return $loan->only([
            'tracking_principal', 'annual_interest_rate', 'interest_type', 'day_count', 'interest_method', 'repayment_method',
            'payment_day', 'term_periods',
        ]) + [
            'first_payment_date' => $loan->first_payment_date->toDateString(),
            'tracking_start_date' => $loan->tracking_start_date->toDateString(),
            'rate_periods' => $loan->rateSchedule(),
        ];
    }

    private function appliedRows(Liability $loan)
    {
        $version = $loan->appliedVersion()->firstOrFail();

        return LiabilitySchedule::where('schedule_version_id', $version->id);
    }

    private function account(Family|int $family, $id, string $field = 'financial_account_id'): FinancialAccount
    {
        $familyId = $family instanceof Family ? $family->id : $family;
        $account = FinancialAccount::where('family_id', $familyId)->find($id);
        if (! $account) {
            throw ValidationException::withMessages([$field => 'Tài khoản tiền không hợp lệ.']);
        }

        return $account;
    }

    private function calc(callable $fn): array
    {
        try {
            return $fn();
        } catch (InvalidArgumentException $e) {
            throw ValidationException::withMessages(['schedule' => $e->getMessage()]);
        }
    }
}
