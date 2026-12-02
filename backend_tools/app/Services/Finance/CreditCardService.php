<?php

namespace App\Services\Finance;

use App\Models\Finance\CreditCard;
use App\Models\Finance\CreditCardEntry;
use App\Models\Finance\CreditCardPayment;
use App\Models\Finance\CreditCardStatement;
use App\Models\Finance\FinancialAccount;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

class CreditCardService
{
    public function __construct(private LedgerService $ledger) {}

    /**
     * Tạo sao kê tự động cho kỳ có ngày chốt = $statementDate, gom các biến động
     * (không tính thanh toán) chưa thuộc sao kê nào và có ngày <= ngày chốt.
     * Giao dịch sau ngày chốt sẽ thuộc kỳ tiếp theo.
     */
    public function generateStatement(CreditCard $card, string $statementDate, ?float $minimumDue = null): CreditCardStatement
    {
        $close = $card->statementDateFor(CarbonImmutable::parse($statementDate));
        if (! $close->isSameDay(CarbonImmutable::parse($statementDate))) {
            throw ValidationException::withMessages([
                'statement_date' => "Ngày chốt của thẻ trong tháng này là {$close->format('d/m/Y')}.",
            ]);
        }
        if ($card->statements()->whereDate('statement_date', $close)->exists()) {
            throw ValidationException::withMessages(['statement_date' => 'Sao kê kỳ này đã tồn tại.']);
        }

        return DB::transaction(function () use ($card, $close, $minimumDue) {
            $start = $card->previousStatementDate($close)->addDay();
            $entries = $card->entries()
                ->whereNull('voided_at')
                ->whereNull('credit_card_statement_id')
                ->where('entry_type', '!=', 'payment')
                ->whereDate('entry_date', '<=', $close);

            $amount = round((float) (clone $entries)->sum('amount'), 2);

            $statement = $card->statements()->create([
                'family_id' => $card->family_id,
                'period_start' => $start->toDateString(),
                'period_end' => $close->toDateString(),
                'statement_date' => $close->toDateString(),
                'due_date' => $card->dueDateFor($close)->toDateString(),
                'statement_amount' => max(0, $amount),
                'minimum_due' => $minimumDue,
                'source' => 'generated',
            ]);

            $entries->update(['credit_card_statement_id' => $statement->id]);

            return $statement;
        });
    }

    /** Nhập sao kê thủ công theo số liệu ngân hàng. */
    public function createManualStatement(CreditCard $card, array $data): CreditCardStatement
    {
        $close = CarbonImmutable::parse($data['statement_date']);

        return $card->statements()->create([
            'family_id' => $card->family_id,
            'period_start' => $data['period_start'] ?? $card->previousStatementDate($close)->addDay()->toDateString(),
            'period_end' => $data['period_end'] ?? $close->toDateString(),
            'statement_date' => $close->toDateString(),
            'due_date' => $data['due_date'] ?? $card->dueDateFor($close)->toDateString(),
            'statement_amount' => $data['statement_amount'],
            'minimum_due' => $data['minimum_due'] ?? null,
            'source' => 'manual',
        ]);
    }

    /**
     * Thanh toán thẻ: tài khoản tiền giảm, dư nợ thẻ giảm. KHÔNG tạo chi tiêu mới.
     * Phân bổ vào sao kê được chọn trước, phần dư phân bổ vào các sao kê chưa trả cũ nhất.
     */
    public function pay(CreditCard $card, array $data): CreditCardPayment
    {
        $account = FinancialAccount::where('family_id', $card->family_id)->find($data['financial_account_id']);
        if (! $account) {
            throw ValidationException::withMessages(['financial_account_id' => 'Tài khoản tiền không hợp lệ.']);
        }

        return DB::transaction(function () use ($card, $account, $data) {
            $amount = round((float) $data['amount'], 2);

            $payment = $card->payments()->create([
                'family_id' => $card->family_id,
                'financial_account_id' => $account->id,
                'payment_date' => $data['payment_date'],
                'amount' => $amount,
                'note' => $data['note'] ?? null,
            ]);

            CreditCardEntry::create([
                'family_id' => $card->family_id,
                'credit_card_id' => $card->id,
                'credit_card_payment_id' => $payment->id,
                'entry_date' => $data['payment_date'],
                'entry_type' => 'payment',
                'amount' => -$amount,
                'description' => 'Thanh toán thẻ',
            ]);

            $this->ledger->post($account, -$amount, $data['payment_date'], 'card_payment', $payment,
                "Thanh toán thẻ {$card->card_name}");

            $this->allocate($card, $payment, $amount, $data['credit_card_statement_id'] ?? null);

            return $payment->fresh('allocations');
        });
    }

    public function cancelPayment(CreditCardPayment $payment): CreditCardPayment
    {
        if ($payment->status === 'cancelled') {
            return $payment;
        }

        return DB::transaction(function () use ($payment) {
            $this->ledger->voidFor($payment);
            CreditCardEntry::where('credit_card_payment_id', $payment->id)->update(['voided_at' => now()]);
            foreach ($payment->allocations as $allocation) {
                $allocation->statement()->decrement('paid_amount', $allocation->amount);
            }
            $payment->allocations()->delete();
            $payment->update(['status' => 'cancelled', 'cancelled_at' => now()]);

            return $payment->fresh();
        });
    }

    private function allocate(CreditCard $card, CreditCardPayment $payment, float $amount, $preferredStatementId): void
    {
        $statements = $card->statements()
            ->whereColumn('paid_amount', '<', 'statement_amount')
            ->orderBy('statement_date')
            ->lockForUpdate()
            ->get();

        if ($preferredStatementId) {
            $preferred = $statements->firstWhere('id', (int) $preferredStatementId);
            if (! $preferred && ! $card->statements()->whereKey($preferredStatementId)->exists()) {
                throw ValidationException::withMessages(['credit_card_statement_id' => 'Sao kê không thuộc thẻ này.']);
            }
            if ($preferred) {
                $statements = $statements->reject(fn ($s) => $s->id === $preferred->id)->prepend($preferred);
            }
        }

        $left = $amount;
        foreach ($statements as $statement) {
            if ($left <= 0) {
                break;
            }
            $portion = min($left, (float) $statement->remaining_amount);
            if ($portion <= 0) {
                continue;
            }
            $payment->allocations()->create(['credit_card_statement_id' => $statement->id, 'amount' => $portion]);
            $statement->increment('paid_amount', $portion);
            $left = round($left - $portion, 2);
        }
        // Phần dư (nếu có) là trả trước cho kỳ chưa chốt — vẫn đã giảm dư nợ thẻ qua entry payment.
    }
}
