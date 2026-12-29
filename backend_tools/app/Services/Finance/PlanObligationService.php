<?php

namespace App\Services\Finance;

use App\Models\Finance\CreditCard;
use App\Models\Finance\CreditCardPayment;
use App\Models\Finance\Family;
use App\Models\Finance\Liability;
use App\Models\Finance\LiabilityPayment;
use App\Models\Finance\LiabilitySchedule;
use App\Models\Finance\RecurringExpense;
use App\Models\Finance\Transaction;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

/**
 * Kế hoạch Thẻ và Vay của tháng, tự tính (không nhập tay):
 *  - Thẻ có khoản cố định (chi cố định trả bằng thẻ như Chi tiêu thẻ, trả góp; kế hoạch thẻ cố định): kế hoạch = tổng các khoản đó.
 *    Tích khoản ở màn Thu chi tự trả thẻ từ ví tiền mặt → tự tích ở đây.
 *  - Thẻ không có khoản cố định: chi tiêu thực tế của kỳ sao kê có hạn thanh toán rơi vào tháng (chi tháng này, trả tháng sau theo ngày thanh toán thẻ).
 *    Đã có sao kê → số sao kê; chưa có → tổng giao dịch thẻ trong kỳ (tạm tính).
 *  - Vay: gốc + lãi (+ phí) của các kỳ trong lịch trả nợ có ngày đến hạn trong tháng.
 * Tích "Đã thanh toán" ghi giao dịch thật (thanh toán thẻ / trả kỳ vay), gắn recurring_period = tháng;
 * khi đó mới trừ vào Còn lại thực tế.
 */
class PlanObligationService
{
    public function __construct(private CreditCardService $cards, private LoanService $loans) {}

