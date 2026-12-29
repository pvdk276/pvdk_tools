<?php

namespace App\Services\Finance;

use App\Models\Finance\Category;
use App\Models\Finance\CreditCard;
use App\Models\Finance\CreditCardEntry;
use App\Models\Finance\ExpenseGroup;
use App\Models\Finance\Family;
use App\Models\Finance\FinancialAccount;
use App\Models\Finance\RecurringExpense;
use App\Models\Finance\RecurringExpenseMonth;
use App\Models\Finance\Transaction;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

/**
 * Ghi nhận thu / chi / chuyển khoản nội bộ theo bảng hạch toán (mục 6):
 *
 *  - Chi tiền mặt/ngân hàng/ví: chi tiêu tăng, tài khoản giảm.
 *  - Chi bằng thẻ tín dụng: chi tiêu tăng, dư nợ thẻ tăng, tài khoản KHÔNG đổi.
 *  - Thu: tài khoản nhận tăng.
 *  - Chuyển khoản nội bộ: nguồn giảm, đích tăng, không phải thu/chi.
 *
 * Mục 18.1: khoản chi nhập vào chỉ được lưu (chưa là thực tế đã chi, chưa trừ tài khoản/Còn lại).
 * Tích "Đã thanh toán" (pay) mới tính là thực tế đã chi; khi đó người dùng xác nhận trừ vào
 * Còn lại thực tế và chọn có trừ số dư tài khoản (hoặc ghi nợ thẻ) hay không.
 */
class TransactionService
{
    public function __construct(private LedgerService $ledger, private RemainingService $remaining) {}

    /**
     * @return array{0: Transaction, 1: array<int, string>} giao dịch và danh sách cảnh báo trùng
     */
    public function create(Family $family, array $data): array
    {
        // Tùy chọn thanh toán ngay (vd tích khoản chi cố định): paid, deduct_account, deduct_remaining.
        $pay = (bool) ($data['paid'] ?? false);
        $deductAccount = (bool) ($data['deduct_account'] ?? true);
        $deductRemaining = (bool) ($data['deduct_remaining'] ?? true);
        unset($data['paid'], $data['deduct_account'], $data['deduct_remaining']);

        $data = $this->withReportPeriod($family, $this->normalize($family, $data));
        $warnings = $this->duplicateWarnings($family, $data);

        $tx = DB::transaction(function () use ($family, $data, $pay, $deductAccount, $deductRemaining) {
            $tx = $family->transactions()->create($data + ['performed_by' => auth()->id()]);
            if ($tx->status === 'confirmed') {
                if ($tx->kind !== 'expense') {
                    $this->post($tx);
                } else {
                    $this->syncCardCharge($tx); // chi bằng thẻ: ghi nợ thẻ ngay khi lưu
                    if ($pay || $tx->payment_method === 'credit_card') {
                        $this->pay($tx, $deductAccount, $deductRemaining); // chi bằng thẻ: tự động đã thanh toán
                    }
                    $this->syncCardPayment($tx);
                }
            }

            return $tx;
        });

        return [$tx->fresh(['category', 'account', 'toAccount', 'creditCard', 'performer:id,name']), $warnings];
    }

    /** Danh mục cố định cho chuyển tiền (cả thu và chi). */
    public const TRANSFER_CATEGORY = 'Chuyển tiền';

    /** Danh mục "Chuyển tiền" theo loại thu/chi; chưa có thì tạo. */
    public function transferCategory(Family $family, string $type): int
    {
        return $family->categories()
            ->firstOrCreate(['type' => $type, 'name' => self::TRANSFER_CATEGORY], ['icon' => 'swap_horiz', 'sort_order' => 900])->id;
    }

    /** Danh mục thu cho tiền bán tài sản / rút tiền từ tích lũy về tài khoản. */
    public const ASSET_INCOME_CATEGORY = 'Bán/rút tích lũy';

