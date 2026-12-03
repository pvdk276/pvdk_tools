<?php

namespace App\Services\Finance;

use Carbon\CarbonImmutable;
use InvalidArgumentException;

/**
 * Bộ máy tính lịch trả nợ dự kiến. Thuần tính toán, không truy cập DB.
 *
 * Tham số:
 *  - principal         Dư nợ gốc tại thời điểm bắt đầu lịch
 *  - annual_rate       Lãi suất cơ sở %/năm (dùng khi chưa có mức lãi theo tháng)
 *  - rate_periods      Lãi suất theo tháng: [['from' => 'Y-m-d', 'rate' => %/năm], ...]. Mức lãi áp dụng cho
 *                      kỳ có ngày đến hạn >= from (lấy mức có from gần nhất). Không có thì dùng annual_rate.
 *  - method            equal_principal (gốc đều) | annuity (tổng gốc+lãi đều, tính lại khi lãi suất đổi)
 *  - interest_method   reducing_balance (lãi trên dư nợ giảm dần) | flat (lãi trên dư nợ ban đầu của lịch)
 *  - day_count         actual_365 | actual_360 | 30_360
 *  - accrual_start     Ngày bắt đầu tính lãi cho kỳ đầu tiên
 *  - first_due_date    Ngày đến hạn kỳ đầu tiên
 *  - payment_day       Ngày thanh toán hàng tháng
 *  - mode              reduce_payment (giữ số kỳ, tính lại số tiền) | reduce_term (giữ số tiền, rút ngắn số kỳ)
 *  - periods           Số kỳ (bắt buộc với reduce_payment)
 *  - fixed_amount      reduce_term: số tiền trả mỗi kỳ (annuity) hoặc gốc mỗi kỳ (equal_principal)
 *  - start_period_no   Số thứ tự kỳ đầu tiên (mặc định 1)
 *  - maturity_date     Ngày đáo hạn: kỳ cuối (reduce_payment) đến hạn đúng ngày này nếu cùng tháng
 *  - precision         Số chữ số thập phân khi làm tròn (VND = 0)
 */
class LoanScheduleCalculator
{
    private const MAX_PERIODS = 1200;