    /** [memberId]: chỉ thẻ do thành viên đó tạo (cùng cách lọc với báo cáo theo thành viên). */
    public function cards(Family $family, int $year, int $month, ?int $memberId = null): array
    {
        [$start, $end] = $family->periodRange($year, $month);
        $key = RecurringExpense::periodKey($year, $month);
        $items = [];
        $svc = app(RecurringExpenseService::class);
        // Kế hoạch thẻ cố định của tháng (loại thẻ, nút + ở tab Thẻ).
        $fixed = $svc->itemsFor($family, $year, $month, kind: 'card')->where('is_skipped', false)->groupBy('credit_card_id');
        // Khoản chi cố định trả bằng thẻ của tháng (VD trả góp qua thẻ): tính vào kế hoạch thẻ của chính tháng đó,
        // không theo kỳ sao kê (chi sau ngày chốt vẫn là kế hoạch của tháng này).
        $cardExpenses = collect($svc->forPeriod($family, $year, $month, 'expense')['items'])
            ->where('is_skipped', false)->where('payment_method', 'credit_card')->whereNotNull('credit_card_id')
            ->groupBy(fn ($i) => (int) $i['credit_card_id']);
        $cardList = $family->creditCards()->when($memberId, fn ($q) => $q->where('user_id', $memberId))->get();
        // Đã tự trả thẻ khi tích khoản chi cố định ở màn Thu chi, theo khoản.
        $autoPaid = CreditCardPayment::where('family_id', $family->id)->where('status', 'confirmed')
            ->whereNotNull('recurring_expense_id')->whereDate('recurring_period', $key)
            ->selectRaw('recurring_expense_id, SUM(amount) as total')->groupBy('recurring_expense_id')->pluck('total', 'recurring_expense_id');
        foreach ($cardList as $card) {
            $plan = collect($fixed->get($card->id) ?? []);
            $expensePlan = collect($cardExpenses->get($card->id) ?? []);
            $fixedInfo = $plan->map(fn ($i) => ['id' => $i['id'], 'name' => $i['name'], 'amount' => $i['amount'], 'kind' => $i['kind']])
                ->values()->all();
            // Mục con kế hoạch của tháng: chi cố định trả bằng thẻ + kế hoạch thẻ cố định.
            $planLines = [
                ...$expensePlan->map(function ($i) use ($autoPaid) {
                    $paid = (float) ($autoPaid[$i['id']] ?? 0); // đã tự trả thẻ khi tích ở màn Thu chi
                    $byCard = (float) collect($i['entries'])->where('payment_method', 'credit_card')->sum('amount');
                    $other = (float) collect($i['entries'])->where('payment_method', '!=', 'credit_card')->whereNotNull('paid_at')->sum('amount');
                    // Đã tích: phần quẹt thẻ chưa trả. Chưa tích (hoặc tích từ trước, chưa ghi trả thẻ): cả khoản.
                    $left = $i['paid'] && ($paid > 0 || $i['entries_count'] > 0)
                        ? $byCard - $paid
                        : max((float) $i['amount'], (float) $i['actual']) - $other - $paid;

                    return [
                        'type' => 'expense', 'id' => $i['id'], 'name' => $i['name'], 'amount' => (float) $i['amount'],
                        'entered' => $left < 0.5, 'due_date' => $i['due_date'], 'details' => $i['details'],
                        'left' => round(max(0, $left), 2), 'paid_amount' => round($paid, 2),
                    ];
                })->values()->all(),
                ...$plan->map(fn ($i) => [
                    'type' => 'card', 'id' => $i['id'], 'name' => $i['name'], 'amount' => (float) $i['amount'],
                    'entered' => false, 'due_date' => null, 'details' => $i['details'], 'left' => (float) $i['amount'], 'paid_amount' => 0.0,
                ])->values()->all(),
            ];
            if ($planLines) {
                $items[] = $this->plannedCard($card, $planLines, $fixedInfo, $key, $start, $end);

                continue;
            }
            // Thẻ không có khoản cố định: kế hoạch = chi tiêu của kỳ sao kê đến hạn trong tháng.
            // Đã trả thẻ ngoài tab Thẻ (VD tích chuyển tiền trả thẻ ở màn Giao dịch): trừ vào số cần thanh toán.
            $direct = $this->directPayments($card, $key, $start, $end);
            foreach ($this->cyclesDueIn($card, $start, $end) as $close) {
                $prevClose = $card->previousStatementDate($close);
                $statement = $card->statements()->whereDate('statement_date', $close)->first();
                $cycleEntries = fn () => $this->cycleEntries($card, $prevClose, $close);
                $amount = $statement ? (float) $statement->statement_amount : (float) $cycleEntries()->sum('amount');
                $payment = CreditCardPayment::where('credit_card_id', $card->id)->whereNull('recurring_expense_id')
                    ->whereDate('recurring_period', $key)->where('status', 'confirmed')->first();
                $paidOutside = $statement && (float) $statement->paid_amount + 0.001 >= (float) $statement->statement_amount && ! $payment;
                // Khoản chi cố định trả bằng thẻ chưa chi, dự kiến rơi vào kỳ này: dùng cho số cần thanh toán.
                $pending = $statement ? [] : $this->plannedCardCharges($family, $card, $prevClose, $close);
                $pendingTotal = round(array_sum(array_column($pending, 'amount')), 2);
                $spent = round(max(0, $amount), 2);
                if ($spent + $pendingTotal <= 0 && ! $payment) {
                    continue;
                }
                $lines = [
                    ['type' => 'spent', 'name' => 'Chi tiêu kỳ '.$prevClose->addDay()->format('d/m').'–'.$close->format('d/m'),
                        'amount' => $spent, 'entered' => true, 'due_date' => null, 'details' => null],
                ];
                $need = round($spent + $pendingTotal, 2); // nợ cần trả của kỳ
                $covered = $payment ? 0.0 : max($direct, (float) ($statement?->paid_amount ?? 0));
                $owed = round(max(0, $need - $covered), 2);
                $left = $owed;
                $paidOutside = $paidOutside || (! $payment && $covered > 0 && $owed < 0.5);
                // Các khoản đã tích hết và kỳ này không nợ gì (chi rơi vào kỳ sau): không còn gì để thanh toán.
                $settled = ! $payment && ! $paidOutside && $owed < 0.5 && $left < 0.5;
                $paid = $payment !== null || $paidOutside || $settled;
                if (! $payment) {
                    $direct = max(0, $direct - $need);
                }
                $items[] = [
                    'credit_card_id' => $card->id,
                    'name' => $card->card_name,
                    'period_start' => $prevClose->addDay()->toDateString(),
                    'statement_date' => $close->toDateString(),
                    'due_date' => $card->dueDateFor($close)->toDateString(),
                    // Số cần thanh toán thẻ (mặc định khi tích): nợ thật của kỳ − đã trả ngoài kế hoạch.
                    'amount' => $paid ? $need : $owed,
                    'left' => $paid ? 0.0 : $left, // phần còn phải thanh toán (dự báo Còn lại)
                    'planned' => $spent,
                    'plan_lines' => $lines,
                    'actual' => $spent, // thực tế = số sao kê (chi tiêu đã quẹt trong kỳ)
                    'fixed_plan' => $fixedInfo,
                    'spent' => $spent, // chi tiêu thực tế trên thẻ trong kỳ
                    'planned_pending' => $pendingTotal,
                    'planned_items' => $pending,
                    'estimated' => $statement === null,
                    'statement_id' => $statement?->id,
                    'paid' => $paid,
                    'paid_outside' => $paidOutside || $settled,
                    'settled' => $settled,
                    'payment' => $payment ? ['id' => $payment->id, 'amount' => (float) $payment->amount,
                        'transaction_date' => $payment->payment_date->toDateString()] : null,
                ];
            }
        }
        $extra = CreditCardPayment::with('card:id,card_name')->where('family_id', $family->id)->where('status', 'confirmed')
            ->when($memberId, fn ($q) => $q->whereIn('credit_card_id', $cardList->pluck('id')))
            ->whereNull('recurring_period')->whereBetween('payment_date', [$start->toDateString(), $end->toDateString()])->get()
            ->map(fn ($p) => ['name' => 'Thanh toán '.$p->card?->card_name, 'amount' => (float) $p->amount,
                'transaction_date' => $p->payment_date->toDateString()]);

        return $this->summary('card', $items, $extra);
    }

