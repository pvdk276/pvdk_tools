<?php

namespace App\Services\Finance;

use App\Models\Finance\Asset;
use App\Models\Finance\AssetContribution;
use App\Models\Finance\Category;
use App\Models\Finance\Liability;
use App\Models\Finance\CreditCard;
use App\Models\Finance\CreditCardPayment;
use App\Models\Finance\Family;
use App\Models\Finance\FamilyMember;
use App\Models\Finance\FinancialAccount;
use App\Models\Finance\RecurringExpense;
use App\Models\Finance\RecurringExpenseCheck;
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
 * Loại (kind): expense (chi), income (thu), card (thanh toán thẻ), loan (trả nợ vay), saving (gửi tích lũy).
 * Tích ✓ thẻ/vay/tích lũy ghi giao dịch thật: thanh toán thẻ, trả kỳ vay, gửi thêm tiền vào tài sản tích lũy.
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

    public const KINDS = ['expense', 'income', 'card', 'saving'];

    /**
     * Loại gắn với đối tượng, không theo danh mục thu chi:
     *  - card: kế hoạch thẻ hàng tháng (VD trả góp) — cộng thêm vào chi tiêu của kỳ sao kê; số sao kê là thực tế (PlanObligationService::cards).
     *    Tích "Đã thanh toán" ở tab Thẻ (thanh toán theo sao kê), không tích ở khoản cố định.
     *  - saving: gửi tiền vào tài sản tích lũy.
     * Vay không có khoản cố định: kế hoạch theo lịch trả nợ.
     */
    public const TARGET_KINDS = ['card', 'saving'];

    public function __construct(
        private TransactionService $transactions,
        private LedgerService $ledger,
    ) {}

    /**
     * Ghi nhớ kết quả đọc (itemsFor / forPeriod) trong một request GET: báo cáo gọi lại cùng tháng rất nhiều lần.
     * Request ghi (POST/PUT/…) không ghi nhớ để luôn đọc số mới sau khi sửa. null = tự động; true/false = ép (tinker).
     */
    public static ?bool $memoize = null;

    /** @var array<string, mixed> */
    private static array $memo = [];

    private static function remember(string $key, \Closure $fn): mixed
    {
        $on = self::$memoize ?? (! app()->runningInConsole() && request()->isMethodSafe());
        if (! $on) {
            return $fn();
        }

        return self::$memo[$key] ??= $fn();
    }

    public static function flushMemo(): void
    {
        self::$memo = [];
    }

    /** whereIn với danh sách rỗng → bỏ qua truy vấn (luôn rỗng). */
    private static function byIds(string $model, $ids, array $columns, bool $withTrashed = false): Collection
    {
        $ids = collect($ids)->filter()->unique()->values();
        if ($ids->isEmpty()) {
            return collect();
        }
        $q = $withTrashed ? $model::withTrashed() : $model::query();

        return $q->whereIn('id', $ids)->get($columns)->keyBy('id');
    }

    /** Chuẩn hóa tài khoản/thẻ theo loại và hình thức. */
    private function normalizeRefs(string $kind, array $v): array
    {
        if (in_array($kind, self::TARGET_KINDS, true)) {
            $v['payment_method'] = 'bank';
            $v['category_id'] = null;
            if ($kind !== 'card') {
                $v['credit_card_id'] = null;
            }

            return $v;
        }
        if (($v['payment_method'] ?? 'bank') === 'credit_card') {
            $v['financial_account_id'] = null;
        } else {
            $v['credit_card_id'] = null;
        }

        return $v;
    }

    public function create(Family $family, array $data): RecurringExpense
    {
        $kind = in_array($data['kind'] ?? 'expense', self::KINDS, true) ? ($data['kind'] ?? 'expense') : 'expense';
        $data = $this->transferRefs($family, $kind, $data);
        $data = $this->normalizeRefs($kind, $data + ['payment_method' => 'bank']);
        $this->assertRefs($family, $data, $kind);
        $assignee = $this->assertAssignee($family, $kind, $data['assignee_id'] ?? null);
        if (! in_array($kind, self::TARGET_KINDS, true) && empty($data['category_id'])) {
            throw ValidationException::withMessages(['category_id' => 'Vui lòng chọn danh mục.']);
        }
        [$y, $m] = isset($data['start_year'], $data['start_month'])
            ? [(int) $data['start_year'], (int) $data['start_month']]
            : $family->periodOf(now());
        $start = RecurringExpense::periodKey($y, $m);
        $end = $this->endPeriod($data, $start);

        return $family->recurringExpenses()->create([
            'kind' => $kind,
            'name' => $data['name'],
            'category_id' => $data['category_id'] ?? null,
            'amount' => $data['amount'],
            'payment_method' => $data['payment_method'] ?? 'bank',
            'financial_account_id' => $data['financial_account_id'] ?? null,
            'credit_card_id' => $data['credit_card_id'] ?? null,
            'liability_id' => null,
            'asset_id' => $kind === 'saving' ? ($data['asset_id'] ?? null) : null,
            'day_of_month' => $data['day_of_month'] ?? 1,
            'start_period' => $start,
            'end_period' => $end,
            'note' => $data['note'] ?? null,
            'assignee_id' => $assignee,
            'details' => $data['details'] ?? null,
            'to_account_id' => $data['to_account_id'] ?? null,
            'to_credit_card_id' => $data['to_credit_card_id'] ?? null,
            'receiver_id' => $data['receiver_id'] ?? null,
        ]);
    }

    /**
     * Chi cố định là chuyển tiền (có tài khoản / thẻ nhận): danh mục "Chuyển tiền", nguồn là tài khoản tiền.
     * Gửi to_account_id / to_credit_card_id rỗng cả hai → khoản chi thường.
     */
    private function transferRefs(Family|int $family, string $kind, array $data, ?RecurringExpense $item = null): array
    {
        $keys = ['to_account_id', 'to_credit_card_id', 'receiver_id'];
        if (! collect($keys)->contains(fn ($k) => array_key_exists($k, $data)) && ! $item?->isTransfer()) {
            return $data;
        }
        $f = $family instanceof Family ? $family : Family::findOrFail($family);
        $toAccount = array_key_exists('to_account_id', $data) ? $data['to_account_id'] : $item?->to_account_id;
        $toCard = array_key_exists('to_credit_card_id', $data) ? $data['to_credit_card_id'] : $item?->to_credit_card_id;
        if ($kind !== 'expense' || (empty($toAccount) && empty($toCard))) {
            return array_merge($data, ['to_account_id' => null, 'to_credit_card_id' => null, 'receiver_id' => null]);
        }
        if (! empty($toCard)) {
            $toAccount = null;
            if (! CreditCard::where('family_id', $f->id)->whereKey($toCard)->exists()) {
                throw ValidationException::withMessages(['to_credit_card_id' => 'Thẻ nhận không hợp lệ.']);
            }
        } elseif (! FinancialAccount::where('family_id', $f->id)->whereKey($toAccount)->exists()) {
            throw ValidationException::withMessages(['to_account_id' => 'Tài khoản nhận không hợp lệ.']);
        }
        $source = $data['financial_account_id'] ?? $item?->financial_account_id;
        $account = FinancialAccount::where('family_id', $f->id)->find($source);
        if (! $account) {
            throw ValidationException::withMessages(['financial_account_id' => 'Chọn tài khoản chuyển đi.']);
        }
        $receiver = array_key_exists('receiver_id', $data) ? $data['receiver_id'] : $item?->receiver_id;
        $receiver = $this->transactions->assertMember($f, $receiver);
        $sender = array_key_exists('assignee_id', $data) ? $data['assignee_id'] : $item?->assignee_id;
        if ($toAccount && (int) $toAccount === (int) $account->id && (int) ($receiver ?? $sender) === (int) $sender) {
            throw ValidationException::withMessages(['to_account_id' => 'Tài khoản chuyển và nhận phải khác nhau.']);
        }

        return array_merge($data, [
            'to_account_id' => $toAccount ?: null,
            'to_credit_card_id' => $toCard ?: null,
            'receiver_id' => $receiver,
            'financial_account_id' => $account->id,
            'payment_method' => in_array($account->type, ['cash', 'bank', 'ewallet'], true) ? $account->type : 'bank',
            'credit_card_id' => null,
            'category_id' => $this->transactions->transferCategory($f, 'expense'),
        ]);
    }

    /** Người phụ trách (chỉ thu/chi) phải là thành viên gia đình; trống = kế hoạch chung. */
    public function assertAssignee(Family|int $family, string $kind, $id): ?int
    {
        if (empty($id) || ! in_array($kind, ['expense', 'income'], true)) {
            return null;
        }
        $fid = $family instanceof Family ? $family->id : $family;
        if (! FamilyMember::where('family_id', $fid)->where('member_id', $id)->exists()) {
            throw ValidationException::withMessages(['assignee_id' => 'Thành viên không thuộc gia đình.']);
        }

        return (int) $id;
    }

    /** Sửa cài đặt chung: chốt các tháng trước trước khi sửa → chỉ áp dụng từ tháng hiện tại trở đi. */
    public function update(RecurringExpense $item, array $data): RecurringExpense
    {
        $fields = ['category_id', 'payment_method', 'financial_account_id', 'credit_card_id', 'liability_id', 'asset_id'];
        $data = $this->transferRefs($item->family_id, $item->kind, $data, $item);
        $merged = $this->normalizeRefs($item->kind, $data + $item->only($fields));
        $this->assertRefs($item->family_id, $merged, $item->kind);
        $this->freezePast($item);
        $values = collect($data)->only([
            'name', 'category_id', 'amount', 'payment_method', 'financial_account_id', 'credit_card_id', 'day_of_month', 'note',
            'liability_id', 'asset_id', 'details', 'to_account_id', 'to_credit_card_id', 'receiver_id',
        ])->all();
        if (array_key_exists('assignee_id', $data)) {
            $values['assignee_id'] = $this->assertAssignee($item->family_id, $item->kind, $data['assignee_id']);
        }
        $values = array_intersect_key($this->normalizeRefs($item->kind, $values + $item->only(['payment_method'])), $values);
        // Thời hạn: gửi end_year/end_month = null → không thời hạn.
        if (array_key_exists('end_year', $data) || array_key_exists('end_month', $data)) {
            $values['end_period'] = $this->endPeriod($data, $item->start_period->toDateString());
            if ($values['end_period']) {
                RecurringExpenseMonth::where('recurring_expense_id', $item->id)
                    ->whereDate('period', '>', $values['end_period'])->delete();
            }
        }
        $item->update($values);

        return $item->fresh(['category', 'account', 'creditCard', 'liability:id,name', 'asset:id,name']);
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

    /**
     * Xóa khoản cố định.
     *  - Chưa từng thực hiện (không có giao dịch / thanh toán / gửi tích lũy nào) → xóa hẳn khỏi mọi tháng.
     *  - Đã có thực hiện → giữ lịch sử các tháng trước (và tháng hiện tại nếu tháng này đã thực hiện),
     *    bỏ khỏi các tháng còn lại. Giao dịch đã ghi không bị xóa.
     */
    public function delete(RecurringExpense $item): void
    {
        $family = Family::findOrFail($item->family_id);
        [$cy, $cm] = $family->periodOf(now());
        $key = RecurringExpense::periodKey($cy, $cm);
        $records = fn () => collect([Transaction::class, AssetContribution::class,
            \App\Models\Finance\CreditCardPayment::class, \App\Models\Finance\LiabilityPayment::class])
            ->map(fn ($m) => $m::where('recurring_expense_id', $item->id)->where('status', '!=', 'cancelled'));

        DB::transaction(function () use ($item, $records, $key, $cy, $cm) {
            if (! $records()->contains(fn ($q) => $q->exists())) {
                RecurringExpenseMonth::where('recurring_expense_id', $item->id)->delete();
                RecurringExpenseCheck::where('recurring_expense_id', $item->id)->delete();
                $item->delete();

                return;
            }
            $this->freezePast($item);
            $keepCurrent = $records()->contains(fn ($q) => $q->whereDate('recurring_period', $key)->exists());
            if ($keepCurrent) {
                $this->snapshot($item, $key);
            }
            RecurringExpenseMonth::where('recurring_expense_id', $item->id)
                ->whereDate('period', $keepCurrent ? '>' : '>=', $key)->delete();
            $item->update(['end_period' => CarbonImmutable::create($cy, $cm, 1)->subMonths($keepCurrent ? 0 : 1)->toDateString()]);
            $item->delete();
        });
    }

    /** Danh sách khoản cố định của tháng (theo dữ liệu riêng của tháng) kèm trạng thái đã chi. */
    public function forPeriod(Family $family, int $year, int $month, string $kind = 'expense'): array
    {
        return self::remember("period:{$family->id}:{$year}:{$month}:{$kind}",
            fn () => $this->computeForPeriod($family, $year, $month, $kind));
    }

    private function computeForPeriod(Family $family, int $year, int $month, string $kind): array
    {
        $key = RecurringExpense::periodKey($year, $month);
        $items = $this->itemsFor($family, $year, $month, withSkipped: true, kind: $kind);
        $active = $items->where('is_skipped', false);

        // Một khoản cố định có thể có nhiều giao dịch con trong tháng (nhập từ màn giao dịch, chọn khoản cha).
        $entered = $this->doneRecords($kind, $items->pluck('id')->all(), $key)->groupBy('recurring_expense_id');
        // Chi: đã tích "Đã thanh toán". Thu: đã ghi nhận là đã nhận. Thẻ/vay/tích lũy: đã ghi giao dịch.
        $isDone = fn ($t) => $t->status === 'confirmed' && ($kind !== 'expense' || $t->paid_at !== null);
        // Thu/chi: mục cha chỉ tích khi người dùng tích chính nó (tích giao dịch con không làm mục cha tự tích).
        $checks = in_array($kind, ['expense', 'income'], true)
            ? ($items->isEmpty() ? collect() : RecurringExpenseCheck::whereIn('recurring_expense_id', $items->pluck('id'))->whereDate('period', $key)
                ->get()->keyBy('recurring_expense_id'))
            : null;

        $list = $items->map(function (array $r) use ($entered, $isDone, $family, $year, $month, $checks) {
            $recs = $entered[$r['id']] ?? collect();
            $done = $recs->filter($isDone);
            $paid = $checks !== null ? isset($checks[$r['id']]) : $done->isNotEmpty() && $done->count() === $recs->count();

            return $r + [
                'due_date' => $this->dueDate($family, $r['day_of_month'], $year, $month)->toDateString(),
                'paid' => $paid,
                'entered' => $recs->isNotEmpty(),
                // Thực tế = số đã ghi nhận (nhập từ kế hoạch); đã xác nhận thanh toán/đã nhận = khi tích.
                'actual' => round((float) $recs->sum(fn ($t) => $this->recordView($t)['amount']), 2),
                'confirmed_amount' => round((float) $done->sum(fn ($t) => $this->recordView($t)['amount']), 2),
                'pending_count' => $recs->count() - $done->count(),
                'entries_count' => $recs->count(),
                'entries' => $recs->map(fn ($t) => $this->recordView($t))->values(),
                'transaction' => $recs->isNotEmpty() ? $this->recordView($recs->first()) : null,
            ];
        })->values();
        $paidRecs = $entered->flatten(1)->filter($isDone);

        return [
            'kind' => $kind,
            'items' => $list,
            'planned_total' => round((float) $active->sum('amount'), 2),
            'paid_total' => round((float) $paidRecs->sum(fn ($t) => $this->recordView($t)['amount']), 2),
            // Thẻ/vay/tích lũy: các khoản thực hiện thêm trong tháng (không theo khoản cố định).
            'extra' => $kind === 'saving' ? $this->extraRecords($family, $kind, $year, $month) : null,
            'paid_count' => $list->where('paid', true)->count(),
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
        return self::remember('items:'.$family->id.':'.$year.':'.$month.':'.(int) $withSkipped.':'.($kind ?? '*'),
            fn () => $this->computeItemsFor($family, $year, $month, $withSkipped, $kind));
    }

    private function computeItemsFor(Family $family, int $year, int $month, bool $withSkipped, ?string $kind): Collection
    {
        $key = RecurringExpense::periodKey($year, $month);
        // Dữ liệu gốc của tháng (mọi loại) đọc một lần, lọc loại trong PHP.
        [$rows, $all] = self::remember("raw:{$family->id}:{$key}", function () use ($family, $year, $month, $key) {
            if ($this->isPast($family, $year, $month)) {
                $this->freezeMonth($family, $year, $month);
            }
            $rows = RecurringExpenseMonth::where('family_id', $family->id)->whereDate('period', $key)->get()
                ->keyBy('recurring_expense_id');
            $templates = RecurringExpense::withTrashed()->where('family_id', $family->id)
                ->where(fn ($q) => $q->whereIn('id', $rows->keys())
                    ->orWhere(fn ($q) => $q->whereNull('deleted_at')->activeIn($year, $month)))
                ->get()->keyBy('id');

            return [$rows, $templates];
        });
        $templates = $kind ? $all->where('kind', $kind) : $all;

        $items = $templates->map(function (RecurringExpense $t) use ($rows) {
            $row = $rows[$t->id] ?? null;
            $src = $row ?? $t;

            return collect(self::MONTH_FIELDS)->mapWithKeys(fn ($f) => [$f => $src->{$f}])->all() + [
                'id' => $t->id,
                'kind' => $t->kind,
                'liability_id' => $t->liability_id,
                'asset_id' => $t->asset_id,
                'assignee_id' => $t->assignee_id,
                'details' => $t->details,
                'to_account_id' => $t->to_account_id,
                'to_credit_card_id' => $t->to_credit_card_id,
                'receiver_id' => $t->receiver_id,
                'is_transfer' => $t->isTransfer(),
                'amount' => round((float) $src->amount, 2),
                'start_period' => $t->start_period?->toDateString(),
                'end_period' => $t->end_period?->toDateString(),
                'month_id' => $row?->id,
                'is_frozen' => $row !== null,
                'is_custom' => (bool) ($row?->is_custom ?? false),
                'is_skipped' => (bool) ($row?->is_skipped ?? false),
            ];
        })->filter(fn ($i) => $withSkipped || ! $i['is_skipped']);

        $cats = self::byIds(Category::class, $items->pluck('category_id'), ['id', 'name']);
        $accs = self::byIds(FinancialAccount::class, $items->pluck('financial_account_id')->merge($items->pluck('to_account_id')), ['id', 'name', 'type']);
        $cards = self::byIds(CreditCard::class, $items->pluck('credit_card_id')->merge($items->pluck('to_credit_card_id')), ['id', 'card_name']);
        $loans = self::byIds(Liability::class, $items->pluck('liability_id'), ['id', 'name']);
        $assets = self::byIds(Asset::class, $items->pluck('asset_id'), ['id', 'name', 'asset_type', 'assignee_id'], withTrashed: true);
        // Gửi tích lũy chưa giao ai: thuộc người được giao tài sản.
        $items = $items->map(fn ($i) => $i['kind'] === 'saving' && $i['assignee_id'] === null && $i['asset_id']
            ? array_merge($i, ['assignee_id' => $assets[$i['asset_id']]?->assignee_id]) : $i);

        $items = $items->map(fn ($i) => $i + [
            'category' => $cats[$i['category_id']] ?? null,
            'account' => $accs[$i['financial_account_id']] ?? null,
            'credit_card' => $cards[$i['credit_card_id']] ?? null,
            'to_account' => $accs[$i['to_account_id']] ?? null,
            'to_credit_card' => $cards[$i['to_credit_card_id']] ?? null,
            'liability' => $loans[$i['liability_id']] ?? null,
            'asset' => $assets[$i['asset_id']] ?? null,
        ]);
        if ($kind === 'income') {
            $items = $items->concat($this->transferIncomeItems($family, $year, $month, $withSkipped));
        }

        return $items->sortBy([['day_of_month', 'asc'], ['id', 'asc']])->values();
    }

    /**
     * Bên nhận của chuyển tiền cố định, dạng khoản thu kế hoạch của người nhận (cùng id với khoản chuyển):
     * giao cho người nhận (assignee_id = receiver), sender_id = người chuyển, transfer_side = in.
     * Sửa / tích / bỏ tích vẫn thao tác trên khoản chuyển tiền gốc (áp dụng cho cả hai bên).
     */
    public function transferIncomeItems(Family $family, int $year, int $month, bool $withSkipped = false): Collection
    {
        $out = $this->itemsFor($family, $year, $month, $withSkipped, 'expense')->where('is_transfer', true);
        if ($out->isEmpty()) {
            return collect();
        }
        // Chỉ tra cứu (không tạo mới trong lúc đọc): danh mục thu "Chuyển tiền" có sẵn từ lần chuyển đầu tiên.
        $cat = Category::where('family_id', $family->id)->where('type', 'income')
            ->where('name', TransactionService::TRANSFER_CATEGORY)->first(['id', 'name']);

        return $out->map(fn ($i) => array_merge($i, [
            'transfer_side' => 'in',
            'sender_id' => $i['assignee_id'],
            'assignee_id' => $i['receiver_id'] ?? $i['assignee_id'],
            'category_id' => $cat?->id,
            'category' => $cat,
        ]))->values();
    }

    /** Sửa riêng một tháng (kể cả tháng đã qua); không ảnh hưởng cài đặt chung và các tháng khác. */
    public function updateMonth(RecurringExpense $item, int $year, int $month, array $data): array
    {
        $family = Family::findOrFail($item->family_id);
        $current = $this->itemsFor($family, $year, $month, withSkipped: true, kind: $item->kind)->firstWhere('id', $item->id);
        if (! $current) {
            throw ValidationException::withMessages(['period' => 'Khoản cố định không áp dụng cho tháng này.']);
        }
        // Chỉ bỏ qua / khôi phục: không tính là sửa riêng; khôi phục tháng chưa qua → theo lại cài đặt chung.
        if (collect($data)->only(self::MONTH_FIELDS)->isEmpty() && array_key_exists('is_skipped', $data)) {
            $key = RecurringExpense::periodKey($year, $month);
            $row = RecurringExpenseMonth::where('recurring_expense_id', $item->id)->whereDate('period', $key)->first();
            $skip = (bool) $data['is_skipped'];
            if ($row && ! $skip && ! $row->is_custom && ! $this->isPast($family, $year, $month)) {
                $row->delete();
            } elseif ($row) {
                $row->update(['is_skipped' => $skip]);
            } elseif ($skip) {
                RecurringExpenseMonth::create(collect($current)->only(self::MONTH_FIELDS)->all() + [
                    'recurring_expense_id' => $item->id,
                    'period' => $key,
                    'family_id' => $family->id,
                    'is_custom' => false,
                    'is_skipped' => true,
                ]);
            }

            return $this->itemsFor($family, $year, $month, withSkipped: true, kind: $item->kind)->firstWhere('id', $item->id);
        }

        $values = collect($current)->only(self::MONTH_FIELDS)->merge(collect($data)->only(self::MONTH_FIELDS))->all();
        $values = $this->normalizeRefs($item->kind, $values);
        $this->assertRefs($family, $values + $item->only(['liability_id', 'asset_id']), $item->kind);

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

    /**
     * Sửa từ tháng (năm, tháng) trở đi: cài đặt chung lấy giá trị mới; các tháng trước giữ nguyên số cũ.
     *  - Tháng trước tháng này (đã qua, hoặc từ tháng hiện tại đến trước tháng này) được chốt theo giá trị cũ.
     *  - Từ tháng này trở đi: bỏ sửa riêng để theo giá trị mới; tháng đã qua / tháng đang bỏ qua thì cập nhật bản chốt.
     */
    public function updateFromMonth(RecurringExpense $item, int $year, int $month, array $data): array
    {
        $family = Family::findOrFail($item->family_id);
        if (! $this->itemsFor($family, $year, $month, withSkipped: true, kind: $item->kind)->firstWhere('id', $item->id)) {
            throw ValidationException::withMessages(['period' => 'Khoản cố định không áp dụng cho tháng này.']);
        }
        $key = RecurringExpense::periodKey($year, $month);

        DB::transaction(function () use ($item, $family, $year, $month, $key, $data) {
            $this->freezePast($item);
            // Tháng hiện tại → trước tháng đang sửa (khi sửa tháng tương lai): giữ giá trị cũ.
            [$cy, $cm] = $family->periodOf(now());
            for ($k = $cy * 12 + $cm; $k < $year * 12 + $month; $k++) {
                $y = intdiv($k - 1, 12);
                $m = $k - $y * 12;
                $p = RecurringExpense::periodKey($y, $m);
                if ($item->start_period->toDateString() <= $p) {
                    $this->snapshot($item, $p);
                    RecurringExpenseMonth::where('recurring_expense_id', $item->id)->whereDate('period', $p)->update(['is_custom' => true]);
                }
            }

            $item = $this->update($item, collect($data)->only(self::MONTH_FIELDS)->all());
            $values = $item->only(self::MONTH_FIELDS);
            foreach (RecurringExpenseMonth::where('recurring_expense_id', $item->id)->whereDate('period', '>=', $key)->get() as $row) {
                $p = CarbonImmutable::parse($row->period);
                if ($row->is_skipped || $this->isPast($family, $p->year, $p->month)) {
                    $row->update($values + ['is_custom' => ! $row->is_skipped]);
                } else {
                    $row->delete();
                }
            }
        });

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
    public function pay(RecurringExpense $item, int $year, int $month, array $data = []): mixed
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
        if (in_array($item->kind, self::TARGET_KINDS, true)) {
            return $this->payTarget($family, $item, $eff, $key, $year, $month, $data);
        }
        if ($item->isTransfer()) {
            $this->assertTransferSender($item->assignee_id);

            return $this->payTransfer($family, $item, $eff, $key, $year, $month, $data);
        }
        $deductAccount = true; // tích "Đã thanh toán" luôn trừ ví
        $deductRemaining = (bool) ($data['deduct_remaining'] ?? true);
        // "Chỉ ghi nhận số thực tế" (record_only, hoặc deduct_account = false ở bản app cũ): lưu số thực tế,
        // chưa thanh toán, chưa trừ ví; tích "Đã thanh toán" sau mới trừ.
        $recordOnly = (bool) ($data['record_only'] ?? ! ($data['deduct_account'] ?? true));
        $this->assertNotChecked($item, $key, 'Tháng này đã tích thanh toán khoản chi này.');
        $all = $item->transactions()->whereDate('recurring_period', $key)->where('status', '!=', 'cancelled')->orderBy('id')->get();
        $pending = $all->whereNull('paid_at')->values();
        $card = ($data['payment_method'] ?? $eff['payment_method']) === 'credit_card';
        if ($recordOnly && ! $card && ($pending->isNotEmpty() || $all->isEmpty())) {
            return $this->recordActual($family, $item, $eff, $key, $year, $month, $data, $pending);
        }

        return DB::transaction(function () use ($family, $item, $eff, $key, $year, $month, $data, $all, $pending, $deductAccount, $deductRemaining, $card) {
            $paid = [];
            if ($pending->isNotEmpty()) {
                // Đã có giao dịch (con) ghi nhận: thanh toán các giao dịch còn chờ.
                foreach ($pending as $tx) {
                    if ($tx->status === 'draft') {
                        $tx = $this->transactions->confirm($tx);
                    }
                    if ($pending->count() === 1 && isset($data['amount']) && (float) $data['amount'] !== (float) $tx->amount) {
                        $tx = $this->transactions->update($tx, ['amount' => $data['amount']]);
                    }
                    $paid[] = $this->transactions->pay($tx, $deductAccount, $deductRemaining);
                }
            } elseif ($all->isEmpty()) {
                [$paid[]] = $this->transactions->create($family, [
                    'kind' => 'expense',
                    'expense_nature' => 'consumption',
                    'category_id' => $eff['category_id'],
                    'transaction_date' => $data['transaction_date'] ?? $this->dueDate($family, $eff['day_of_month'], $year, $month)->toDateString(),
                    'amount' => $data['amount'] ?? $eff['amount'],
                    'description' => $eff['name'],
                    'payment_method' => $data['payment_method'] ?? $eff['payment_method'],
                    'financial_account_id' => $data['financial_account_id'] ?? $eff['financial_account_id'],
                    'credit_card_id' => $data['credit_card_id'] ?? $eff['credit_card_id'],
                    'note' => $data['note'] ?? null,
                    'recurring_expense_id' => $item->id,
                    'performed_by' => $item->assignee_id, // thực hiện = người phụ trách (trống → người nhập)
                    'recurring_period' => $key,
                    'paid' => true,
                    'deduct_account' => $deductAccount,
                    'deduct_remaining' => $deductRemaining,
                ]);
            }
            // Các giao dịch con đều đã thanh toán riêng: chỉ tích mục cha.
            $this->check($item, $key, $paid);
            if ($card) {
                $this->keepPeriod($paid, $key);
                $this->payCardFromCash($family, $item, $eff, $key, $year, $month, $data);
            }

            return end($paid) ?: $all->last();
        });
    }

    /** Tích tháng nào thì giao dịch thuộc tháng đó, kể cả quẹt thẻ sau ngày chốt (mặc định đẩy sang tháng sau). */
    private function keepPeriod(array $txs, string $key): void
    {
        foreach (array_filter($txs) as $tx) {
            if ($tx->payment_method === 'credit_card' && $tx->recurring_period?->toDateString() !== $key) {
                $tx->update(['recurring_period' => $key]);
            }
        }
    }

    /** Tích khoản chi cố định trả bằng thẻ: tự động trả thẻ từ ví tiền mặt đúng số đã chi. */
    private function payCardFromCash(Family $family, RecurringExpense $item, array $eff, string $key, int $year, int $month, array $data): void
    {
        // Đã tích thanh toán thẻ ở Kế hoạch → Thẻ (gồm cả khoản này): không trả lần nữa.
        $paidInPlan = CreditCardPayment::where('credit_card_id', $eff['credit_card_id'])->whereNull('recurring_expense_id')
            ->whereDate('recurring_period', $key)->where('status', 'confirmed')->exists();
        if ($paidInPlan) {
            return;
        }
        [$start, $end] = $family->periodRange($year, $month);
        $date = CarbonImmutable::parse($data['transaction_date'] ?? $this->dueDate($family, $eff['day_of_month'], $year, $month));
        app(CreditCardService::class)->payRecurring($item, $key, $this->cashAccount($family, $item->assignee_id)->id,
            $date->max($start)->min($end)->toDateString());
    }

    /** Ví tiền mặt đang dùng: ưu tiên ví của người phụ trách, rồi của người đang tích, rồi ví tiền mặt đầu tiên. */
    private function cashAccount(Family $family, ?int $assigneeId): FinancialAccount
    {
        $cash = $family->accounts()->where('type', 'cash')->where('status', 'active')->orderBy('id')->get();
        $account = ($assigneeId ? $cash->firstWhere('user_id', $assigneeId) : null)
            ?? $cash->firstWhere('user_id', auth()->id()) ?? $cash->first();
        if (! $account) {
            throw ValidationException::withMessages(['financial_account_id' => 'Chưa có ví tiền mặt đang dùng để trả thẻ. Hãy tạo ví loại Tiền mặt.']);
        }

        return $account;
    }

    /**
     * Chuyển tiền: chỉ người chuyển được tích / bỏ tích (tích = trừ tiền tài khoản của người chuyển).
     * Chưa xác định người chuyển → ai cũng được.
     */
    public function assertTransferSender(?int $senderId): void
    {
        if ($senderId && $senderId !== (int) auth()->id()) {
            abort(403, 'Chỉ người chuyển được tích / bỏ tích khoản chuyển tiền này.');
        }
    }

    /** Tích "Đã chuyển" khoản chuyển tiền cố định: tạo cặp chi (người chuyển) + thu (người nhận). */
    private function payTransfer(Family $family, RecurringExpense $item, array $eff, string $key, int $year, int $month, array $data): Transaction
    {
        $this->assertNotChecked($item, $key, 'Tháng này đã tích chuyển khoản này.');
        if ($item->transactions()->whereDate('recurring_period', $key)->where('status', '!=', 'cancelled')->exists()) {
            throw ValidationException::withMessages(['period' => 'Tháng này đã chuyển khoản này.']);
        }

        return DB::transaction(function () use ($family, $item, $eff, $key, $year, $month, $data) {
            $out = app(TransferService::class)->create($family, [
                'transaction_date' => $data['transaction_date'] ?? $this->dueDate($family, $eff['day_of_month'], $year, $month)->toDateString(),
                'amount' => $data['amount'] ?? $eff['amount'],
                'financial_account_id' => $data['financial_account_id'] ?? $eff['financial_account_id'],
                'to_account_id' => $item->to_account_id,
                'to_credit_card_id' => $item->to_credit_card_id,
                'performed_by' => $item->assignee_id,
                'receiver_id' => $item->receiver_id,
                'description' => $eff['name'],
                'note' => $data['note'] ?? null,
                'recurring_expense_id' => $item->id,
                'recurring_period' => $key,
            ]);
            $this->check($item, $key, [$out]);

            return $out;
        });
    }

    /** Chỉ ghi nhận số thực tế của khoản chi cố định trong tháng (chưa thanh toán, chưa trừ ví / Còn lại). */
    private function recordActual(Family $family, RecurringExpense $item, array $eff, string $key, int $year, int $month,
        array $data, \Illuminate\Support\Collection $pending): mixed
    {
        return DB::transaction(function () use ($family, $item, $eff, $key, $year, $month, $data, $pending) {
            if ($pending->isEmpty()) {
                [$tx] = $this->transactions->create($family, [
                    'kind' => 'expense',
                    'expense_nature' => 'consumption',
                    'category_id' => $eff['category_id'],
                    'transaction_date' => $data['transaction_date'] ?? $this->dueDate($family, $eff['day_of_month'], $year, $month)->toDateString(),
                    'amount' => $data['amount'] ?? $eff['amount'],
                    'description' => $eff['name'],
                    'payment_method' => $data['payment_method'] ?? $eff['payment_method'],
                    'financial_account_id' => $data['financial_account_id'] ?? $eff['financial_account_id'],
                    'credit_card_id' => $data['credit_card_id'] ?? $eff['credit_card_id'],
                    'note' => $data['note'] ?? null,
                    'recurring_expense_id' => $item->id,
                    'performed_by' => $item->assignee_id, // thực hiện = người phụ trách (trống → người nhập)
                    'recurring_period' => $key,
                ]);

                return $tx;
            }
            $tx = null;
            foreach ($pending as $tx) {
                if ($tx->status === 'draft') {
                    $tx = $this->transactions->confirm($tx);
                }
                if ($pending->count() === 1 && isset($data['amount']) && (float) $data['amount'] !== (float) $tx->amount) {
                    $tx = $this->transactions->update($tx, ['amount' => $data['amount']]);
                }
            }

            return $tx;
        });
    }

    /** Mục cha đã tích trong tháng → không tích lại. */
    private function assertNotChecked(RecurringExpense $item, string $key, string $message): void
    {
        if (RecurringExpenseCheck::where('recurring_expense_id', $item->id)->whereDate('period', $key)->exists()) {
            throw ValidationException::withMessages(['period' => $message]);
        }
    }

    /** Lưu tích mục cha, kèm các giao dịch được thanh toán/xác nhận bởi lần tích này (để bỏ tích hoàn đúng). */
    private function check(RecurringExpense $item, string $key, array $txs): void
    {
        RecurringExpenseCheck::create([
            'family_id' => $item->family_id,
            'recurring_expense_id' => $item->id,
            'period' => $key,
            'transaction_ids' => array_values(array_map(fn ($t) => $t->id, array_filter($txs))),
            'checked_at' => now(),
        ]);
    }

    /** Tích "Đã nhận" thu cố định: ghi nhận khoản thu của tháng (tài khoản tăng). */
    private function receive(Family $family, RecurringExpense $item, array $eff, string $key, int $year, int $month, array $data): ?Transaction
    {
        $this->assertNotChecked($item, $key, 'Tháng này đã tích nhận khoản thu này.');
        $all = $item->transactions()->whereDate('recurring_period', $key)->where('status', '!=', 'cancelled')->orderBy('id')->get();
        $drafts = $all->where('status', 'draft')->values();

        return DB::transaction(function () use ($family, $item, $eff, $key, $year, $month, $data, $all, $drafts) {
            $done = [];
            if ($drafts->isNotEmpty()) {
                // Đã ghi nhận trước: xác nhận đã nhận các khoản còn chờ.
                foreach ($drafts as $tx) {
                    if ($drafts->count() === 1 && isset($data['amount']) && (float) $data['amount'] !== (float) $tx->amount) {
                        $tx = $this->transactions->update($tx, ['amount' => $data['amount']]);
                    }
                    $done[] = $this->transactions->confirm($tx);
                }
            } elseif ($all->isEmpty()) {
                [$done[]] = $this->transactions->create($family, [
                    'kind' => 'income',
                    'category_id' => $eff['category_id'],
                    'transaction_date' => $data['transaction_date'] ?? $this->dueDate($family, $eff['day_of_month'], $year, $month)->toDateString(),
                    'amount' => $data['amount'] ?? $eff['amount'],
                    'description' => $eff['name'],
                    'payment_method' => $data['payment_method'] ?? $eff['payment_method'],
                    'financial_account_id' => $data['financial_account_id'] ?? $eff['financial_account_id'],
                    'note' => $data['note'] ?? null,
                    'recurring_expense_id' => $item->id,
                    'performed_by' => $item->assignee_id, // thực hiện = người phụ trách (trống → người nhập)
                    'recurring_period' => $key,
                ]);
            }
            $this->check($item, $key, $done);

            return end($done) ?: $all->last();
        });
    }

    /**
     * Bỏ tích. Chi: hoàn tài khoản và Còn lại; khoản chi của tháng vẫn được lưu (chưa thanh toán).
     * Thu: bỏ xác nhận (tài khoản giảm lại), số đã ghi nhận vẫn giữ ở trạng thái chờ.
     * Chỉ áp dụng cho các giao dịch được thanh toán/xác nhận khi tích mục cha.
     */
    public function unpay(RecurringExpense $item, int $year, int $month): void
    {
        if ($item->isTransfer()) {
            $this->assertTransferSender($item->assignee_id);
        }
        if (in_array($item->kind, self::TARGET_KINDS, true)) {
            $rec = $this->doneRecords($item->kind, [$item->id], RecurringExpense::periodKey($year, $month))->first();
            if ($rec) {
                $this->cancelContribution($rec);
            }

            return;
        }
        // Chỉ hoàn các giao dịch do lần tích mục cha thanh toán/xác nhận; giao dịch con tích riêng giữ nguyên.
        $check = RecurringExpenseCheck::where('recurring_expense_id', $item->id)
            ->whereDate('period', RecurringExpense::periodKey($year, $month))->first();
        if (! $check) {
            return;
        }
        DB::transaction(function () use ($check, $item) {
            // Chi bằng thẻ: hủy khoản trả thẻ tự động (hoàn tiền mặt); nợ thẻ và khoản chi vẫn giữ.
            $key = CarbonImmutable::parse($check->period)->toDateString();
            app(CreditCardService::class)->cancelRecurring($item->id, $key);
            foreach (Transaction::whereIn('id', $check->transaction_ids ?? [])->where('status', 'confirmed')->get() as $tx) {
                if ($tx->transfer_pair_id) {
                    app(TransferService::class)->cancel($tx); // chuyển tiền: hủy cả hai bên
                } elseif ($item->kind === 'income') {
                    $this->transactions->unconfirm($tx); // giữ số đã ghi nhận, chỉ bỏ xác nhận
                } elseif ($tx->payment_method === 'credit_card') {
                    $this->keepPeriod([$tx], $key); // tích lại không tạo thêm khoản chi
                } elseif ($tx->paid_at) {
                    $this->transactions->unpay($tx);
                }
            }
            $check->delete();
        });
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
        if (in_array($kind, self::TARGET_KINDS, true)) {
            $this->assertTargetRefs($fid, $data, $kind);

            return;
        }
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

    private function assertTargetRefs(int $fid, array $data, string $kind): void
    {
        if ($kind !== 'card' && (empty($data['financial_account_id'])
            || ! FinancialAccount::where('family_id', $fid)->whereKey($data['financial_account_id'])->exists())) {
            throw ValidationException::withMessages(['financial_account_id' => 'Vui lòng chọn tài khoản trả tiền hợp lệ.']);
        }
        if ($kind === 'card') {
            if (empty($data['credit_card_id']) || ! CreditCard::where('family_id', $fid)->whereKey($data['credit_card_id'])->exists()) {
                throw ValidationException::withMessages(['credit_card_id' => 'Vui lòng chọn thẻ tín dụng hợp lệ.']);
            }

            return;
        }
        if (empty($data['asset_id']) || ! Asset::where('family_id', $fid)->whereKey($data['asset_id'])->exists()) {
            throw ValidationException::withMessages(['asset_id' => 'Vui lòng chọn tài sản tích lũy hợp lệ.']);
        }
    }

    /** Bản ghi đã thực hiện của khoản cố định trong tháng, theo loại. */
    private function doneRecords(string $kind, array $ids, string $key): Collection
    {
        if ($ids === []) {
            return collect();
        }
        $q = $kind === 'saving' ? AssetContribution::query() : Transaction::query();

        return $q->whereIn('recurring_expense_id', $ids)->whereDate('recurring_period', $key)
            // Chuyển tiền cố định gắn cả bên chi lẫn bên thu: thu/chi chỉ lấy bên cùng loại.
            ->when(in_array($kind, ['expense', 'income'], true), fn ($q) => $q->where('kind', $kind))
            ->where('status', '!=', 'cancelled')->orderBy('id')->get();
    }

    /** Dạng chung: số tiền + ngày của bản ghi đã thực hiện. */
    private function recordView($r): array
    {
        return match (true) {
            $r instanceof AssetContribution => ['id' => $r->id, 'amount' => (float) $r->amount, 'transaction_date' => $r->contribution_date->toDateString()],
            default => $r->toArray(),
        };
    }

    /** Tích lũy gửi thêm trong tháng, không gắn khoản cố định. */
    private function extraRecords(Family $family, string $kind, int $year, int $month): array
    {
        [$start, $end] = $family->periodRange($year, $month);
        $range = [$start->toDateString(), $end->toDateString()];
        $rows = AssetContribution::with('asset:id,name')->where('family_id', $family->id)->where('status', 'confirmed')
            // Gửi / rút theo kế hoạch tích lũy lẻ hiện ở chính khoản kế hoạch.
            ->whereNull('recurring_expense_id')->whereNull('plan_item_id')->whereBetween('contribution_date', $range)->get()
            ->map(fn ($p) => ['name' => 'Gửi thêm '.$p->asset?->name] + $this->recordView($p));

        return ['items' => $rows->values()->all(), 'total' => round((float) $rows->sum('amount'), 2)];
    }

    /** Tích ✓ tích lũy: ghi gửi tiền vào tài sản. */
    private function payTarget(Family $family, RecurringExpense $item, array $eff, string $key, int $year, int $month, array $data): mixed
    {
        if ($item->kind === 'card') {
            throw ValidationException::withMessages(['period' => 'Thanh toán thẻ ở tab Thẻ (theo sao kê).']);
        }
        if ($this->doneRecords($item->kind, [$item->id], $key)->isNotEmpty()) {
            throw ValidationException::withMessages(['period' => 'Tháng này đã thực hiện khoản này.']);
        }
        $amount = round((float) ($data['amount'] ?? $eff['amount']), 2);
        $date = $data['transaction_date'] ?? $this->dueDate($family, $eff['day_of_month'], $year, $month)->toDateString();
        $accountId = $data['financial_account_id'] ?? $eff['financial_account_id'];
        $link = ['recurring_expense_id' => $item->id, 'recurring_period' => $key];

        return DB::transaction(function () use ($item, $eff, $amount, $date, $accountId, $link, $data) {
            return $this->contribute(Asset::findOrFail($item->asset_id), $accountId, $amount, $date, $link, $data['note'] ?? $eff['name']);
        });
    }

    /**
     * Gửi thêm tiền vào tài sản tích lũy: tài khoản giảm, giá trị (và giá vốn) tài sản tăng đúng số tiền;
     * ghi một lần định giá để tích lũy các tháng tính đúng.
     * Số âm = rút / giảm (kế hoạch tích lũy lẻ). $post = false: không ghi bút toán tài khoản
     * (tiền đi qua khoản thu/chi gắn với kế hoạch).
     */
    public function contribute(Asset $asset, int $accountId, float $amount, string $date, array $link = [], ?string $note = null,
        bool $post = true): AssetContribution
    {
        $account = FinancialAccount::where('family_id', $asset->family_id)->find($accountId);
        if (! $account) {
            throw ValidationException::withMessages(['financial_account_id' => 'Tài khoản tiền không hợp lệ.']);
        }
        $qty = (float) $asset->quantity;
        if ($qty <= 0 && ! $asset->isPortfolio()) {
            throw ValidationException::withMessages(['asset_id' => 'Tài sản đã bán hết, không gửi thêm được.']);
        }
        if ($amount < 0 && ! $asset->isPortfolio() && -$amount > (float) $asset->current_value + 0.01) {
            throw ValidationException::withMessages(['amount' => 'Số rút vượt giá trị hiện có của '.$asset->name
                .' ('.number_format((float) $asset->current_value, 0, ',', '.').').']);
        }
        $label = $amount < 0 ? 'Rút ' : 'Gửi thêm ';

        return DB::transaction(function () use ($asset, $account, $amount, $date, $link, $note, $qty, $post, $label) {
            if ($asset->isPortfolio()) {
                // Tài khoản chứng khoán: tiền nạp vào mặc định vào phần tiền mặt (rút: lấy từ tiền mặt).
                $portfolio = app(StockPortfolioService::class);
                $portfolio->moveCash($asset, $amount);
                $valuation = $portfolio->sync($asset, $date, ($amount < 0 ? 'Rút tiền ' : 'Nạp tiền ').number_format(abs($amount), 0, ',', '.'));
            } else {
                $per = $amount / $qty;
                $asset->update([
                    'original_unit_price' => round((float) $asset->original_unit_price + $per, 6),
                    'current_unit_price' => round((float) $asset->current_unit_price + $per, 6),
                ]);
                $valuation = $asset->valuations()->create([
                    'valuation_date' => $date,
                    'quantity' => $asset->quantity,
                    'unit_price' => $asset->current_unit_price,
                    'total_value' => $asset->current_value,
                    'note' => $label.number_format(abs($amount), 0, ',', '.'),
                ]);
            }
            $c = AssetContribution::create($link + [
                'family_id' => $asset->family_id,
                'asset_id' => $asset->id,
                'financial_account_id' => $account->id,
                'asset_valuation_id' => $valuation->id,
                'contribution_date' => $date,
                'amount' => $amount,
                'note' => $note,
            ]);
            if ($post) {
                $this->ledger->post($account, -$amount, $date, 'asset_contribution', $c, 'Gửi tích lũy '.$asset->name);
            }

            return $c;
        });
    }

    /** Hoàn tác gửi tích lũy: trả lại tài khoản, giảm giá trị tài sản, xoá lần định giá đã tạo. */
    public function cancelContribution(AssetContribution $c): void
    {
        if ($c->status === 'cancelled') {
            return;
        }
        DB::transaction(function () use ($c) {
            $asset = $c->asset;
            if ($asset->isPortfolio()) {
                $portfolio = app(StockPortfolioService::class);
                $portfolio->moveCash($asset, -(float) $c->amount, 'Tiền mặt không đủ để hoàn tác nạp tiền');
                $this->dropContributionValuation($c);
                $portfolio->sync($asset, now()->toDateString(), 'Hoàn tác nạp tiền');
                $this->ledger->voidFor($c);
                $c->update(['status' => 'cancelled', 'cancelled_at' => now()]);

                return;
            }
            $qty = max((float) $asset->quantity, 1e-9);
            $per = (float) $c->amount / $qty;
            $asset->update([
                'original_unit_price' => round(max(0, (float) $asset->original_unit_price - $per), 6),
                'current_unit_price' => round(max(0, (float) $asset->current_unit_price - $per), 6),
            ]);
            $this->dropContributionValuation($c);
            $this->ledger->voidFor($c);
            $c->update(['status' => 'cancelled', 'cancelled_at' => now()]);
        });
    }

    /** Xoá lần định giá do khoản gửi tạo ra: bỏ liên kết trước (khóa ngoại asset_contributions → asset_valuations). */
    private function dropContributionValuation(AssetContribution $c): void
    {
        $id = $c->asset_valuation_id;
        if (! $id) {
            return;
        }
        AssetContribution::where('asset_valuation_id', $id)->update(['asset_valuation_id' => null]);
        $c->asset_valuation_id = null;
        $c->asset->valuations()->whereKey($id)->delete();
    }
}