    /**
     * Tiền bán tài sản / rút từ tích lũy về tài khoản: ghi một khoản thu (đã nhận) trong lịch sử,
     * gắn với lần bán/rút ($link: ['asset_sale_id' => …] hoặc ['asset_trade_id' => …]). Tài khoản tăng qua khoản thu này.
     */
    public function recordAssetIncome(Family $family, FinancialAccount $account, float $amount, string $date, string $description, array $link): Transaction
    {
        $categoryId = $family->categories()->firstOrCreate(
            ['type' => 'income', 'name' => self::ASSET_INCOME_CATEGORY], ['icon' => 'savings', 'sort_order' => 910],
        )->id;
        [$tx] = $this->create($family, $link + [
            'kind' => 'income',
            'category_id' => $categoryId,
            'financial_account_id' => $account->id,
            'transaction_date' => $date,
            'amount' => round($amount, 2),
            'description' => $description,
        ]);

        return $tx;
    }

    /** Hoàn tác bán/rút: hủy khoản thu gắn với lần bán/rút đó (đảo bút toán tài khoản). */
    public function cancelAssetIncome(string $column, int $sourceId): void
    {
        Transaction::where($column, $sourceId)->where('status', '!=', 'cancelled')->get()
            ->each(fn (Transaction $tx) => $this->cancel($tx, 'Hoàn tác bán/rút tích lũy'));
    }

    /** Tích "Đã thanh toán" cho khoản chi: tính là thực tế đã chi. */
    public function pay(Transaction $tx, bool $deductAccount = true, bool $deductRemaining = true): Transaction
    {
        if ($tx->kind !== 'expense' || $tx->status !== 'confirmed') {
            throw ValidationException::withMessages(['status' => 'Chỉ khoản chi đã lưu (không phải nháp/đã hủy) mới đánh dấu thanh toán được.']);
        }
        if ($tx->paid_at) {
            throw ValidationException::withMessages(['status' => 'Khoản chi đã được đánh dấu thanh toán.']);
        }

        return DB::transaction(function () use ($tx, $deductAccount, $deductRemaining) {
            $family = Family::findOrFail($tx->family_id);
            if ($tx->payment_method === 'credit_card') {
                // Nợ thẻ đã ghi khi lưu; tích thanh toán chỉ xác nhận (trừ Còn lại khi thanh toán thẻ).
                $this->syncCardCharge($tx);
                $deductAccount = true;
            } else {
                // Tích "Đã thanh toán" luôn trừ ví (nếu có). "Chưa trừ" chỉ có lúc ghi nhận: khi đó khoản chi chưa thanh toán.
                $deductAccount = (bool) $tx->financial_account_id;
                if ($deductAccount) {
                    $this->post($tx);
                }
            }
            $tx->update([
                'paid_at' => now(),
                'paid_deduct_account' => $deductAccount,
                // Chi bằng thẻ: chưa trừ Còn lại, sẽ trừ khi tích thanh toán thẻ.
                'paid_remaining_item_id' => $deductRemaining && $tx->payment_method !== 'credit_card'
                    ? $this->remaining->mainItem($family)->id : null,
            ]);

            return $tx->fresh(['category', 'account', 'toAccount', 'creditCard', 'performer:id,name']);
        });
    }

    /** Bỏ tích "Đã thanh toán": hoàn tài khoản/dư nợ thẻ và Còn lại; khoản chi vẫn được lưu. */
    public function unpay(Transaction $tx): Transaction
    {
        if (! $tx->paid_at) {
            return $tx;
        }
        if ($tx->payment_method === 'credit_card') {
            throw ValidationException::withMessages(['status' => 'Chi bằng thẻ tín dụng luôn tính là đã thanh toán (trả thẻ ở Kế hoạch → Thẻ).']);
        }

        return DB::transaction(function () use ($tx) {
            $this->ledger->voidFor($tx);
            $tx->update(['paid_at' => null, 'paid_deduct_account' => false, 'paid_remaining_item_id' => null]);

            return $tx->fresh(['category', 'account', 'toAccount', 'creditCard', 'performer:id,name']);
        });
    }

