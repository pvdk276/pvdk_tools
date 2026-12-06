<?php

namespace App\Services\Finance;

use App\Models\Finance\CreditCard;
use App\Models\Finance\CreditCardPayment;
use App\Models\Finance\Family;
use App\Models\Finance\FinancialAccount;
use App\Models\Finance\Transaction;
use App\Models\User;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

/**
 * Chuyển tiền = cặp giao dịch liên kết (transfer_pair_id trỏ chéo):
 *  - bên chuyển: khoản chi "Chuyển tiền" của người chuyển, từ tài khoản nguồn (đã thanh toán);
 *  - bên nhận: khoản thu "Chuyển tiền" của người nhận, vào tài khoản đích hoặc thẻ tín dụng.
 * Chuyển cho chính mình (ví → ngân hàng, trả thẻ…) cũng ghi cả chi và thu nên Thu − Chi không đổi.
 * Tiền đi: tài khoản → tài khoản: bút toán transfer_out / transfer_in;
 * tài khoản → thẻ: một lần thanh toán thẻ (trừ tài khoản, giảm dư nợ, phân bổ sao kê).
 * Sửa / hủy / đổi số tiền ở một bên áp dụng cho cả hai.
 */
class TransferService
{
    public function __construct(
        private TransactionService $transactions,
        private LedgerService $ledger,
        private CreditCardService $cards,
    ) {}

    /**
     * @param  array{transaction_date:string, amount:float, financial_account_id:int, to_account_id?:?int,
     *   to_credit_card_id?:?int, performed_by?:?int, receiver_id?:?int, description?:?string, note?:?string,
     *   details?:?array, reference_no?:?string, recurring_expense_id?:?int, recurring_period?:?string}  $data
     * @return Transaction bên chuyển (khoản chi)
     */
    public function create(Family $family, array $data): Transaction
    {
        $v = $this->validated($family, $data);

        return DB::transaction(function () use ($family, $v, $data) {
            // Chuyển tiền cố định: cả hai bên gắn khoản cố định (bên chi = kế hoạch chi của người chuyển,
            // bên thu = kế hoạch thu của người nhận).
            $link = [
                'recurring_expense_id' => $data['recurring_expense_id'] ?? null,
                'recurring_period' => $data['recurring_period'] ?? null,
            ];
            $out = $family->transactions()->create($this->outFields($family, $v) + $link);
            $in = $family->transactions()->create($this->inFields($family, $v) + $link + ['transfer_pair_id' => $out->id]);
            $out->update(['transfer_pair_id' => $in->id]);
            $this->post($out, $in);

            return $this->fresh($out);
        });
    }

    /** Sửa chuyển tiền (từ một trong hai bên): hoàn tiền cũ, cập nhật cả hai, ghi lại. */
    public function update(Transaction $any, array $data): Transaction
    {
        [$out, $in] = $this->pairOf($any);
        $family = Family::findOrFail($out->family_id);
        $current = [
            'transaction_date' => $out->transaction_date->toDateString(),
            'amount' => (float) $out->amount,
            'financial_account_id' => $out->financial_account_id,
            'to_account_id' => $in->financial_account_id,
            'to_credit_card_id' => $in->credit_card_id,
            'performed_by' => $out->performed_by,
            'receiver_id' => $in->performed_by,
            'description' => $out->description,
            'note' => $out->note,
            'details' => $out->details,
            'reference_no' => $out->reference_no,
        ];
        // Đổi nơi nhận: gửi một trong hai → bỏ cái kia.
        if (! empty($data['to_credit_card_id'])) {
            $data['to_account_id'] = null;
        } elseif (! empty($data['to_account_id'])) {
            $data['to_credit_card_id'] = null;
        }
        // Mô tả để trống → tự sinh lại theo người / nơi nhận mới.
        $merged = array_merge($current, array_intersect_key($data, $current));
        $v = $this->validated($family, $merged);

        return DB::transaction(function () use ($family, $out, $in, $v) {
            $this->unpost($out, $in);
            $out->update($this->outFields($family, $v));
            $in->update($this->inFields($family, $v) + ['credit_card_payment_id' => null]);
            $this->post($out->fresh(), $in->fresh());

            return $this->fresh($out);
        });
    }

    /** Hủy cả hai bên: hoàn tài khoản / thanh toán thẻ. */
    public function cancel(Transaction $any, ?string $reason = null): Transaction
    {
        [$out, $in] = $this->pairOf($any);
        if ($out->status === 'cancelled') {
            return $any;
        }

        return DB::transaction(function () use ($out, $in, $reason, $any) {
            $this->unpost($out, $in);
            foreach ([$out, $in] as $t) {
                $t->update(['status' => 'cancelled', 'cancelled_at' => now(), 'cancel_reason' => $reason]);
            }

            return $any->fresh();
        });
    }

    /** @return array{0: Transaction, 1: Transaction} [bên chuyển (chi), bên nhận (thu)] */
    public function pairOf(Transaction $tx): array
    {
        $other = $tx->pair()->first();
        if (! $other) {
            throw ValidationException::withMessages(['transfer_pair_id' => 'Không tìm thấy giao dịch còn lại của lần chuyển tiền.']);
        }

        return $tx->kind === 'expense' ? [$tx, $other] : [$other, $tx];
    }