    public function calculate(array $p): array
    {
        $balance = round((float) $p['principal'], 2);
        $flatBase = $balance;
        $precision = $p['precision'] ?? 0;
        $method = $p['method'];
        $interestMethod = $p['interest_method'] ?? 'reducing_balance';
        $mode = $p['mode'] ?? 'reduce_payment';
        $dayCount = $p['day_count'] ?? 'actual_365';
        $baseRate = (float) $p['annual_rate'];
        $rates = $this->normalizeRates($p['rate_periods'] ?? []);
        $firstDue = CarbonImmutable::parse($p['first_due_date']);
        $paymentDay = (int) ($p['payment_day'] ?? $firstDue->day);
        $prev = CarbonImmutable::parse($p['accrual_start']);
        $periodNo = (int) ($p['start_period_no'] ?? 1);
        $maturity = ! empty($p['maturity_date']) ? CarbonImmutable::parse($p['maturity_date']) : null;

        if (! in_array($method, ['equal_principal', 'annuity'], true)) {
            throw new InvalidArgumentException('Phương thức không hỗ trợ tính tự động.');
        }
        if (! in_array($interestMethod, ['reducing_balance', 'flat'], true)) {
            throw new InvalidArgumentException('Phương pháp tính lãi không hợp lệ.');
        }
        if ($interestMethod === 'flat' && $method === 'annuity') {
            throw new InvalidArgumentException('Lãi tính trên dư nợ ban đầu chỉ dùng với phương thức gốc đều.');
        }
        if ($balance <= 0) {
            return [];
        }

        if ($mode === 'reduce_payment') {
            $n = (int) $p['periods'];
            if ($n < 1) {
                throw new InvalidArgumentException('Số kỳ còn lại phải lớn hơn 0.');
            }
            $fixed = $method === 'annuity' ? null : round($balance / $n, $precision); // annuity: tính theo lãi từng kỳ
        } else {
            $fixed = round((float) ($p['fixed_amount'] ?? 0), $precision);
            if ($fixed <= 0) {
                throw new InvalidArgumentException('Số tiền trả mỗi kỳ phải lớn hơn 0.');
            }
            $n = self::MAX_PERIODS;
        }

        $rows = [];
        $annuityRate = null; // lãi suất đang dùng để tính khoản trả annuity
        for ($i = 0; $i < $n && $balance > 0; $i++) {
            $due = $this->dueDate($firstDue, $i, $paymentDay);
            if ($maturity && $mode === 'reduce_payment' && $i === $n - 1 && $due->format('Y-m') === $maturity->format('Y-m')) {
                $due = $maturity; // kỳ cuối: đúng ngày đáo hạn, lãi tính đến ngày này
            }
            $rate = $this->rateFor($due, $rates, $baseRate);
            $days = $dayCount === '30_360' ? 30 : max(0, (int) $prev->diffInDays($due));
            $basis = $dayCount === 'actual_365' ? 365 : 360;
            $interestBase = $interestMethod === 'flat' ? $flatBase : $balance;
            $interest = round($interestBase * $rate / 100 * $days / $basis, $precision);

            if ($method === 'annuity' && $mode === 'reduce_payment' && $annuityRate !== $rate) {
                // Lãi suất thay đổi: tính lại khoản trả đều theo dư nợ và số kỳ còn lại.
                $fixed = $this->annuityPayment($balance, $rate / 100 / 12, $n - $i, $precision);
                $annuityRate = $rate;
            }

            $principal = $method === 'annuity' ? $fixed - $interest : $fixed;
            if ($method === 'annuity' && $principal <= 0) {
                throw new InvalidArgumentException('Số tiền trả mỗi kỳ không đủ trả lãi.');
            }
            $isLast = ($mode === 'reduce_payment' && $i === $n - 1) || $principal >= $balance;
            if ($isLast) {
                $principal = $balance; // kỳ cuối: điều chỉnh để tổng gốc không vượt dư nợ
            }
            $principal = round(max(0, $principal), 2);
            $closing = round($balance - $principal, 2);

            $rows[] = [
                'period_no' => $periodNo + $i,
                'due_date' => $due->toDateString(),
                'interest_days' => $days,
                'applied_rate' => $rate,
                'opening_principal' => $balance,
                'planned_principal' => $principal,
                'planned_interest' => $interest,
                'planned_fee' => 0,
                'planned_total' => round($principal + $interest, 2),
                'closing_principal' => $closing,
            ];

            $balance = $closing;
            $prev = $due;
        }

        if ($balance > 0) {
            throw new InvalidArgumentException('Không thể trả hết nợ trong giới hạn số kỳ.');
        }

        return $rows;
    }

    /** Lãi suất áp dụng cho kỳ có ngày đến hạn $due. */
    public function rateFor(CarbonImmutable $due, array $rates, float $baseRate): float
    {
        $rate = $baseRate;
        foreach ($rates as $r) {
            if ($r['from'] <= $due->toDateString()) {
                $rate = $r['rate'];
            } else {
                break;
            }
        }

        return $rate;
    }

    public function annuityPayment(float $principal, float $periodRate, int $n, int $precision = 0): float
    {
        if ($periodRate == 0.0) {
            return round($principal / $n, $precision);
        }

        return round($principal * $periodRate / (1 - (1 + $periodRate) ** (-$n)), $precision);
    }

    public function dueDate(CarbonImmutable $firstDue, int $offset, int $paymentDay): CarbonImmutable
    {
        $month = $firstDue->startOfMonth()->addMonths($offset);

        return $month->day(min($paymentDay, $month->daysInMonth));
    }

    private function normalizeRates(array $rates): array
    {
        $out = array_map(fn ($r) => [
            'from' => CarbonImmutable::parse($r['from'] ?? $r['effective_from'])->toDateString(),
            'rate' => (float) ($r['rate'] ?? $r['annual_rate']),
        ], $rates);
        usort($out, fn ($a, $b) => strcmp($a['from'], $b['from']));

        return $out;
    }
}