    /**
     * Thẻ có khoản cố định trong tháng: kế hoạch = đúng tổng các khoản đó (không cộng chi tiêu của kỳ sao kê).
     * Đã thanh toán khi mọi khoản đã trả thẻ (tích ở màn Thu chi), hoặc tích cả thẻ ở tab Thẻ.
     */
    private function plannedCard(CreditCard $card, array $lines, array $fixedInfo, string $key, CarbonImmutable $start, CarbonImmutable $end): array
    {
        $close = $this->cyclesDueIn($card, $start, $end)[0] ?? null;
        $prevClose = $close ? $card->previousStatementDate($close) : null;
        $statement = $close ? $card->statements()->whereDate('statement_date', $close)->first() : null;
        $payment = CreditCardPayment::where('credit_card_id', $card->id)->whereNull('recurring_expense_id')
            ->whereDate('recurring_period', $key)->where('status', 'confirmed')->first();
        $direct = $this->directPayments($card, $key, $start, $end);
        $left = $payment ? 0.0 : round(max(0, array_sum(array_column($lines, 'left')) - $direct), 2);
        $actual = round(array_sum(array_column($lines, 'paid_amount')) + $direct + (float) ($payment?->amount ?? 0), 2);
        $paid = $payment !== null || $left < 0.5;
        // Quẹt thẻ trong kỳ không thuộc khoản cố định nào: chỉ để xem, không cộng vào kế hoạch.
        $other = $close ? (float) $this->cycleEntries($card, $prevClose, $close)
            ->whereDoesntHave('transaction', fn ($q) => $q->whereNotNull('recurring_expense_id'))->sum('amount') : 0.0;

        return [
            'credit_card_id' => $card->id,
            'name' => $card->card_name,
            'period_start' => $prevClose?->addDay()->toDateString(),
            'statement_date' => $close?->toDateString(),
            'due_date' => $close ? $card->dueDateFor($close)->toDateString()
                : (collect($lines)->pluck('due_date')->filter()->min() ?? $start->toDateString()),
            'amount' => $paid ? $actual : $left, // số cần thanh toán (mặc định khi tích)
            'left' => $left,
            'planned' => round(array_sum(array_column($lines, 'amount')), 2),
            // Đã tích cả thẻ ở tab Thẻ: mọi khoản coi như đã trả.
            'plan_lines' => $payment ? array_map(fn ($l) => ['entered' => true, 'left' => 0.0] + $l, $lines) : $lines,
            'actual' => $actual, // thực tế = số đã trả thẻ
            'fixed_plan' => $fixedInfo,
            'spent' => $actual,
            'other_spent' => round(max(0, $other), 2),
            'planned_pending' => 0.0,
            'planned_items' => [],
            'no_cycle' => $close === null,
            'estimated' => $close !== null && $statement === null,
            'statement_id' => $statement?->id,
            'paid' => $paid,
            'paid_outside' => $paid && ! $payment,
            'settled' => $paid && ! $payment,
            'payment' => $payment ? ['id' => $payment->id, 'amount' => (float) $payment->amount,
                'transaction_date' => $payment->payment_date->toDateString()] : null,
        ];
    }