    public function update(Transaction $tx, array $data): Transaction
    {
        if ($tx->status === 'cancelled') {
            throw ValidationException::withMessages(['status' => 'Giao dịch đã hủy, không thể sửa.']);
        }

        unset($data['paid'], $data['deduct_account'], $data['deduct_remaining']);
        // Chi chưa thanh toán, hoặc chi bằng thẻ (tự đã thanh toán, chưa trừ tiền) → sửa được đầy đủ.
        $unpaidExpense = $tx->status === 'confirmed' && $tx->kind === 'expense'
            && (! $tx->paid_at || $tx->payment_method === 'credit_card');

        if ($tx->status === 'confirmed' && ! $unpaidExpense) {
            // Giao dịch đã thực chi/thu chỉ cho sửa thông tin mô tả; thay đổi tiền/tài khoản phải hủy và tạo lại.
            $allowed = array_intersect_key($data, array_flip(['category_id', 'description', 'note', 'details', 'reference_no', 'expense_group_id', 'expense_group_item', 'performed_by', 'plan_item_id']));
            if (isset($allowed['category_id'])) {
                $this->assertCategory($tx->family, $tx->kind, $allowed['category_id']);
            }
            if (array_key_exists('performed_by', $allowed)) {
                $allowed['performed_by'] = $this->assertMember($tx->family, $allowed['performed_by']) ?? $tx->performed_by;
            }
            if (array_key_exists('expense_group_id', $allowed)) {
                $allowed['expense_group_id'] = in_array($tx->kind, ['expense', 'income'], true)
                    ? $this->assertGroup($tx->family, $allowed['expense_group_id'], $tx->kind) : null;
            }
            if (array_key_exists('expense_group_id', $allowed) || array_key_exists('expense_group_item', $allowed)) {
                $allowed['expense_group_item'] = $this->assertGroupItem(
                    $allowed['expense_group_id'] ?? (array_key_exists('expense_group_id', $allowed) ? null : $tx->expense_group_id),
                    $allowed['expense_group_item'] ?? (array_key_exists('expense_group_item', $allowed) ? null : $tx->expense_group_item),
                );
            }
            if (array_key_exists('plan_item_id', $allowed)) {
                $allowed['plan_item_id'] = $this->assertPlanItem($tx->family, $tx->kind, $allowed['plan_item_id']);
            }
            if (array_key_exists('recurring_expense_id', $data)) {
                [$allowed['recurring_expense_id'], $allowed['recurring_period']] = $this->recurringLink($tx->family, $tx->kind, [
                    'recurring_expense_id' => $data['recurring_expense_id'],
                    'recurring_period' => $data['recurring_period'] ?? null,
                    'transaction_date' => $tx->transaction_date->toDateString(),
                    'payment_method' => $tx->payment_method,
                    'credit_card_id' => $tx->credit_card_id,
                ]);
            }
            $tx->update($allowed);

            return $tx->fresh(['category', 'account', 'toAccount', 'creditCard', 'performer:id,name']);
        }

        $merged = array_merge($tx->only([
            'kind', 'expense_nature', 'category_id', 'transaction_date', 'description', 'amount', 'currency',
            'payment_method', 'financial_account_id', 'to_account_id', 'credit_card_id', 'reference_no', 'note',
            'details', 'expense_group_id', 'expense_group_item', 'recurring_expense_id', 'plan_item_id',
        ]), ['recurring_period' => $tx->recurring_period?->toDateString()], $data, ['status' => $tx->status]);
        if ((array_key_exists('transaction_date', $data) || $tx->next_period) && ! array_key_exists('recurring_period', $data)) {
            // Đổi ngày, hoặc trước đây tính vào tháng sau (thẻ) → tháng của khoản cha tính lại theo ngày/kỳ sao kê mới.
            $merged['recurring_period'] = null;
        }
        $merged['transaction_date'] = (string) ($data['transaction_date'] ?? $tx->transaction_date->toDateString());
        if ($unpaidExpense) {
            $merged['kind'] = 'expense'; // khoản chi chưa thanh toán không đổi loại
        }
        $normalized = $this->withReportPeriod($tx->family, $this->normalize($tx->family, $merged));
        $oldItem = $tx->recurring_expense_id;
        $oldKey = $tx->recurring_period?->toDateString();
        // Khoản đã tích và trả thẻ tự động: chi sau ngày chốt vẫn thuộc tháng đã tích, trừ khi đổi ngày / khoản cha.
        if ($normalized['recurring_expense_id'] && (int) $normalized['recurring_expense_id'] === (int) $oldItem
            && CarbonImmutable::parse($merged['transaction_date'])->isSameDay($tx->transaction_date)
            && app(CreditCardService::class)->hasRecurringPayment($oldItem, $oldKey)) {
            $normalized['recurring_period'] = $oldKey;
        }
        if ($unpaidExpense) {
            $normalized['confirmed_at'] = $tx->confirmed_at;
        }
        DB::transaction(function () use ($tx, $normalized, $unpaidExpense, $oldItem, $oldKey) {
            $wasCard = $tx->payment_method === 'credit_card';
            $tx->update($normalized);
            if ($unpaidExpense) {
                $fresh = $tx->fresh();
                $this->syncCardCharge($fresh); // đổi số tiền/ngày/thẻ/phương thức → nợ thẻ khớp lại
                if ($fresh->payment_method === 'credit_card' && ! $fresh->paid_at) {
                    $this->pay($fresh);
                } elseif ($wasCard && $fresh->payment_method !== 'credit_card' && $fresh->paid_at) {
                    // Đổi từ thẻ sang tiền/tài khoản: chờ tích "Đã thanh toán" như khoản chi thường.
                    $fresh->update(['paid_at' => null, 'paid_deduct_account' => false, 'paid_remaining_item_id' => null]);
                }
                app(CreditCardService::class)->syncRecurring($oldItem, $oldKey);
                $this->syncCardPayment($fresh);
            }
        });

        return $tx->fresh(['category', 'account', 'toAccount', 'creditCard', 'performer:id,name']);
    }

