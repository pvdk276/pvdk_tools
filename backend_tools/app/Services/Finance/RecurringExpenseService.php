<?php

namespace App\Services\Finance;

use App\Models\Finance\Category;
use App\Models\Finance\CreditCard;
use App\Models\Finance\Family;
use App\Models\Finance\FinancialAccount;
use App\Models\Finance\RecurringExpense;
use App\Models\Finance\RecurringExpenseMonth;
use App\Models\Finance\Transaction;
use Illuminate\Support\Collection;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

/**
 * Khoản chi cố định hàng tháng.
 *  - Số tiền cố định được cộng vào "Dự kiến" của danh mục trong mỗi tháng còn áp dụng.
 *  - Mỗi tháng có checklist "Đã thanh toán" (mục 18.1): tích → khoản chi của tháng (tạo mới nếu chưa nhập)
 *    được đánh dấu đã thanh toán = thực tế đã chi, trừ Còn lại thực tế, tùy chọn trừ tài khoản.
 *    Bỏ tích → hoàn lại, khoản chi vẫn được lưu (chưa thanh toán).
 *
 * Dữ liệu từng tháng tách riêng (recurring_expense_months):
 *  - Tháng đã qua được chốt lại từ cài đặt lúc đó; sửa cài đặt chung chỉ áp dụng từ tháng hiện tại trở đi.
 *  - Tháng nào cũng sửa riêng được (số tiền, tên, danh mục, ngày, tài khoản) hoặc bỏ khoản đó trong tháng.
 */
class RecurringExpenseService
{
    /** Các trường được chốt/sửa riêng theo tháng. */
    public const MONTH_FIELDS = [
        'name', 'category_id', 'amount', 'payment_method', 'financial_account_id', 'credit_card_id', 'day_of_month', 'note',
    ];

    public function __construct(private TransactionService $transactions) {}

    public function create(Family $family, array $data): RecurringExpense
    {
        $kind = ($data['kind'] ?? 'expense') === 'income' ? 'income' : 'expense';
        $this->assertRefs($family, $data, $kind);
        [$y, $m] = isset($data['start_year'], $data['start_month'])
            ? [(int) $data['start_year'], (int) $data['start_month']]
            : $family->periodOf(now());
        $start = RecurringExpense::periodKey($y, $m);
        $end = $this->endPeriod($data, $start);

        return $family->recurringExpenses()->create([
            'kind' => $kind,
            'name' => $data['name'],
            'category_id' => $data['category_id'],
            'amount' => $data['amount'],
            'payment_method' => $data['payment_method'] ?? 'bank',
            'financial_account_id' => ($data['payment_method'] ?? 'bank') === 'credit_card' ? null : ($data['financial_account_id'] ?? null),
            'credit_card_id' => ($data['payment_method'] ?? null) === 'credit_card' ? ($data['credit_card_id'] ?? null) : null,
            'day_of_month' => $data['day_of_month'] ?? 1,
            'start_period' => $start,
            'end_period' => $end,
            'note' => $data['note'] ?? null,
        ]);
    }

    /** Sửa cài đặt chung: chốt các tháng trước trước khi sửa → chỉ áp dụng từ tháng hiện tại trở đi. */
    public function update(RecurringExpense $item, array $data): RecurringExpense
    {
        $this->assertRefs($item->family_id, $data + $item->only(['category_id', 'payment_method', 'financial_account_id', 'credit_card_id']), $item->kind);
        $this->freezePast($item);
        $values = collect($data)->only([
            'name', 'category_id', 'amount', 'payment_method', 'financial_account_id', 'credit_card_id', 'day_of_month', 'note',
        ])->all();
        // Thời hạn: gửi end_year/end_month = null → không thời hạn.
        if (array_key_exists('end_year', $data) || array_key_exists('end_month', $data)) {
            $values['end_period'] = $this->endPeriod($data, $item->start_period->toDateString());
            if ($values['end_period']) {
                RecurringExpenseMonth::where('recurring_expense_id', $item->id)
                    ->whereDate('period', '>', $values['end_period'])->delete();
            }
        }
        $item->update($values);

        return $item->fresh(['category', 'account', 'creditCard']);
    }