    /** Chi tiêu trên thẻ trong kỳ (prevClose, close], bỏ các khoản đã tự trả thẻ khi tích ở màn Thu chi. */
    private function cycleEntries(CreditCard $card, CarbonImmutable $prevClose, CarbonImmutable $close)
    {
        return $card->entries()->whereNull('voided_at')->where('entry_type', '!=', 'payment')
            ->whereDate('entry_date', '>', $prevClose)->whereDate('entry_date', '<=', $close)
            ->whereDoesntHave('transaction', fn ($q) => $q->whereExists(fn ($p) => $p->selectRaw('1')->from('credit_card_payments')
                ->whereColumn('credit_card_payments.recurring_expense_id', 'transactions.recurring_expense_id')
                ->whereColumn('credit_card_payments.recurring_period', 'transactions.recurring_period')
                ->where('credit_card_payments.status', 'confirmed')));
    }

    /**
     * Tổng thanh toán thẻ thật của tháng không ghi từ tab Thẻ. Chuyển tiền cố định vào thẻ tính theo tháng kế hoạch
     * của khoản đó; còn lại theo ngày thanh toán.
     */
    private function directPayments(CreditCard $card, string $key, CarbonImmutable $start, CarbonImmutable $end): float
    {
        $linked = fn () => Transaction::where('family_id', $card->family_id)->whereNotNull('credit_card_payment_id')
            ->whereNotNull('recurring_period')->select('credit_card_payment_id');

        return round((float) CreditCardPayment::where('credit_card_id', $card->id)->where('status', 'confirmed')
            ->whereNull('recurring_period')
            ->where(fn ($q) => $q->whereIn('id', $linked()->whereDate('recurring_period', $key))
                ->orWhere(fn ($q) => $q->whereBetween('payment_date', [$start->toDateString(), $end->toDateString()])
                    ->whereNotIn('id', $linked())))
            ->sum('amount'), 2);
    }

    /** @var array<string, array> */
    private array $periodItemsCache = [];