    /**
     * Đổi số tiền thực tế của giao dịch thu/chi.
     *  - Chi đã thanh toán (không phải thẻ): bỏ thanh toán → sửa số → thanh toán lại (giữ lựa chọn trừ Còn lại).
     *  - Thu đã nhận: bỏ xác nhận → sửa số → xác nhận lại.
     *  - Còn lại (chưa thanh toán, nháp, chi thẻ): sửa trực tiếp.
     */
    public function changeAmount(Transaction $tx, float $amount): Transaction
    {
        if ($tx->status === 'cancelled' || $tx->kind === 'transfer') {
            throw ValidationException::withMessages(['amount' => 'Chỉ sửa được số tiền của khoản thu/chi chưa hủy.']);
        }
        if (abs((float) $tx->amount - $amount) < 0.005) {
            return $tx->fresh(['category', 'account', 'toAccount', 'creditCard', 'performer:id,name']);
        }

        return DB::transaction(function () use ($tx, $amount) {
            if ($tx->kind === 'expense' && $tx->status === 'confirmed' && $tx->paid_at && $tx->payment_method !== 'credit_card') {
                $deductRemaining = $tx->paid_remaining_item_id !== null;
                $this->unpay($tx);
                $tx = $this->update($tx->fresh(), ['amount' => $amount]);

                return $this->pay($tx->fresh(), true, $deductRemaining);
            }
            if ($tx->kind === 'income' && $tx->status === 'confirmed') {
                $this->unconfirm($tx);
                $tx = $this->update($tx->fresh(), ['amount' => $amount]);
                $this->confirm($tx->fresh());

                return $tx->fresh(['category', 'account', 'toAccount', 'creditCard', 'performer:id,name']);
            }

            return $this->update($tx, ['amount' => $amount]);
        });
    }

    public function confirm(Transaction $tx): Transaction
    {
        if ($tx->status !== 'draft') {
            throw ValidationException::withMessages(['status' => 'Chỉ xác nhận được giao dịch nháp.']);
        }

        return DB::transaction(function () use ($tx) {
            $tx->update(['status' => 'confirmed', 'confirmed_at' => now()]);
            if ($tx->kind !== 'expense') {
                $this->post($tx); // khoản chi: chỉ lưu, chờ tích "Đã thanh toán"
            } else {
                $this->syncCardCharge($tx);
                if ($tx->payment_method === 'credit_card' && ! $tx->paid_at) {
                    $this->pay($tx);
                }
            }

            return $tx->fresh();
        });
    }

