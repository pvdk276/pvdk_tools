<?php

namespace App\Services\Finance;

use App\Models\Finance\Category;
use App\Models\Finance\CreditCard;
use App\Models\Finance\Family;
use App\Models\Finance\FinancialAccount;
use App\Models\Finance\RecurringExpense;
use App\Models\Finance\Transaction;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

/**
 * Khoản chi cố định hàng tháng.
 *  - Số tiền cố định được cộng vào "Dự kiến" của danh mục trong mỗi tháng còn áp dụng.
 *  - Mỗi tháng có checklist "Đã thanh toán" (mục 18.1): tích → khoản chi của tháng (tạo mới nếu chưa nhập)
 *    được đánh dấu đã thanh toán = thực tế đã chi, trừ Còn lại thực tế, tùy chọn trừ tài khoản.
 *    Bỏ tích → hoàn lại, khoản chi vẫn được lưu (chưa thanh toán).
 */
class RecurringExpenseService
{
    public function __construct(private TransactionService $transactions) {}

    public function create(Family $family, array $data): RecurringExpense
    {
        $this->assertRefs($family, $data);
        [$y, $m] = isset($data['start_year'], $data['start_month'])
            ? [(int) $data['start_year'], (int) $data['start_month']]
            : $family->periodOf(now());

        return $family->recurringExpenses()->create([
            'name' => $data['name'],
            'category_id' => $data['category_id'],
            'amount' => $data['amount'],
            'payment_method' => $data['payment_method'] ?? 'bank',
            'financial_account_id' => ($data['payment_method'] ?? 'bank') === 'credit_card' ? null : ($data['financial_account_id'] ?? null),
            'credit_card_id' => ($data['payment_method'] ?? null) === 'credit_card' ? ($data['credit_card_id'] ?? null) : null,
            'day_of_month' => $data['day_of_month'] ?? 1,
            'start_period' => RecurringExpense::periodKey($y, $m),
            'note' => $data['note'] ?? null,
        ]);
    }

    public function update(RecurringExpense $item, array $data): RecurringExpense
    {
        $this->assertRefs($item->family_id, $data + $item->only(['category_id', 'payment_method', 'financial_account_id', 'credit_card_id']));
        $item->update(collect($data)->only([
            'name', 'category_id', 'amount', 'payment_method', 'financial_account_id', 'credit_card_id', 'day_of_month', 'note',
        ])->all());

        return $item->fresh(['category', 'account', 'creditCard']);
    }

    /** Ngừng áp dụng từ tháng (năm, tháng) trở đi; lịch sử các tháng trước giữ nguyên. */
    public function stop(RecurringExpense $item, int $year, int $month): RecurringExpense
    {
        $prev = CarbonImmutable::create($year, $month, 1)->subMonth();
        $item->update(['end_period' => $prev->toDateString()]);

        return $item->fresh();
    }

    /** Danh sách khoản cố định của tháng kèm trạng thái đã chi. */
    public function forPeriod(Family $family, int $year, int $month): array
    {
        $key = RecurringExpense::periodKey($year, $month);
        $items = $family->recurringExpenses()->activeIn($year, $month)
            ->with(['category:id,name', 'account:id,name,type', 'creditCard:id,card_name'])
            ->orderBy('day_of_month')->get();

        $entered = Transaction::whereIn('recurring_expense_id', $items->pluck('id'))
            ->whereDate('recurring_period', $key)
            ->where('status', '!=', 'cancelled')
            ->get()->keyBy('recurring_expense_id');
        $paid = $entered->filter(fn ($t) => $t->status === 'confirmed' && $t->paid_at !== null);

        $list = $items->map(fn (RecurringExpense $r) => $r->toArray() + [
            'due_date' => $this->dueDate($family, $r, $year, $month)->toDateString(),
            'paid' => isset($paid[$r->id]),
            'entered' => isset($entered[$r->id]),
            'transaction' => $entered[$r->id] ?? null,
        ])->values();

        return [
            'items' => $list,
            'planned_total' => round((float) $items->sum('amount'), 2),
            'paid_total' => round((float) $paid->sum('amount'), 2),
            'paid_count' => $paid->count(),
        ];
    }