    /**
     * Khoản chi cố định trả bằng thẻ [card], chưa ghi nhận thực tế, có ngày chi dự kiến trong kỳ sao kê (prevClose, close].
     * Ngày chi dự kiến = ngày chi kế hoạch; đã quá ngày mà chưa chi → tính từ hôm nay (rơi vào kỳ đang mở).
     * Đã ghi nhận thực tế thì nợ thẻ theo ngày chi thật (chi sau ngày chốt → kỳ sau), không tính ở đây.
     */
    private function plannedCardCharges(Family $family, CreditCard $card, CarbonImmutable $prevClose, CarbonImmutable $close): array
    {
        $today = CarbonImmutable::today();
        if ($close->lessThan($today)) {
            return []; // kỳ đã chốt
        }
        $from = $prevClose->addDay();
        // Các tháng tài chính giao với kỳ sao kê.
        $periods = [];
        foreach ([...range(0, (int) $from->diffInDays($close), 7), (int) $from->diffInDays($close)] as $offset) {
            $p = $family->periodOf($from->addDays($offset));
            $periods[implode('-', $p)] = $p;
        }
        $out = [];
        foreach ($periods as $cacheKey => [$y, $m]) {
            $this->periodItemsCache[$family->id.':'.$cacheKey] ??= app(RecurringExpenseService::class)
                ->forPeriod($family, $y, $m, 'expense')['items']->all();
            foreach ($this->periodItemsCache[$family->id.':'.$cacheKey] as $i) {
                if ($i['payment_method'] !== 'credit_card' || (int) $i['credit_card_id'] !== $card->id
                    || $i['is_skipped'] || $i['entered']) {
                    continue;
                }
                $due = CarbonImmutable::parse($i['due_date']);
                $expected = $due->lessThan($today) ? $today : $due;
                if ($expected->greaterThan($prevClose) && $expected->lessThanOrEqualTo($close)) {
                    $out[$i['id'].':'.$cacheKey] = [
                        'recurring_expense_id' => $i['id'],
                        'name' => $i['name'],
                        'amount' => round((float) $i['amount'], 2),
                        'due_date' => $i['due_date'],
                    ];
                }
            }
        }

        return array_values($out);
    }

    /** Các ngày chốt sao kê có hạn thanh toán nằm trong [start, end]. */
    private function cyclesDueIn(CreditCard $card, CarbonImmutable $start, CarbonImmutable $end): array
    {
        $out = [];
        for ($i = 3; $i >= 0; $i--) {
            $m = $start->startOfMonth()->subMonths($i);
            $close = $card->statementDateIn($m->year, $m->month);
            $due = $card->dueDateFor($close);
            if ($due->betweenIncluded($start, $end)) {
                $out[] = $close;
            }
        }

        return $out;
    }