    /** Bỏ xác nhận khoản thu (bỏ tích "Đã nhận"): hoàn bút toán tài khoản, giữ lại số đã ghi nhận ở trạng thái chờ. */
    public function unconfirm(Transaction $tx): Transaction
    {
        if ($tx->status !== 'confirmed' || $tx->kind !== 'income') {
            throw ValidationException::withMessages(['status' => 'Chỉ bỏ xác nhận được khoản thu đã nhận.']);
        }

        return DB::transaction(function () use ($tx) {
            $this->ledger->voidFor($tx);
            $tx->update(['status' => 'draft', 'confirmed_at' => null]);

            return $tx->fresh(['category', 'account', 'toAccount', 'creditCard', 'performer:id,name']);
        });
    }

    /** Hủy giao dịch: đảo bút toán tài khoản và dư nợ thẻ, giữ lại lịch sử. */
    public function cancel(Transaction $tx, ?string $reason = null): Transaction
    {
        if ($tx->status === 'cancelled') {
            return $tx;
        }

        return DB::transaction(function () use ($tx, $reason) {
            $this->ledger->voidFor($tx);
            $tx->cardEntries()->whereNull('voided_at')->update(['voided_at' => now()]);
            $tx->update(['status' => 'cancelled', 'cancelled_at' => now(), 'cancel_reason' => $reason]);
            $this->syncCardPayment($tx);

            return $tx->fresh();
        });
    }

    /** Khoản chi cố định đã tích (đã tự trả thẻ): giữ số trả thẻ khớp với các giao dịch thẻ của khoản. */
    private function syncCardPayment(Transaction $tx): void
    {
        if ($tx->kind === 'expense') {
            app(CreditCardService::class)->syncRecurring($tx->recurring_expense_id, $tx->recurring_period?->toDateString());
        }
    }

    private function post(Transaction $tx): void
    {
        $date = $tx->transaction_date->toDateString();
        $amount = (float) $tx->amount;

        match ($tx->kind) {
            'income' => $this->ledger->post($tx->account, $amount, $date, 'income', $tx, $tx->description),
            'transfer' => $this->postTransfer($tx, $amount, $date),
            'expense' => $tx->payment_method === 'credit_card'
                ? $this->postCardCharge($tx, $amount, $date)
                : ($tx->financial_account_id
                    ? $this->ledger->post($tx->account, -$amount, $date, 'expense', $tx, $tx->description)
                    : null),
        };
    }

    private function postTransfer(Transaction $tx, float $amount, string $date): void
    {
        $this->ledger->post($tx->account, -$amount, $date, 'transfer_out', $tx, $tx->description);
        $this->ledger->post($tx->toAccount, $amount, $date, 'transfer_in', $tx, $tx->description);
    }

    /**
     * Chi bằng thẻ tín dụng: nợ thẻ ghi ngay khi lưu khoản chi (đã quẹt thẻ), không chờ tích "Đã thanh toán".
     * Gọi lại khi sửa: khớp số tiền/ngày/thẻ; đổi sang phương thức khác → huỷ nợ thẻ.
     */
    private function syncCardCharge(Transaction $tx): void
    {
        $active = $tx->cardEntries()->whereNull('voided_at')->get();
        $want = $tx->status === 'confirmed' && $tx->kind === 'expense'
            && $tx->payment_method === 'credit_card' && $tx->credit_card_id;
        if ($want && $active->count() === 1) {
            $e = $active->first();
            if ((int) $e->credit_card_id === (int) $tx->credit_card_id && abs((float) $e->amount - (float) $tx->amount) < 0.005
                && $e->entry_date->toDateString() === $tx->transaction_date->toDateString()) {
                return;
            }
        }
        if ($active->isNotEmpty()) {
            $tx->cardEntries()->whereNull('voided_at')->update(['voided_at' => now()]);
        }
        if ($want) {
            $this->postCardCharge($tx, (float) $tx->amount, $tx->transaction_date->toDateString());
        }
    }