    /** Tháng cuối áp dụng (thời hạn) từ end_year/end_month; null = không thời hạn. */
    private function endPeriod(array $data, string $start): ?string
    {
        if (empty($data['end_year']) || empty($data['end_month'])) {
            return null;
        }
        $end = RecurringExpense::periodKey((int) $data['end_year'], (int) $data['end_month']);
        if ($end < $start) {
            throw ValidationException::withMessages(['end_month' => 'Tháng kết thúc phải từ tháng bắt đầu trở đi.']);
        }

        return $end;
    }

    /** Ngừng áp dụng từ tháng (năm, tháng) trở đi; lịch sử các tháng trước giữ nguyên. */
    public function stop(RecurringExpense $item, int $year, int $month): RecurringExpense
    {
        $this->freezePast($item);
        $prev = CarbonImmutable::create($year, $month, 1)->subMonth();
        $item->update(['end_period' => $prev->toDateString()]);
        // Bản sửa riêng của các tháng từ lúc ngừng trở đi không còn hiệu lực.
        RecurringExpenseMonth::where('recurring_expense_id', $item->id)
            ->whereDate('period', '>=', RecurringExpense::periodKey($year, $month))->delete();

        return $item->fresh();
    }

    /** Danh sách khoản cố định của tháng (theo dữ liệu riêng của tháng) kèm trạng thái đã chi. */
    public function forPeriod(Family $family, int $year, int $month, string $kind = 'expense'): array
    {
        $key = RecurringExpense::periodKey($year, $month);
        $items = $this->itemsFor($family, $year, $month, withSkipped: true, kind: $kind);
        $active = $items->where('is_skipped', false);

        $entered = Transaction::whereIn('recurring_expense_id', $items->pluck('id'))
            ->whereDate('recurring_period', $key)
            ->where('status', '!=', 'cancelled')
            ->get()->keyBy('recurring_expense_id');
        // Chi: đã tích "Đã thanh toán". Thu: đã ghi nhận (xác nhận) là đã nhận.
        $paid = $entered->filter(fn ($t) => $t->status === 'confirmed' && ($t->kind === 'income' || $t->paid_at !== null));

        $list = $items->map(fn (array $r) => $r + [
            'due_date' => $this->dueDate($family, $r['day_of_month'], $year, $month)->toDateString(),
            'paid' => isset($paid[$r['id']]),
            'entered' => isset($entered[$r['id']]),
            'transaction' => $entered[$r['id']] ?? null,
        ])->values();

        return [
            'kind' => $kind,
            'items' => $list,
            'planned_total' => round((float) $active->sum('amount'), 2),
            'paid_total' => round((float) $paid->sum('amount'), 2),
            'paid_count' => $paid->count(),
            'is_past' => $this->isPast($family, $year, $month),
        ];
    }