    /** [memberId]: chỉ khoản vay giao cho thành viên đó. */
    public function loans(Family $family, int $year, int $month, ?int $memberId = null): array
    {
        [$start, $end] = $family->periodRange($year, $month);
        $key = RecurringExpense::periodKey($year, $month);
        $items = [];
        $balances = [];
        $loanList = $family->liabilities()->whereIn('status', ['active', 'paused', 'settled'])
            ->when($memberId, fn ($q) => $q->assignedTo($memberId))->with('appliedVersion')->get();
        foreach ($loanList as $loan) {
            if (! $loan->appliedVersion) {
                continue;
            }
            // Gốc còn lại tính đến cuối tháng: dư nợ sau kỳ gần nhất đến hạn trước/trong tháng theo lịch;
            // chưa tới kỳ đầu thì là dư nợ đầu kỳ đầu tiên.
            $schedule = LiabilitySchedule::where('schedule_version_id', $loan->appliedVersion->id);
            $last = (clone $schedule)->whereDate('due_date', '<=', $end->toDateString())->orderByDesc('due_date')->orderByDesc('period_no')->first();
            $first = $last ? null : (clone $schedule)->orderBy('period_no')->first();
            $balance = round((float) ($last ? $last->closing_principal : ($first?->opening_principal ?? $loan->tracking_principal)), 2);
            if ($balance > 0 || $loan->status !== 'settled') {
                // Lãi suất đang áp dụng trong tháng: mốc lãi suất gần nhất có hiệu lực đến cuối tháng, không có thì lãi suất khoản vay.
                $period = $loan->ratePeriods()->whereDate('effective_from', '<=', $end->toDateString())->reorder('effective_from', 'desc')->first();
                $balances[] = [
                    'liability_id' => $loan->id,
                    'name' => $loan->name,
                    'principal' => $balance,
                    'rate' => round((float) ($period?->annual_rate ?? $loan->annual_interest_rate), 4),
                    'rate_note' => $period?->note,
                    'interest_type' => $loan->interest_type ?: 'fixed', // fixed | floating
                ];
            }
            $rows = LiabilitySchedule::where('schedule_version_id', $loan->appliedVersion->id)
                ->whereBetween('due_date', [$start->toDateString(), $end->toDateString()])->orderBy('period_no')->get();
            foreach ($rows as $row) {
                $payment = LiabilityPayment::where('liability_schedule_id', $row->id)->whereDate('recurring_period', $key)
                    ->where('status', 'confirmed')->first();
                $items[] = [
                    'liability_id' => $loan->id,
                    'schedule_id' => $row->id,
                    'name' => $loan->name,
                    'period_no' => $row->period_no,
                    'due_date' => $row->due_date->toDateString(),
                    'principal' => (float) $row->planned_principal,
                    'interest' => (float) $row->planned_interest,
                    'fee' => (float) $row->planned_fee,
                    'amount' => (float) $row->planned_total,
                    'prepay_principal' => (float) $row->prepay_principal,
                    'prepay_fee' => (float) $row->prepay_fee,
                    'closing_principal' => (float) $row->closing_principal,
                    'version_id' => $loan->appliedVersion->id,
                    'paid' => $payment !== null || in_array($row->status, ['paid', 'locked'], true),
                    'paid_outside' => $payment === null && in_array($row->status, ['paid', 'locked'], true),
                    'payment' => $payment ? ['id' => $payment->id, 'amount' => (float) $payment->total_paid,
                        'transaction_date' => $payment->payment_date->toDateString()] : null,
                ];
            }
        }
        // Kế hoạch trả vay thêm (khoản lẻ của tháng): tích "Đã thanh toán" ghi khoản chi "Trả nợ vay".
        $planItems = $family->planItems()->with('liability:id,name')->where('kind', 'loan')->whereDate('period', $key)->orderBy('id')->get();
        foreach (app(PlanItemService::class)->presentRecords($planItems) as $p) {
            $items[] = [
                'plan_item_id' => $p['id'],
                'liability_id' => $p['liability_id'],
                'liability' => $p['liability'],
                'name' => $p['name'],
                'note' => $p['note'],
                'due_date' => $start->toDateString(),
                'amount' => (float) $p['amount'],
                'paid' => $p['paid'],
                'payment' => $p['record'],
            ];
        }
        $extra = LiabilityPayment::with('liability:id,name')->where('family_id', $family->id)->where('status', 'confirmed')
            ->when($memberId, fn ($q) => $q->whereIn('liability_id', $family->liabilities()->assignedTo($memberId)->pluck('id')))
            ->whereNull('recurring_period')->whereBetween('payment_date', [$start->toDateString(), $end->toDateString()])->get()
            ->map(fn ($p) => ['name' => ($p->payment_type === 'regular' ? 'Trả nợ ' : 'Trả trước ').$p->liability?->name,
                'amount' => (float) $p->total_paid, 'transaction_date' => $p->payment_date->toDateString()]);

        return $this->summary('loan', $items, $extra) + [
            'balances' => $balances,
            'balance_total' => round(array_sum(array_column($balances, 'principal')), 2),
        ];
    }