    private function validated(Family $family, array $d): array
    {
        $sender = $this->transactions->assertMember($family, $d['performed_by'] ?? null) ?? (int) auth()->id();
        $receiver = $this->transactions->assertMember($family, $d['receiver_id'] ?? null) ?? $sender;
        $from = FinancialAccount::where('family_id', $family->id)->find($d['financial_account_id'] ?? null);
        if (! $from) {
            throw ValidationException::withMessages(['financial_account_id' => 'Chọn tài khoản chuyển đi hợp lệ.']);
        }
        $to = ! empty($d['to_account_id']) ? FinancialAccount::where('family_id', $family->id)->find($d['to_account_id']) : null;
        $card = ! empty($d['to_credit_card_id']) ? CreditCard::where('family_id', $family->id)->find($d['to_credit_card_id']) : null;
        if (! $to && ! $card) {
            throw ValidationException::withMessages(['to_account_id' => 'Chọn tài khoản hoặc thẻ nhận.']);
        }
        if ($card && $card->status !== 'active') {
            throw ValidationException::withMessages(['to_credit_card_id' => 'Thẻ đã ngừng sử dụng.']);
        }
        if ($to && $to->id === $from->id && $receiver === $sender) {
            throw ValidationException::withMessages(['to_account_id' => 'Tài khoản chuyển và nhận phải khác nhau.']);
        }
        $amount = round((float) ($d['amount'] ?? 0), 2);
        if ($amount <= 0) {
            throw ValidationException::withMessages(['amount' => 'Số tiền phải lớn hơn 0.']);
        }

        return [
            'date' => CarbonImmutable::parse($d['transaction_date'])->toDateString(),
            'amount' => $amount,
            'from' => $from,
            'to' => $to,
            'card' => $card,
            'sender' => $sender,
            'receiver' => $receiver,
            'description' => trim((string) ($d['description'] ?? '')) ?: null,
            'note' => $d['note'] ?? null,
            'details' => $d['details'] ?? null,
            'reference_no' => $d['reference_no'] ?? null,
        ];
    }

    private function outFields(Family $family, array $v): array
    {
        $to = $v['card']?->card_name ?? $v['to']?->name;
        $desc = $v['description'] ?? ($v['receiver'] === $v['sender']
            ? 'Chuyển sang '.$to
            : 'Chuyển cho '.$this->name($v['receiver']));

        return $this->common($v) + [
            'kind' => 'expense',
            'expense_nature' => 'consumption',
            'category_id' => $this->transactions->transferCategory($family, 'expense'),
            'payment_method' => in_array($v['from']->type, ['cash', 'bank', 'ewallet'], true) ? $v['from']->type : 'bank',
            'financial_account_id' => $v['from']->id,
            'credit_card_id' => null,
            'performed_by' => $v['sender'],
            'description' => $desc,
            'paid_at' => now(),
            'paid_deduct_account' => true,
            'paid_remaining_item_id' => null, // chuyển trong gia đình: không trừ Còn lại
        ];
    }

    private function inFields(Family $family, array $v): array
    {
        $desc = $v['description'] ?? ($v['receiver'] === $v['sender']
            ? 'Nhận từ '.$v['from']->name
            : 'Nhận từ '.$this->name($v['sender']));

        return $this->common($v) + [
            'kind' => 'income',
            'expense_nature' => null,
            'category_id' => $this->transactions->transferCategory($family, 'income'),
            'payment_method' => $v['card'] ? 'credit_card' : 'bank',
            'financial_account_id' => $v['to']?->id,
            'credit_card_id' => $v['card']?->id,
            'performed_by' => $v['receiver'],
            'description' => $desc,
        ];
    }

    private function common(array $v): array
    {
        return [
            'transaction_date' => $v['date'],
            'report_date' => $v['date'],
            'amount' => $v['amount'],
            'to_account_id' => null,
            'status' => 'confirmed',
            'confirmed_at' => now(),
            'note' => $v['note'],
            'details' => $v['details'],
            'reference_no' => $v['reference_no'],
            'expense_group_id' => null,
            'plan_item_id' => null,
        ];
    }

    private function post(Transaction $out, Transaction $in): void
    {
        $date = $out->transaction_date->toDateString();
        $amount = (float) $out->amount;
        if ($in->credit_card_id) {
            // Trả thẻ: tài khoản giảm, dư nợ thẻ giảm (thanh toán thẻ thật, phân bổ vào sao kê).
            $payment = $this->cards->pay(CreditCard::findOrFail($in->credit_card_id), [
                'financial_account_id' => $out->financial_account_id,
                'payment_date' => $date,
                'amount' => $amount,
                'note' => $out->description,
            ]);
            $in->update(['credit_card_payment_id' => $payment->id]);

            return;
        }
        $this->ledger->post($out->account, -$amount, $date, 'transfer_out', $out, $out->description);
        $this->ledger->post($in->account, $amount, $date, 'transfer_in', $in, $in->description);
    }

    private function unpost(Transaction $out, Transaction $in): void
    {
        $this->ledger->voidFor($out);
        $this->ledger->voidFor($in);
        if ($in->credit_card_payment_id && ($p = CreditCardPayment::find($in->credit_card_payment_id))) {
            $this->cards->cancelPayment($p);
        }
    }

    private function name(int $userId): string
    {
        return (string) User::whereKey($userId)->value('name');
    }

    private function fresh(Transaction $tx): Transaction
    {
        return $tx->fresh(['category', 'account', 'creditCard', 'performer:id,name', 'pair']);
    }
}