    /**
     * Khoản cố định hiệu lực trong tháng: bản riêng của tháng (đã chốt/sửa riêng) nếu có, không thì theo cài đặt chung.
     * Tháng đã qua được chốt tự động.
     *
     * @return Collection<int, array<string, mixed>>
     */
    public function itemsFor(Family $family, int $year, int $month, bool $withSkipped = false, ?string $kind = 'expense'): Collection
    {
        if ($this->isPast($family, $year, $month)) {
            $this->freezeMonth($family, $year, $month);
        }
        $key = RecurringExpense::periodKey($year, $month);
        $rows = RecurringExpenseMonth::where('family_id', $family->id)->whereDate('period', $key)->get()
            ->keyBy('recurring_expense_id');
        $templates = RecurringExpense::withTrashed()->where('family_id', $family->id)
            ->where(fn ($q) => $q->whereIn('id', $rows->keys())
                ->orWhere(fn ($q) => $q->whereNull('deleted_at')->activeIn($year, $month)))
            ->when($kind, fn ($q) => $q->where('kind', $kind))
            ->get()->keyBy('id');

        $items = $templates->map(function (RecurringExpense $t) use ($rows) {
            $row = $rows[$t->id] ?? null;
            $src = $row ?? $t;

            return collect(self::MONTH_FIELDS)->mapWithKeys(fn ($f) => [$f => $src->{$f}])->all() + [
                'id' => $t->id,
                'kind' => $t->kind,
                'amount' => round((float) $src->amount, 2),
                'start_period' => $t->start_period?->toDateString(),
                'end_period' => $t->end_period?->toDateString(),
                'month_id' => $row?->id,
                'is_frozen' => $row !== null,
                'is_custom' => (bool) ($row?->is_custom ?? false),
                'is_skipped' => (bool) ($row?->is_skipped ?? false),
            ];
        })->filter(fn ($i) => $withSkipped || ! $i['is_skipped']);

        $cats = Category::whereIn('id', $items->pluck('category_id'))->get(['id', 'name'])->keyBy('id');
        $accs = FinancialAccount::whereIn('id', $items->pluck('financial_account_id')->filter())->get(['id', 'name', 'type'])->keyBy('id');
        $cards = CreditCard::whereIn('id', $items->pluck('credit_card_id')->filter())->get(['id', 'card_name'])->keyBy('id');

        return $items->map(fn ($i) => $i + [
            'category' => $cats[$i['category_id']] ?? null,
            'account' => $accs[$i['financial_account_id']] ?? null,
            'credit_card' => $cards[$i['credit_card_id']] ?? null,
        ])->sortBy([['day_of_month', 'asc'], ['id', 'asc']])->values();
    }

    /** Sửa riêng một tháng (kể cả tháng đã qua); không ảnh hưởng cài đặt chung và các tháng khác. */
    public function updateMonth(RecurringExpense $item, int $year, int $month, array $data): array
    {
        $family = Family::findOrFail($item->family_id);
        $current = $this->itemsFor($family, $year, $month, withSkipped: true, kind: $item->kind)->firstWhere('id', $item->id);
        if (! $current) {
            throw ValidationException::withMessages(['period' => 'Khoản cố định không áp dụng cho tháng này.']);
        }
        $values = collect($current)->only(self::MONTH_FIELDS)->merge(collect($data)->only(self::MONTH_FIELDS))->all();
        if (($values['payment_method'] ?? 'bank') === 'credit_card') {
            $values['financial_account_id'] = null;
        } else {
            $values['credit_card_id'] = null;
        }
        $this->assertRefs($family, $values, $item->kind);

        RecurringExpenseMonth::updateOrCreate(
            ['recurring_expense_id' => $item->id, 'period' => RecurringExpense::periodKey($year, $month)],
            $values + [
                'family_id' => $family->id,
                'is_custom' => true,
                'is_skipped' => (bool) ($data['is_skipped'] ?? $current['is_skipped']),
            ],
        );

        return $this->itemsFor($family, $year, $month, withSkipped: true, kind: $item->kind)->firstWhere('id', $item->id);
    }

    /** Bỏ sửa riêng → theo cài đặt chung. Chỉ cho tháng hiện tại/tương lai (tháng đã qua giữ bản chốt). */
    public function resetMonth(RecurringExpense $item, int $year, int $month): void
    {
        $family = Family::findOrFail($item->family_id);
        if ($this->isPast($family, $year, $month)) {
            throw ValidationException::withMessages(['period' => 'Tháng đã qua được chốt theo cài đặt lúc đó; chỉ sửa riêng được.']);
        }
        RecurringExpenseMonth::where('recurring_expense_id', $item->id)
            ->whereDate('period', RecurringExpense::periodKey($year, $month))->delete();
    }