    /**
     * Đổi lãi suất khoản vay tại tháng tài chính (year, month):
     *  - scope = forward: áp dụng từ tháng này cho các tháng tới (bỏ các mốc lãi suất sau đó);
     *  - scope = month: chỉ tháng này, tháng sau trở lại mức lãi suất cũ.
     * Mốc lãi suất theo tháng của ngày đến hạn kỳ vay trong tháng. Lưu xong tính lại lịch (giữ ngày đáo hạn) và áp dụng ngay.
     */
    public function changeLoanRate(Family $family, Liability $loan, array $data): array
    {
        if ($loan->repayment_method === 'custom') {
            throw ValidationException::withMessages(['annual_rate' => 'Lịch tùy chỉnh không tự tính lại được: hãy nhập lại lịch trả nợ.']);
        }
        $current = $loan->appliedVersion()->first();
        if (! $current) {
            throw ValidationException::withMessages(['annual_rate' => 'Khoản vay chưa có lịch trả nợ.']);
        }
        [$start, $end] = $family->periodRange($data['year'], $data['month']);
        $row = LiabilitySchedule::where('schedule_version_id', $current->id)
            ->whereBetween('due_date', [$start->toDateString(), $end->toDateString()])->orderBy('period_no')->first();
        $from = ($row ? CarbonImmutable::parse($row->due_date) : $start)->startOfMonth();
        $next = $from->addMonth();

        $periods = $loan->ratePeriods()->get()->map(fn ($p) => [
            'effective_from' => $p->effective_from->toDateString(),
            'annual_rate' => (float) $p->annual_rate,
            'note' => $p->note,
        ])->values();
        $rateAt = fn (CarbonImmutable $d) => (float) ($periods->filter(fn ($p) => $p['effective_from'] <= $d->toDateString())
            ->sortBy('effective_from')->last()['annual_rate'] ?? $loan->annual_interest_rate);
        $nextRate = $rateAt($next); // lãi suất tháng sau trước khi đổi
        $hasNext = $periods->contains(fn ($p) => $p['effective_from'] === $next->toDateString());

        $periods = $periods->reject(fn ($p) => $data['scope'] === 'forward'
            ? $p['effective_from'] >= $from->toDateString()
            : $p['effective_from'] === $from->toDateString());
        $periods->push(['effective_from' => $from->toDateString(), 'annual_rate' => (float) $data['annual_rate'], 'note' => $data['note'] ?? null]);
        if ($data['scope'] === 'month' && ! $hasNext) {
            $periods->push(['effective_from' => $next->toDateString(), 'annual_rate' => $nextRate, 'note' => null]);
        }

        return DB::transaction(function () use ($loan, $periods, $data, $from) {
            $this->loans->setRatePeriods($loan, $periods->sortBy('effective_from')->values()->all());
            if (! empty($data['interest_type'])) {
                $loan->update(['interest_type' => $data['interest_type']]);
            }
            $result = $this->loans->recalculate($loan->fresh(), [
                'mode' => 'reduce_payment',
                'reason' => 'Đổi lãi suất '.rtrim(rtrim(number_format((float) $data['annual_rate'], 4, '.', ''), '0'), '.').'%/năm từ '.$from->format('m/Y')
                    .($data['scope'] === 'month' ? ' (chỉ tháng này)' : ''),
            ]);
            $this->loans->applyVersion($result['version']);

            return ['notes' => $result['warnings'], 'version_id' => $result['version']->id];
        });
    }

    private function summary(string $kind, array $items, $extra): array
    {
        $items = collect($items)->sortBy('due_date')->values();

        return [
            'kind' => $kind,
            'items' => $items->all(),
            'planned_total' => round((float) $items->sum(fn ($i) => $i['planned'] ?? $i['amount']), 2),
            // Thẻ: thực tế = số sao kê; vay: thực tế = số đã trả.
            'actual_total' => round((float) $items->sum(fn ($i) => $i['actual'] ?? ($i['paid'] ? ($i['payment']['amount'] ?? $i['amount']) : 0)), 2),
            'paid_total' => round((float) $items->where('paid', true)->sum(fn ($i) => $i['payment']['amount'] ?? $i['amount']), 2),
            'paid_count' => $items->where('paid', true)->count(),
            'extra' => ['items' => $extra->values()->all(), 'total' => round((float) $extra->sum('amount'), 2)],
        ];
    }