    /**
     * Gắn ngày tính báo cáo; chi bằng thẻ có sao kê tháng sau (chi sau ngày chốt) → tính vào khoản cha của tháng sau.
     */
    private function withReportPeriod(Family $family, array $data): array
    {
        $data['report_date'] = self::reportDate($family, $data);
        if (! empty($data['recurring_expense_id']) && $data['report_date'] !== CarbonImmutable::parse($data['transaction_date'])->toDateString()) {
            [$y, $m] = $family->periodOf(CarbonImmutable::parse($data['report_date']));
            $data['recurring_period'] = RecurringExpense::periodKey($y, $m);
        }

        return $data;
    }

    /**
     * Ngày tính vào báo cáo tháng: thường = ngày giao dịch.
     * Chi bằng thẻ sau ngày chốt sao kê trong tháng tài chính → tính vào tháng tài chính kế tiếp (ngày đầu tháng đó).
     */
    public static function reportDate(Family $family, array $data): string
    {
        $date = CarbonImmutable::parse($data['transaction_date'])->startOfDay();
        if (($data['kind'] ?? null) !== 'expense' || ($data['payment_method'] ?? null) !== 'credit_card'
            || empty($data['credit_card_id']) || ! ($card = CreditCard::find($data['credit_card_id']))) {
            return $date->toDateString();
        }
        // Tháng tài chính (theo ngày bắt đầu tháng trong cài đặt): khoản chi thuộc tháng chứa ngày chốt sao kê
        // của kỳ thẻ. Ngày chốt nằm ở tháng sau (chi sau ngày chốt trong tháng) → tính vào đầu tháng sau.
        $own = $family->periodOf($date);
        [$y, $m] = $family->periodOf($card->statementDateFor($date));
        if ([$y, $m] === $own) {
            return $date->toDateString();
        }

        return $family->periodRange($y, $m)[0]->toDateString();
    }

    private function postCardCharge(Transaction $tx, float $amount, string $date): void
    {
        $card = $tx->creditCard;
        if ($card->status !== 'active') {
            throw ValidationException::withMessages(['credit_card_id' => 'Thẻ đã ngừng sử dụng.']);
        }

        CreditCardEntry::create([
            'family_id' => $tx->family_id,
            'credit_card_id' => $card->id,
            'transaction_id' => $tx->id,
            'entry_date' => $date,
            'entry_type' => $tx->expense_nature === 'financial' ? 'fee' : 'purchase',
            'amount' => $amount,
            'description' => $tx->description,
        ]);
    }