    /** Tháng (năm, tháng) trước tháng tài chính hiện tại. */
    public function isPast(Family $family, int $year, int $month): bool
    {
        [$cy, $cm] = $family->periodOf(now());

        return $year * 12 + $month < $cy * 12 + $cm;
    }

    /** Chốt các khoản cố định của một tháng đã qua theo cài đặt hiện có (chỉ tạo bản còn thiếu). */
    private function freezeMonth(Family $family, int $year, int $month): void
    {
        $key = RecurringExpense::periodKey($year, $month);
        $missing = $family->recurringExpenses()->activeIn($year, $month)
            ->whereNotIn('id', RecurringExpenseMonth::where('family_id', $family->id)->whereDate('period', $key)->select('recurring_expense_id'))
            ->get();
        foreach ($missing as $t) {
            $this->snapshot($t, $key);
        }
    }

    /** Chốt tất cả các tháng đã qua của một khoản (trước khi sửa/ngừng cài đặt chung). */
    private function freezePast(RecurringExpense $item): void
    {
        $family = Family::findOrFail($item->family_id);
        [$cy, $cm] = $family->periodOf(now());
        $m = CarbonImmutable::parse($item->start_period)->startOfMonth();
        $stop = CarbonImmutable::create($cy, $cm, 1)->subMonth();
        if ($item->end_period && $item->end_period->lessThan($stop)) {
            $stop = CarbonImmutable::parse($item->end_period)->startOfMonth();
        }
        $have = RecurringExpenseMonth::where('recurring_expense_id', $item->id)->pluck('period')
            ->map(fn ($p) => CarbonImmutable::parse($p)->toDateString())->flip();
        for (; $m->lessThanOrEqualTo($stop); $m = $m->addMonth()) {
            if (! isset($have[$m->toDateString()])) {
                $this->snapshot($item, $m->toDateString());
            }
        }
    }

    private function snapshot(RecurringExpense $t, string $key): void
    {
        RecurringExpenseMonth::firstOrCreate(
            ['recurring_expense_id' => $t->id, 'period' => $key],
            $t->only(self::MONTH_FIELDS) + ['family_id' => $t->family_id],
        );
    }