    /** Tích "Đã thanh toán" thẻ của tháng: ghi thanh toán thẻ thật. */
    public function payCard(Family $family, CreditCard $card, int $year, int $month, array $data): CreditCardPayment
    {
        $key = RecurringExpense::periodKey($year, $month);
        $item = collect($this->cards($family, $year, $month)['items'])
            ->first(fn ($i) => $i['credit_card_id'] === $card->id && empty($i['no_cycle']));
        if (! $item) {
            throw ValidationException::withMessages(['period' => 'Thẻ không có kỳ thanh toán trong tháng này.']);
        }
        if ($item['payment']) {
            throw ValidationException::withMessages(['period' => 'Tháng này đã thanh toán thẻ này.']);
        }
        if ($item['paid']) {
            throw ValidationException::withMessages(['period' => 'Kỳ này không còn nợ phải trả (đã trả ở màn Giao dịch).']);
        }

        return DB::transaction(function () use ($card, $item, $data, $key) {
            $p = $this->cards->pay($card, [
                'financial_account_id' => $data['financial_account_id'],
                'payment_date' => $data['transaction_date'] ?? $item['due_date'],
                'amount' => $data['amount'] ?? $item['amount'],
                'credit_card_statement_id' => $item['statement_id'],
                'note' => 'Thanh toán theo kế hoạch',
            ]);
            $p->update(['recurring_period' => $key]);

            return $p;
        });
    }

    public function unpayCard(CreditCard $card, int $year, int $month): void
    {
        CreditCardPayment::where('credit_card_id', $card->id)->whereNull('recurring_expense_id')
            ->whereDate('recurring_period', RecurringExpense::periodKey($year, $month))->where('status', 'confirmed')->get()
            ->each(fn ($p) => $this->cards->cancelPayment($p));
    }

    /** Tích "Đã thanh toán" kỳ vay: ghi trả nợ gốc + lãi theo lịch. */
    public function payLoan(Liability $loan, LiabilitySchedule $row, int $year, int $month, array $data): LiabilityPayment
    {
        if ($row->liability_id !== $loan->id) {
            abort(404);
        }
        $key = RecurringExpense::periodKey($year, $month);
        if (LiabilityPayment::where('liability_schedule_id', $row->id)->whereDate('recurring_period', $key)->where('status', 'confirmed')->exists()) {
            throw ValidationException::withMessages(['period' => 'Kỳ này đã thanh toán.']);
        }
        $interest = (float) $row->planned_interest;
        $fee = (float) $row->planned_fee;
        $amount = (float) ($data['amount'] ?? $row->planned_total);
        $principal = round(max(0, min($amount - $interest - $fee, $loan->outstandingPrincipal())), 2);

        return DB::transaction(function () use ($loan, $row, $data, $key, $interest, $fee, $principal) {
            $p = $this->loans->recordPayment($loan, [
                'liability_schedule_id' => $row->id,
                'financial_account_id' => $data['financial_account_id'],
                'payment_date' => $data['transaction_date'] ?? $row->due_date->toDateString(),
                'principal_paid' => $principal,
                'interest_paid' => $interest,
                'fee_paid' => $fee,
                'note' => (float) $row->prepay_principal > 0
                    ? 'Trả theo kế hoạch (gồm trả trước '.number_format((float) $row->prepay_principal).')'
                    : 'Trả theo kế hoạch',
            ]);
            $p->update(['recurring_period' => $key]);

            return $p;
        });
    }

    public function unpayLoan(LiabilitySchedule $row, int $year, int $month): void
    {
        LiabilityPayment::where('liability_schedule_id', $row->id)
            ->whereDate('recurring_period', RecurringExpense::periodKey($year, $month))->where('status', 'confirmed')->get()
            ->each(fn ($p) => $this->loans->cancelPayment($p));
    }
}