    private function normalize(Family $family, array $data): array
    {
        $kind = $data['kind'];
        $data['status'] ??= 'confirmed';
        $data['confirmed_at'] = $data['status'] === 'confirmed' ? now() : null;

        // Thành viên thực hiện: bỏ trống thì giữ mặc định (người nhập).
        if (array_key_exists('performed_by', $data)) {
            $data['performed_by'] = $this->assertMember($family, $data['performed_by']);
            if ($data['performed_by'] === null) {
                unset($data['performed_by']);
            }
        }

        if ($kind === 'transfer') {
            $data['expense_group_id'] = null;
            $data['expense_group_item'] = null;
        }
        // Khoản kế hoạch chi/thu phát sinh thêm (cùng loại thu/chi).
        $data['plan_item_id'] = $this->assertPlanItem($family, $kind, $data['plan_item_id'] ?? null);
        // Thu/chi có thể gắn với khoản cố định (khoản cha) của một tháng; chuyển khoản thì không.
        [$data['recurring_expense_id'], $data['recurring_period']] = $this->recurringLink($family, $kind, $data);

        if ($kind === 'transfer') {
            $data['category_id'] = null;
            $data['payment_method'] = 'bank';
            $data['credit_card_id'] = null;
            $data['expense_nature'] = null;
            $this->assertAccount($family, $data['financial_account_id'] ?? null, 'financial_account_id');
            $this->assertAccount($family, $data['to_account_id'] ?? null, 'to_account_id');
            if ((int) $data['financial_account_id'] === (int) $data['to_account_id']) {
                throw ValidationException::withMessages(['to_account_id' => 'Tài khoản nguồn và đích phải khác nhau.']);
            }

            return $data;
        }

        $this->assertCategory($family, $kind, $data['category_id'] ?? null);
        $data['to_account_id'] = null;

        // Khoản chi / khoản thu có chi tiết (cùng loại với giao dịch) và hạng mục của nó.
        $data['expense_group_id'] = $this->assertGroup($family, $data['expense_group_id'] ?? null, $kind);
        $data['expense_group_item'] = $this->assertGroupItem($data['expense_group_id'], $data['expense_group_item'] ?? null);

        if ($kind === 'income') {
            $data['payment_method'] = 'bank';
            $data['credit_card_id'] = null;
            $data['expense_nature'] = null;
            $this->assertAccount($family, $data['financial_account_id'] ?? null, 'financial_account_id');

            return $data;
        }

        // expense
        $data['expense_nature'] ??= 'consumption';
        if (($data['payment_method'] ?? null) === 'credit_card') {
            $data['financial_account_id'] = null;
            if (empty($data['credit_card_id']) || ! CreditCard::where('family_id', $family->id)->whereKey($data['credit_card_id'])->exists()) {
                throw ValidationException::withMessages(['credit_card_id' => 'Vui lòng chọn thẻ tín dụng hợp lệ.']);
            }
        } else {
            $data['credit_card_id'] = null;
            if (in_array($data['payment_method'] ?? null, ['cash', 'bank', 'ewallet'], true)) {
                $this->assertAccount($family, $data['financial_account_id'] ?? null, 'financial_account_id');
            } elseif (! empty($data['financial_account_id'])) {
                $this->assertAccount($family, $data['financial_account_id'], 'financial_account_id');
            }
        }

        return $data;
    }

    /**
     * Khoản cố định (cha) của giao dịch: phải cùng gia đình và cùng loại thu/chi.
     * Tháng áp dụng mặc định theo ngày giao dịch. Số tiền giao dịch được tính vào thực tế của khoản cố định.
     *
     * @return array{0: ?int, 1: ?string}
     */
    private function recurringLink(Family $family, string $kind, array $data): array
    {
        if ($kind === 'transfer' || empty($data['recurring_expense_id'])) {
            return [null, null];
        }
        $item = RecurringExpense::where('family_id', $family->id)->whereKey($data['recurring_expense_id'])->first();
        if (! $item || $item->kind !== $kind) {
            throw ValidationException::withMessages(['recurring_expense_id' => $kind === 'income' ? 'Khoản thu cố định không hợp lệ.' : 'Khoản chi cố định không hợp lệ.']);
        }
        if (! empty($data['recurring_period'])) {
            $key = CarbonImmutable::parse($data['recurring_period'])->startOfMonth();
            [$y, $m] = [$key->year, $key->month];
        } else {
            // Tháng tài chính ghi nhận (chi thẻ sau ngày chốt → tháng sau), khớp withReportPeriod.
            [$y, $m] = $family->periodOf(CarbonImmutable::parse(self::reportDate($family, ['kind' => $kind] + $data)));
        }
        // Khoản cha phải áp dụng cho tháng tài chính đó (đang hiệu lực hoặc đã chốt riêng tháng đó).
        $key = RecurringExpense::periodKey($y, $m);
        $applies = RecurringExpense::whereKey($item->id)->activeIn($y, $m)->exists()
            || RecurringExpenseMonth::where('recurring_expense_id', $item->id)->whereDate('period', $key)->exists();
        if (! $applies) {
            throw ValidationException::withMessages(['recurring_expense_id' => sprintf(
                '"%s" không áp dụng cho tháng tài chính %02d/%d — đổi ngày hoặc chọn khoản cha khác.', $item->name, $m, $y)]);
        }

        return [$item->id, $key];
    }