    /** Tích "Đã thanh toán" khoản cố định của tháng: thanh toán khoản đã nhập, hoặc tạo mới rồi thanh toán. */
    public function pay(RecurringExpense $item, int $year, int $month, array $data = []): Transaction
    {
        $family = Family::findOrFail($item->family_id);
        $key = RecurringExpense::periodKey($year, $month);
        if (! RecurringExpense::whereKey($item->id)->activeIn($year, $month)->exists()) {
            throw ValidationException::withMessages(['period' => 'Khoản cố định không áp dụng cho tháng này.']);
        }
        $deductAccount = (bool) ($data['deduct_account'] ?? true);
        $deductRemaining = (bool) ($data['deduct_remaining'] ?? true);
        $existing = $item->transactions()->whereDate('recurring_period', $key)->where('status', '!=', 'cancelled')->first();
        if ($existing?->paid_at) {
            throw ValidationException::withMessages(['period' => 'Tháng này đã thanh toán khoản chi này.']);
        }
        if ($existing) {
            return DB::transaction(function () use ($existing, $data, $deductAccount, $deductRemaining) {
                if ($existing->status === 'draft') {
                    $existing = $this->transactions->confirm($existing);
                }
                if (isset($data['amount']) && (float) $data['amount'] !== (float) $existing->amount) {
                    $existing = $this->transactions->update($existing, ['amount' => $data['amount']]);
                }

                return $this->transactions->pay($existing, $deductAccount, $deductRemaining);
            });
        }

        $method = $data['payment_method'] ?? $item->payment_method;
        [$tx] = $this->transactions->create($family, [
            'kind' => 'expense',
            'expense_nature' => 'consumption',
            'category_id' => $item->category_id,
            'transaction_date' => $data['transaction_date'] ?? $this->dueDate($family, $item, $year, $month)->toDateString(),
            'amount' => $data['amount'] ?? $item->amount,
            'description' => $item->name,
            'payment_method' => $method,
            'financial_account_id' => $data['financial_account_id'] ?? $item->financial_account_id,
            'credit_card_id' => $data['credit_card_id'] ?? $item->credit_card_id,
            'note' => $data['note'] ?? null,
            'recurring_expense_id' => $item->id,
            'recurring_period' => $key,
            'paid' => true,
            'deduct_account' => $deductAccount,
            'deduct_remaining' => $deductRemaining,
        ]);

        return $tx;
    }

    /** Bỏ tích: hoàn tài khoản và Còn lại; khoản chi của tháng vẫn được lưu (chưa thanh toán). */
    public function unpay(RecurringExpense $item, int $year, int $month): void
    {
        $tx = $item->transactions()->whereDate('recurring_period', RecurringExpense::periodKey($year, $month))
            ->where('status', '!=', 'cancelled')->first();
        if ($tx) {
            $this->transactions->unpay($tx);
        }
    }

    /**
     * Tạo khoản cố định từ một giao dịch chi vừa nhập (ô "Chi cố định hàng tháng" trên form)
     * và gắn giao dịch đó là khoản đã chi của tháng hiện tại.
     */
    public function createWithTransaction(Family $family, array $txData): array
    {
        return DB::transaction(function () use ($family, $txData) {
            $date = CarbonImmutable::parse($txData['transaction_date']);
            [$y, $m] = $family->periodOf($date);
            $item = $this->create($family, [
                'name' => $txData['description'] ?: Category::find($txData['category_id'])?->name ?? 'Chi cố định',
                'category_id' => $txData['category_id'],
                'amount' => $txData['amount'],
                'payment_method' => $txData['payment_method'] ?? 'bank',
                'financial_account_id' => $txData['financial_account_id'] ?? null,
                'credit_card_id' => $txData['credit_card_id'] ?? null,
                'day_of_month' => $date->day,
                'start_year' => $y,
                'start_month' => $m,
            ]);

            return $this->transactions->create($family, $txData + [
                'recurring_expense_id' => $item->id,
                'recurring_period' => RecurringExpense::periodKey($y, $m),
            ]);
        });
    }

    /** Ngày đến hạn trong tháng tài chính (kẹp theo số ngày; nếu rơi trước ngày bắt đầu tháng thì sang tháng sau). */
    public function dueDate(Family $family, RecurringExpense $item, int $year, int $month): CarbonImmutable
    {
        [$start, $end] = $family->periodRange($year, $month);
        $first = CarbonImmutable::create($year, $month, 1);
        $date = $first->day(min($item->day_of_month, $first->daysInMonth));
        if ($date->lessThan($start)) {
            $next = $first->addMonth();
            $date = $next->day(min($item->day_of_month, $next->daysInMonth));
        }

        return $date->greaterThan($end) ? $end : $date;
    }

    private function assertRefs(Family|int $family, array $data): void
    {
        $fid = $family instanceof Family ? $family->id : $family;
        if (isset($data['category_id']) && ! Category::where('family_id', $fid)->where('type', 'expense')->whereKey($data['category_id'])->exists()) {
            throw ValidationException::withMessages(['category_id' => 'Danh mục chi không hợp lệ.']);
        }
        $method = $data['payment_method'] ?? 'bank';
        if ($method === 'credit_card') {
            if (empty($data['credit_card_id']) || ! CreditCard::where('family_id', $fid)->whereKey($data['credit_card_id'])->exists()) {
                throw ValidationException::withMessages(['credit_card_id' => 'Vui lòng chọn thẻ tín dụng hợp lệ.']);
            }
        } elseif (in_array($method, ['cash', 'bank', 'ewallet'], true)) {
            if (empty($data['financial_account_id']) || ! FinancialAccount::where('family_id', $fid)->whereKey($data['financial_account_id'])->exists()) {
                throw ValidationException::withMessages(['financial_account_id' => 'Vui lòng chọn tài khoản tiền hợp lệ.']);
            }
        }
    }
}