    /** Tích "Đã thanh toán" khoản cố định của tháng: thanh toán khoản đã nhập, hoặc tạo mới rồi thanh toán. */
    public function pay(RecurringExpense $item, int $year, int $month, array $data = []): Transaction
    {
        $family = Family::findOrFail($item->family_id);
        $key = RecurringExpense::periodKey($year, $month);
        $eff = $this->itemsFor($family, $year, $month, kind: $item->kind)->firstWhere('id', $item->id);
        if (! $eff) {
            throw ValidationException::withMessages(['period' => 'Khoản cố định không áp dụng cho tháng này.']);
        }
        if ($item->kind === 'income') {
            return $this->receive($family, $item, $eff, $key, $year, $month, $data);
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

        $method = $data['payment_method'] ?? $eff['payment_method'];
        [$tx] = $this->transactions->create($family, [
            'kind' => 'expense',
            'expense_nature' => 'consumption',
            'category_id' => $eff['category_id'],
            'transaction_date' => $data['transaction_date'] ?? $this->dueDate($family, $eff['day_of_month'], $year, $month)->toDateString(),
            'amount' => $data['amount'] ?? $eff['amount'],
            'description' => $eff['name'],
            'payment_method' => $method,
            'financial_account_id' => $data['financial_account_id'] ?? $eff['financial_account_id'],
            'credit_card_id' => $data['credit_card_id'] ?? $eff['credit_card_id'],
            'note' => $data['note'] ?? null,
            'recurring_expense_id' => $item->id,
            'recurring_period' => $key,
            'paid' => true,
            'deduct_account' => $deductAccount,
            'deduct_remaining' => $deductRemaining,
        ]);

        return $tx;
    }

    /** Tích "Đã nhận" thu cố định: ghi nhận khoản thu của tháng (tài khoản tăng). */
    private function receive(Family $family, RecurringExpense $item, array $eff, string $key, int $year, int $month, array $data): Transaction
    {
        $existing = $item->transactions()->whereDate('recurring_period', $key)->where('status', '!=', 'cancelled')->first();
        if ($existing?->status === 'confirmed') {
            throw ValidationException::withMessages(['period' => 'Tháng này đã nhận khoản thu này.']);
        }
        if ($existing) {
            return DB::transaction(function () use ($existing, $data) {
                if (isset($data['amount']) && (float) $data['amount'] !== (float) $existing->amount) {
                    $existing = $this->transactions->update($existing, ['amount' => $data['amount']]);
                }

                return $this->transactions->confirm($existing);
            });
        }

        [$tx] = $this->transactions->create($family, [
            'kind' => 'income',
            'category_id' => $eff['category_id'],
            'transaction_date' => $data['transaction_date'] ?? $this->dueDate($family, $eff['day_of_month'], $year, $month)->toDateString(),
            'amount' => $data['amount'] ?? $eff['amount'],
            'description' => $eff['name'],
            'payment_method' => $data['payment_method'] ?? $eff['payment_method'],
            'financial_account_id' => $data['financial_account_id'] ?? $eff['financial_account_id'],
            'note' => $data['note'] ?? null,
            'recurring_expense_id' => $item->id,
            'recurring_period' => $key,
        ]);

        return $tx;
    }

    /**
     * Bỏ tích. Chi: hoàn tài khoản và Còn lại; khoản chi của tháng vẫn được lưu (chưa thanh toán).
     * Thu: hủy khoản thu đã ghi nhận của tháng (tài khoản giảm lại).
     */
    public function unpay(RecurringExpense $item, int $year, int $month): void
    {
        $tx = $item->transactions()->whereDate('recurring_period', RecurringExpense::periodKey($year, $month))
            ->where('status', '!=', 'cancelled')->first();
        if (! $tx) {
            return;
        }
        $item->kind === 'income'
            ? $this->transactions->cancel($tx, 'Bỏ tích "Đã nhận" thu cố định')
            : $this->transactions->unpay($tx);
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
            $income = ($txData['kind'] ?? 'expense') === 'income';
            $item = $this->create($family, [
                'kind' => $income ? 'income' : 'expense',
                'name' => $txData['description'] ?: Category::find($txData['category_id'])?->name ?? ($income ? 'Thu cố định' : 'Chi cố định'),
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
    public function dueDate(Family $family, int $day, int $year, int $month): CarbonImmutable
    {
        [$start, $end] = $family->periodRange($year, $month);
        $first = CarbonImmutable::create($year, $month, 1);
        $date = $first->day(min($day, $first->daysInMonth));
        if ($date->lessThan($start)) {
            $next = $first->addMonth();
            $date = $next->day(min($day, $next->daysInMonth));
        }

        return $date->greaterThan($end) ? $end : $date;
    }

    private function assertRefs(Family|int $family, array $data, string $kind = 'expense'): void
    {
        $fid = $family instanceof Family ? $family->id : $family;
        if (isset($data['category_id']) && ! Category::where('family_id', $fid)->where('type', $kind)->whereKey($data['category_id'])->exists()) {
            throw ValidationException::withMessages(['category_id' => $kind === 'income' ? 'Danh mục thu không hợp lệ.' : 'Danh mục chi không hợp lệ.']);
        }
        $method = $data['payment_method'] ?? 'bank';
        if ($kind === 'income' && $method === 'credit_card') {
            throw ValidationException::withMessages(['payment_method' => 'Thu cố định không nhận qua thẻ tín dụng.']);
        }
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