    /** Thành viên thực hiện phải thuộc gia đình. */
    public function assertMember(Family $family, $id): ?int
    {
        if (empty($id)) {
            return null;
        }
        if (! $family->memberships()->where('member_id', $id)->exists()) {
            throw ValidationException::withMessages(['performed_by' => 'Thành viên không thuộc gia đình.']);
        }

        return (int) $id;
    }

    /** Khoản kế hoạch thu/chi phải thuộc cùng gia đình và cùng loại giao dịch. */
    private function assertPlanItem(Family $family, string $kind, $id): ?int
    {
        if (empty($id) || ! in_array($kind, ['expense', 'income'], true)) {
            return null;
        }
        if (! \App\Models\Finance\PlanItem::where('family_id', $family->id)->where('kind', $kind)->whereKey($id)->exists()) {
            throw ValidationException::withMessages(['plan_item_id' => 'Khoản kế hoạch không hợp lệ.']);
        }

        return (int) $id;
    }

    /** Hạng mục phải thuộc khoản chi đang gắn; không có khoản chi → bỏ hạng mục. */
    private function assertGroupItem(?int $groupId, $key): ?string
    {
        if (! $groupId || $key === null || $key === '') {
            return null;
        }
        if (! in_array((string) $key, ExpenseGroup::findOrFail($groupId)->itemKeys(), true)) {
            throw ValidationException::withMessages(['expense_group_item' => 'Hạng mục không thuộc khoản chi đã chọn.']);
        }

        return (string) $key;
    }

    /** Khoản chi / thu có chi tiết phải thuộc cùng gia đình và cùng loại với giao dịch. */
    private function assertGroup(Family $family, $id, string $kind = 'expense'): ?int
    {
        if (empty($id)) {
            return null;
        }
        if (! ExpenseGroup::where('family_id', $family->id)->where('kind', $kind)->whereKey($id)->exists()) {
            throw ValidationException::withMessages(['expense_group_id' => $kind === 'income'
                ? 'Khoản thu có chi tiết không hợp lệ.' : 'Khoản chi không hợp lệ.']);
        }

        return (int) $id;
    }

    private function assertAccount(Family $family, $id, string $field): void
    {
        if (empty($id) || ! FinancialAccount::where('family_id', $family->id)->whereKey($id)->exists()) {
            throw ValidationException::withMessages([$field => 'Vui lòng chọn tài khoản tiền hợp lệ.']);
        }
    }

    private function assertCategory(Family $family, string $kind, $id): void
    {
        if (empty($id) || ! Category::where('family_id', $family->id)->where('type', $kind)->whereKey($id)->exists()) {
            throw ValidationException::withMessages(['category_id' => 'Vui lòng chọn danh mục hợp lệ.']);
        }
    }

    /** Cảnh báo giao dịch có dấu hiệu trùng (cùng loại, ngày, số tiền). Không tự chặn. */
    private function duplicateWarnings(Family $family, array $data): array
    {
        $warnings = [];
        $query = $family->transactions()
            ->where('kind', $data['kind'])
            ->where('status', '!=', 'cancelled')
            ->whereDate('transaction_date', $data['transaction_date'])
            ->where('amount', $data['amount']);

        if ($query->exists()) {
            $warnings[] = 'Đã có giao dịch cùng ngày và cùng số tiền. Vui lòng kiểm tra trùng lặp.';
        }

        if (! empty($data['reference_no'])
            && $family->transactions()->where('reference_no', $data['reference_no'])->where('status', '!=', 'cancelled')->exists()) {
            $warnings[] = 'Mã giao dịch/số hóa đơn này đã được ghi nhận trước đó.';
        }

        // Khoản chi trùng với gửi tích lũy (cùng khoản tiền ghi hai cách → trừ hai lần vào Còn lại).
        if ($data['kind'] === 'expense') {
            $warnings = [...$warnings, ...app(DuplicateGuard::class)->expenseVsSaving(
                $family, (string) $data['transaction_date'], (float) $data['amount'], $data['financial_account_id'] ?? null)];
        }

        return $warnings;
    }
}
