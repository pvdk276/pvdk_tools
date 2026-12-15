<?php

namespace App\Services\Finance;

use App\Http\Middleware\EnsureFamilyMember;
use App\Models\Finance\AssetContribution;
use App\Models\Finance\Category;
use App\Models\Finance\Family;
use App\Models\Finance\LiabilitySchedule;
use App\Models\Finance\PlanItem;
use App\Models\Finance\RecurringExpense;
use Carbon\CarbonImmutable;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\Cache;

/**
 * Báo cáo. Mỗi chỉ số ghi rõ phạm vi: chi phí ≠ dòng tiền ≠ dư nợ ≠ tài sản.
 */
class ReportService
{
    public const DUE_SOON_DAYS = 10;

    public function dashboard(Family $family, int $year, int $month, ?int $memberId = null): array
    {
        if ($memberId !== null) {
            return $this->memberDashboard($family, $year, $month, $memberId);
        }
        [$start, $end] = $family->periodRange($year, $month);
        $period = $family->period($year, $month);

        $income = $this->incomeExpense($family, $start, $end);
        $budgets = $this->budgetSummary($family, $period->id, $year, $month);

        $netWorth = $this->netWorth($family);
        $fixedActual = $family->transactions()->spent()->whereNotNull('recurring_expense_id')
            ->whereBetween('report_date', [$start->toDateString(), $end->toDateString()])
            ->selectRaw('kind, SUM(amount) as total')->groupBy('kind')->pluck('total', 'kind');
        $split = fn (string $kind, float $planned, float $actual) => [
            'fixed' => ['planned' => $budgets["{$kind}_fixed"], 'actual' => round((float) ($fixedActual[$kind] ?? 0), 2)],
            'extra' => [
                'planned' => round($planned - $budgets["{$kind}_fixed"], 2),
                'actual' => round($actual - (float) ($fixedActual[$kind] ?? 0), 2),
            ],
        ];
        $expenseActual = round($income['consumption'] + $income['financial'], 2);
        $remainingAct = $this->remainingActual($family, $year, $month);
        $remainingPlan = $this->remainingPlanned($family, $year, $month);
        $remainingPlanned = $remainingPlan['planned'];
        $remainingActual = $remainingAct['actual'];
        $accumulation = $this->accumulation($family, $year, $month, $netWorth);

        return [
            'period' => [
                'year' => $year,
                'month' => $month,
                'start' => $start->toDateString(),
                'end' => $end->toDateString(),
            ],
            'income' => [
                'planned' => $budgets['income'],
                'actual' => $income['income'],
                'difference' => round($income['income'] - $budgets['income'], 2),
                'scope' => 'Tổng giao dịch thu đã xác nhận trong tháng. Cố định = thu cố định hàng tháng (vd Lương); phát sinh thêm = các khoản thu khác',
            ] + $split('income', $budgets['income'], $income['income']),
            'expense' => [
                'planned' => $budgets['expense'],
                'actual' => $expenseActual,
                'difference' => round($expenseActual - $budgets['expense'], 2),
                'consumption' => $income['consumption'],
                'financial' => $income['financial'],
                'pending' => $income['pending_expense'],
                'scope' => 'Thực tế = khoản chi đã tích "Đã thanh toán" (theo ngày giao dịch, gồm mua bằng thẻ), không gồm trả nợ gốc và thanh toán thẻ. Khoản đã nhập nhưng chưa thanh toán chưa được tính. Cố định = chi cố định hàng tháng; phát sinh thêm = các khoản chi khác',
            ] + $split('expense', $budgets['expense'], $expenseActual),
            'remaining' => [
                'planned' => $remainingPlanned,
                'actual' => $remainingActual,
                'difference' => round($remainingActual - $remainingPlanned, 2),
                'opening' => $remainingPlan['opening'],
                'scope' => 'Còn lại = đầu tháng + Thu − Chi − Thẻ − Trả vay − Gửi tích lũy. '
                    .'Thực tế: Thu đã nhận, Chi đã thanh toán (không gồm chi bằng thẻ), Thẻ = số đã thanh toán sao kê, '
                    .'Trả vay = gốc + lãi + phí đã trả (hoặc số nhập tay). Kế hoạch tính tương tự theo số kế hoạch',
                'actual_detail' => $remainingAct,
                'reference_income_minus_expense' => round($income['income'] - $income['consumption'] - $income['financial'], 2),
            ],
            'accumulation' => $accumulation,
            // Tài sản tổng = Còn lại + Tích lũy (kế hoạch với kế hoạch, thực tế với thực tế).
            'total_assets' => [
                'planned' => round($remainingPlanned + $accumulation['planned'], 2),
                'actual' => round($remainingActual + $accumulation['actual'], 2),
                'difference' => round($remainingActual + $accumulation['actual'] - $remainingPlanned - $accumulation['planned'], 2),
                'scope' => 'Kế hoạch = Còn lại kế hoạch + Tích lũy kế hoạch. Thực tế = Còn lại thực tế + Tích lũy thực tế',
            ],
            'expense_lines' => collect($this->budgetLines($family, 'expense', $year, $month))
                ->filter(fn ($l) => $l['planned_amount'] > 0 || $l['actual_amount'] > 0 || $l['pending_amount'] > 0)->values()->all(),
            'unpaid_expenses' => $family->transactions()->unpaidExpense()
                ->whereBetween('report_date', [$start->toDateString(), $end->toDateString()])
                ->with(['category:id,name', 'account:id,name,type', 'creditCard:id,card_name', 'group:id,name', 'performer:id,name'])
                ->orderBy('transaction_date')->orderBy('id')->get(),
            'recurring' => app(RecurringExpenseService::class)->forPeriod($family, $year, $month),
            'recurring_income' => app(RecurringExpenseService::class)->forPeriod($family, $year, $month, 'income'),
            'expense_groups' => $this->expenseGroups($family, $start, $end),
            'by_member' => $this->byMember($family, $start, $end, $income),
            'by_category' => $this->byCategory($family, $start, $end),
            'cash_flow' => $this->cashFlow($family, $start, $end),
            'net_worth' => $netWorth,
            'due_soon' => $this->dueSoon($family),
            'over_budget' => $this->overBudget($family, $year, $month),
            // 6 tháng: bắt đầu từ 2 tháng trước tháng đang xem (đến 3 tháng sau).
            'trend' => $this->trend($family, $this->trendEnd($year, $month)[0], $this->trendEnd($year, $month)[1], 6),
            // 10 giao dịch nhập gần nhất (theo thời điểm tạo), không phụ thuộc tháng đang xem.
            'recent_transactions' => $family->transactions()->with([
                'category:id,name', 'account:id,name,type', 'toAccount:id,name', 'creditCard:id,card_name',
                'group:id,name', 'performer:id,name', 'recurringExpense:id,name',
            ])->orderByDesc('created_at')->orderByDesc('id')->limit(10)->get(),
        ];
    }

    /**
     * Tổng quan lọc theo một thành viên:
     *  - Thu / Chi thực tế = giao dịch do thành viên thực hiện; kế hoạch = khoản cố định + kế hoạch phát sinh
     *    được giao cho thành viên (không có kế hoạch nào → planned = null, app ẩn phần kế hoạch);
     *  - Còn lại = Thu − Chi của thành viên trong tháng (không có đầu kỳ, thẻ, vay);
     *  - Tích lũy = tài sản do thành viên tạo; Tài sản tổng = Còn lại + Tích lũy (thực tế);
     *  - danh sách chờ thanh toán / gần đây / sắp đến hạn chỉ gồm mục của thành viên.
     */
    public function memberDashboard(Family $family, int $year, int $month, int $memberId): array
    {
        [$start, $end] = $family->periodRange($year, $month);
        $range = [$start->toDateString(), $end->toDateString()];
        $mine = fn ($q) => $q->where('performed_by', $memberId);

        $spent = fn () => $family->transactions()->spent()->where($mine)->whereBetween('report_date', $range);
        $incomeActual = round((float) $spent()->where('kind', 'income')->sum('amount'), 2);
        $consumption = round((float) $spent()->where('kind', 'expense')->where('expense_nature', 'consumption')->sum('amount'), 2);
        // Chi phí tài chính gồm cả lãi + phí các khoản vay giao cho thành viên (cả nhà cũng tính như vậy).
        $loanCosts = (float) $family->liabilityPayments()->where('status', 'confirmed')
            ->whereIn('liability_id', $this->memberLoanIds($family, $memberId))
            ->whereBetween('payment_date', $range)
            ->selectRaw('COALESCE(SUM(interest_paid + fee_paid), 0) as s')->value('s');
        $financial = round((float) $spent()->where('kind', 'expense')->where('expense_nature', 'financial')->sum('amount') + $loanCosts, 2);
        $expenseActual = round($consumption + $financial, 2);
        $fixedActual = $spent()->whereNotNull('recurring_expense_id')
            ->selectRaw('kind, SUM(amount) as total')->groupBy('kind')->pluck('total', 'kind');
        $pending = round((float) $family->transactions()->unpaidExpense()->where($mine)
            ->whereBetween('report_date', $range)->sum('amount'), 2);

        // Kế hoạch giao cho thành viên: khoản cố định (theo tháng) + kế hoạch phát sinh thêm.
        $recurring = app(RecurringExpenseService::class);
        $plan = function (string $kind) use ($family, $year, $month, $memberId, $recurring) {
            $fixed = $recurring->itemsFor($family, $year, $month, kind: $kind)->where('assignee_id', $memberId);
            $items = $family->planItems()->where('kind', $kind)
                ->where(fn ($q) => $q->where('assignee_id', $memberId)->when($kind === 'saving', fn ($q) => $q
                    // Kế hoạch tích lũy chưa giao ai: thuộc người được giao tài sản.
                    ->orWhere(fn ($q) => $q->whereNull('assignee_id')
                        ->whereIn('asset_id', $this->memberAssetIds($family, $memberId)))))
                ->whereDate('period', RecurringExpense::periodKey($year, $month))->get(['amount']);
            // Khoản chi có chi tiết giao cho thành viên: tính vào chi phát sinh.
            $groups = $kind === 'expense'
                ? $family->expenseGroups()->inPeriod($year, $month)->where('assignee_id', $memberId)->get(['planned_amount'])
                : collect();
            if ($fixed->isEmpty() && $items->isEmpty() && $groups->isEmpty()) {
                return null;
            }

            return ['fixed' => round((float) $fixed->sum('amount'), 2),
                'extra' => round((float) $items->sum('amount') + (float) $groups->sum('planned_amount'), 2)];
        };
        $tile = function (string $kind, float $actual) use ($plan, $fixedActual) {
            $p = $plan($kind);
            $fixedAct = round((float) ($fixedActual[$kind] ?? 0), 2);
            $planned = $p === null ? null : round($p['fixed'] + $p['extra'], 2);

            return [
                'planned' => $planned,
                'actual' => $actual,
                'difference' => $planned === null ? null : round($actual - $planned, 2),
                'has_plan' => $p !== null,
                'fixed' => ['planned' => $p['fixed'] ?? null, 'actual' => $fixedAct],
                'extra' => ['planned' => $p['extra'] ?? null, 'actual' => round($actual - $fixedAct, 2)],
            ];
        };
        $income = $tile('income', $incomeActual) + [
            'scope' => 'Thu đã nhận do thành viên thực hiện trong tháng. Kế hoạch = khoản thu cố định và thu phát sinh được giao cho thành viên',
        ];
        $expense = $tile('expense', $expenseActual) + [
            'consumption' => $consumption,
            'financial' => $financial,
            'pending' => $pending,
            'scope' => 'Chi đã thanh toán do thành viên thực hiện trong tháng (gồm mua bằng thẻ). Kế hoạch = khoản chi cố định và chi phát sinh được giao cho thành viên',
        ];

        // Còn lại cộng dồn như cả nhà, chỉ phần của thành viên.
        $ra = $this->memberRemainingActual($family, $year, $month, $memberId);
        // Còn lại KH: cùng cách tính với cả nhà (tháng hiện tại = thực tế − phần kế hoạch chưa thanh toán).
        $savingPlan = $plan('saving');
        $rp = $this->memberRemainingPlanned($family, $year, $month, $memberId);
        $hasPlan = $rp['has_plan'] || ($rp['mode'] ?? null) === 'forecast';
        $remainingPlanned = $hasPlan ? $rp['planned'] : null;
        $remainingActual = $ra['actual'];

        // Ví / thẻ / vay / tài sản do thành viên tạo.
        $accounts = $family->accounts()->where('status', 'active')->where('user_id', $memberId)->get()
            ->sum(fn ($a) => (float) $a->currentBalance());
        $holding = $family->assets()->where('status', 'holding')->assignedTo($memberId)->get();
        $assets = $holding->where('include_in_net_worth', true)->sum(fn ($a) => $a->current_value);
        $cards = $family->creditCards()->where('user_id', $memberId)->get();
        $loans = $family->liabilities()->assignedTo($memberId)->get();
        $cardDebt = $cards->sum(fn ($c) => max(0, $c->currentDebt()));
        $loanDebt = $loans->whereIn('status', ['active', 'paused'])->sum(fn ($l) => $l->outstandingPrincipal());
        // Tích lũy cuối tháng (cùng cách tính với cả nhà): giá trị tài sản tích lũy giao cho thành viên tại cuối tháng.
        $accumulationActual = $this->memberAssetsValueAt($family, $end, $memberId);
        // Kế hoạch tích lũy của thành viên: có tài sản hoặc kế hoạch gửi tích lũy được giao.
        $hasAccPlan = $holding->isNotEmpty() || $savingPlan !== null || $accumulationActual != 0;
        $accPlan = $hasAccPlan ? $this->accumulationPlanned($family, $year, $month, $memberId) : null;
        $accumulationPlanned = $accPlan['planned'] ?? null;
        // Tổng tài sản KH = Còn lại KH + Tích lũy KH (chưa có KH Còn lại → giữ Còn lại đầu tháng).
        $totalPlanned = $accumulationPlanned === null && $remainingPlanned === null ? null
            : round(($remainingPlanned ?? $ra['opening']) + ($accumulationPlanned ?? $accumulationActual), 2);
        $totalActual = round($remainingActual + $accumulationActual, 2);
        $totalAssets = round($accounts + $assets, 2);
        $totalDebt = round($cardDebt + $loanDebt, 2);

        $dueSoon = $this->dueSoon($family);
        $dueSoon['items'] = array_values(array_filter($dueSoon['items'], fn ($i) => $i['type'] === 'loan'
            ? $loans->contains('id', $i['parent_id']) : $cards->contains('id', $i['parent_id'])));
        $dueSoon['total'] = round(array_sum(array_column($dueSoon['items'], 'amount')), 2);

        $trend = [];
        [$ey, $em] = $this->trendEnd($year, $month);
        for ($i = 5; $i >= 0; $i--) {
            $m = CarbonImmutable::create($ey, $em, 1)->subMonths($i);
            [$s, $e] = $family->periodRange($m->year, $m->month);
            $rows = $family->transactions()->spent()->where($mine)->whereIn('kind', ['income', 'expense'])
                ->whereBetween('report_date', [$s->toDateString(), $e->toDateString()])
                ->selectRaw('kind, SUM(amount) as total')->groupBy('kind')->pluck('total', 'kind');
            $costs = (float) $family->liabilityPayments()->where('status', 'confirmed')->whereIn('liability_id', $loans->pluck('id'))
                ->whereBetween('payment_date', [$s->toDateString(), $e->toDateString()])
                ->selectRaw('COALESCE(SUM(interest_paid + fee_paid), 0) as s')->value('s');
            $trend[] = [
                'year' => $m->year, 'month' => $m->month, 'start' => $s->toDateString(), 'end' => $e->toDateString(),
                'income' => round((float) ($rows['income'] ?? 0), 2), 'expense' => round((float) ($rows['expense'] ?? 0) + $costs, 2),
            ];
        }

        return [
            'member_id' => $memberId,
            'period' => ['year' => $year, 'month' => $month, 'start' => $range[0], 'end' => $range[1]],
            'income' => $income,
            'expense' => $expense,
            'remaining' => [
                'planned' => $remainingPlanned,
                'actual' => $remainingActual,
                'difference' => $remainingPlanned === null ? null : round($remainingActual - $remainingPlanned, 2),
                'has_plan' => $hasPlan,
                'opening' => $ra['opening'],
                'actual_detail' => $ra,
                'plan_detail' => $rp,
                'scope' => 'Còn lại của thành viên (cộng dồn) = Còn lại cuối tháng trước + Thu − Chi − Thẻ − Trả vay − Gửi tích lũy. '
                    .'Thu/Chi = giao dịch do thành viên thực hiện (chi bằng thẻ không tính lúc quẹt mà tính khi thanh toán thẻ); '
                    .'Thẻ / Vay / Tích lũy = thẻ, khoản vay, tài sản của thành viên. '
                    .'Kế hoạch (cùng cách với cả nhà) = đầu tháng + thu KH − chi KH (không gồm thẻ) − thẻ KH − trả vay KH − gửi tích lũy KH của thành viên; '
                    .'tháng hiện tại = Còn lại thực tế − phần kế hoạch chưa thanh toán',
            ],
            'accumulation' => ($accPlan ?? []) + [
                'planned' => $accumulationPlanned,
                'actual' => $accumulationActual,
                'difference' => $accumulationPlanned === null ? null : round($accumulationActual - $accumulationPlanned, 2),
                'has_plan' => $accumulationPlanned !== null,
                'assets_total' => $accumulationActual,
                'scope' => 'Tích lũy của thành viên lũy kế đến cuối tháng. Thực tế = giá trị tài sản tích lũy giao cho thành viên. '
                    .'Kế hoạch = đầu tháng + gửi tích lũy cố định ± kế hoạch tích lũy thêm được giao cho thành viên',
            ],
            'total_assets' => [
                'planned' => $totalPlanned,
                'actual' => $totalActual,
                'difference' => $totalPlanned === null ? null : round($totalActual - $totalPlanned, 2),
                'has_plan' => $totalPlanned !== null,
                'scope' => 'Còn lại của thành viên + Tích lũy của thành viên (kế hoạch với kế hoạch, thực tế với thực tế)',
            ],
            'net_worth' => [
                'cash_accounts' => round($accounts, 2),
                'assets' => round($assets, 2),
                'total_assets' => $totalAssets,
                'card_debt' => round($cardDebt, 2),
                'loan_debt' => round($loanDebt, 2),
                'total_debt' => $totalDebt,
                'net_worth' => round($totalAssets - $totalDebt, 2),
            ],
            'unpaid_expenses' => $family->transactions()->unpaidExpense()->where($mine)
                ->whereBetween('report_date', $range)
                ->with(['category:id,name', 'account:id,name,type', 'creditCard:id,card_name', 'group:id,name', 'performer:id,name'])
                ->orderBy('transaction_date')->orderBy('id')->get(),
            'by_member' => null,
            'by_category' => $this->byCategory($family, $start, $end, $memberId),
            'due_soon' => $dueSoon,
            'over_budget' => [],
            'trend' => $trend,
            'recent_transactions' => $family->transactions()
                ->where('performed_by', $memberId) // giao dịch của thành viên = người thực hiện
                ->with([
                    'category:id,name', 'account:id,name,type', 'toAccount:id,name', 'creditCard:id,card_name',
                    'group:id,name', 'performer:id,name', 'recurringExpense:id,name',
                ])->orderByDesc('created_at')->orderByDesc('id')->limit(10)->get(),
        ];
    }

    /**
     * Thực tế theo danh mục của tháng (card "Theo danh mục" trên dashboard): thu đã nhận, chi đã thanh toán
     * (gồm mua bằng thẻ) + dòng "Lãi, phí vay" — tổng khớp với thẻ Thu / Chi.
     * $memberId: giao dịch do thành viên thực hiện + lãi/phí các khoản vay giao cho người đó.
     */
    public function byCategory(Family $family, CarbonImmutable $start, CarbonImmutable $end, ?int $memberId = null): array
    {
        $range = [$start->toDateString(), $end->toDateString()];
        $rows = $family->transactions()->spent()->whereIn('kind', ['income', 'expense'])
            ->when($memberId, fn ($q) => $q->where('performed_by', $memberId))
            ->whereBetween('report_date', $range)
            ->selectRaw('kind, category_id, SUM(amount) as total, COUNT(*) as cnt')->groupBy('kind', 'category_id')->get();
        $cats = Category::whereIn('id', $rows->pluck('category_id')->filter()->unique())->pluck('name', 'id');
        $loanCosts = round((float) $family->liabilityPayments()->where('status', 'confirmed')
            ->when($memberId, fn ($q) => $q->whereIn('liability_id', $this->memberLoanIds($family, $memberId)))
            ->whereBetween('payment_date', $range)
            ->selectRaw('COALESCE(SUM(interest_paid + fee_paid), 0) as s')->value('s'), 2);

        $list = function (string $kind) use ($rows, $cats, $loanCosts) {
            $items = $rows->where('kind', $kind)->map(fn ($r) => [
                'category_id' => $r->category_id,
                'name' => $cats[$r->category_id] ?? 'Khác',
                'amount' => round((float) $r->total, 2),
                'count' => (int) $r->cnt,
            ])->values();
            if ($kind === 'expense' && $loanCosts > 0) {
                $items->push(['category_id' => null, 'name' => 'Lãi, phí vay', 'amount' => $loanCosts, 'count' => 0]);
            }
            $total = round((float) $items->sum('amount'), 2);

            return [
                'total' => $total,
                'items' => $items->sortByDesc('amount')->map(fn ($i) => $i + [
                    'share' => $total > 0 ? round($i['amount'] / $total * 100, 1) : 0,
                ])->values()->all(),
            ];
        };

        return ['expense' => $list('expense'), 'income' => $list('income')];
    }

    public function incomeExpense(Family $family, CarbonImmutable $start, CarbonImmutable $end): array
    {
        $base = fn () => $family->transactions()->spent()
            ->whereBetween('report_date', [$start->toDateString(), $end->toDateString()]);

        $loanCosts = (float) $family->liabilityPayments()->where('status', 'confirmed')
            ->whereBetween('payment_date', [$start->toDateString(), $end->toDateString()])
            ->selectRaw('COALESCE(SUM(interest_paid + fee_paid), 0) as s')->value('s');

        $loanPrincipal = (float) $family->liabilityPayments()->where('status', 'confirmed')
            ->whereBetween('payment_date', [$start->toDateString(), $end->toDateString()])
            ->sum('principal_paid');

        $cardPayments = (float) $family->creditCardPayments()->where('status', 'confirmed')
            ->whereBetween('payment_date', [$start->toDateString(), $end->toDateString()])
            ->sum('amount');

        $pending = (float) $family->transactions()->unpaidExpense()
            ->whereBetween('report_date', [$start->toDateString(), $end->toDateString()])->sum('amount');

        return [
            'pending_expense' => round($pending, 2),
            'income' => round((float) $base()->where('kind', 'income')->sum('amount'), 2),
            'consumption' => round((float) $base()->where('kind', 'expense')->where('expense_nature', 'consumption')->sum('amount'), 2),
            'financial' => round((float) $base()->where('kind', 'expense')->where('expense_nature', 'financial')->sum('amount') + $loanCosts, 2),
            'loan_costs' => round($loanCosts, 2), // lãi + phí vay (đã nằm trong financial)
            // Chi đã thanh toán không bằng thẻ (chi bằng thẻ chỉ trừ Còn lại khi thanh toán sao kê).
            'expense_non_card' => round((float) $base()->where('kind', 'expense')->where('payment_method', '!=', 'credit_card')->sum('amount'), 2),
            'loan_principal_paid' => round($loanPrincipal, 2),
            'card_payments' => round($cardPayments, 2),
        ];
    }

    /**
     * Tích lũy lũy kế đến cuối tháng (mục 18.1):
     *  - Thực tế  = tổng giá trị tài sản tích lũy (danh sách Tài sản) tính đến cuối tháng;
     *               nếu người dùng nhập tay số thực tế cho tháng thì dùng số đó.
     *  - Kế hoạch = mục tiêu nhập tay; tháng không nhập thì lấy kế hoạch của tháng trước gần nhất.
     */
    public function accumulation(Family $family, int $year, int $month, ?array $netWorth = null): array
    {
        $period = $family->period($year, $month);
        $plan = $this->accumulationPlanned($family, $year, $month);
        $actualInput = $period->accumulation_actual !== null ? round((float) $period->accumulation_actual, 2) : null;

        [$start, $end] = $family->periodRange($year, $month);
        $assetsTotal = $this->assetsValueAt($family, $end);
        $actual = $actualInput ?? $assetsTotal;
        $prev = CarbonImmutable::create($year, $month, 1)->subMonth();
        $prevActual = $family->period($prev->year, $prev->month)->accumulation_actual;
        $openingActual = $prevActual !== null ? round((float) $prevActual, 2)
            : $this->assetsValueAt($family, $family->periodRange($prev->year, $prev->month)[1]);
        $contributed = round((float) AssetContribution::where('family_id', $family->id)->where('status', 'confirmed')
            ->whereBetween('contribution_date', [$start->toDateString(), $end->toDateString()])->sum('amount'), 2);

        return $plan + [
            'actual' => $actual,
            'difference' => round($actual - $plan['planned'], 2),
            'opening_actual' => $openingActual,
            'contributed_actual' => $contributed,
            // Phần thay đổi giá trị (lãi/lỗ, định giá lại, bán…) = cuối tháng − đầu tháng − gửi thêm.
            'value_change_actual' => round($actual - $openingActual - $contributed, 2),
            'actual_input' => $actualInput,
            'assets_total' => $assetsTotal,
            'scope' => 'Lũy kế đến cuối tháng. Kế hoạch = đầu tháng + gửi tích lũy cố định (hoặc số bạn sửa tay). '
                .'Tháng hiện tại = thực tế hiện tại + kế hoạch chưa gửi; tháng sau = kế hoạch tháng trước + kế hoạch. Thực tế = tổng giá trị tài sản tích lũy (mục Tài sản), '
                .'trừ khi bạn nhập tay số thực tế',
        ];
    }

    /** Tích lũy của một thành viên (tab Kế hoạch → Tích lũy khi lọc thành viên): cùng cấu trúc với accumulation(). */
    public function memberAccumulation(Family $family, int $year, int $month, int $memberId): array
    {
        $plan = $this->accumulationPlanned($family, $year, $month, $memberId);
        [$start, $end] = $family->periodRange($year, $month);
        $actual = $this->memberAssetsValueAt($family, $end, $memberId);
        $prev = CarbonImmutable::create($year, $month, 1)->subMonth();
        $opening = $this->memberAssetsValueAt($family, $family->periodRange($prev->year, $prev->month)[1], $memberId);
        $assetIds = $this->memberAssetIds($family, $memberId);
        $contributed = round((float) AssetContribution::where('family_id', $family->id)->where('status', 'confirmed')
            ->whereIn('asset_id', $assetIds)
            ->whereBetween('contribution_date', [$start->toDateString(), $end->toDateString()])->sum('amount'), 2);

        return $plan + [
            'member_id' => $memberId,
            'actual' => $actual,
            'difference' => round($actual - $plan['planned'], 2),
            'opening_actual' => $opening,
            'contributed_actual' => $contributed,
            'value_change_actual' => round($actual - $opening - $contributed, 2),
            'actual_input' => null,
            'assets_total' => $actual,
            'scope' => 'Tích lũy của thành viên lũy kế đến cuối tháng: tài sản, khoản gửi cố định và kế hoạch tích lũy thêm giao cho thành viên',
        ];
    }

    /** @var array<string, array> */
    private array $accumulationPlanCache = [];

    /**
     * Kế hoạch tích lũy cuối tháng = đầu tháng + gửi tích lũy cố định ± kế hoạch thêm; tháng có số sửa tay thì dùng số đó.
     * Tháng hiện tại: thực tế hiện tại + phần kế hoạch chưa gửi (đã gửi = 0).
     * Tháng đã qua: thực tế tháng trước + kế hoạch; tháng tương lai: kế hoạch tháng trước (lũy kế) + kế hoạch.
     * Tách theo từng khoản (tài sản): items = [{key, name, opening, add, value}].
     * $memberId: chỉ phần của thành viên — tài sản, khoản gửi cố định, kế hoạch lẻ giao cho người đó; bỏ qua số sửa tay của cả nhà.
     */
    public function accumulationPlanned(Family $family, int $year, int $month, ?int $memberId = null): array
    {
        $memberAssets = $memberId ? $this->memberAssetIds($family, $memberId)->all() : null;
        $values = fn (CarbonImmutable $d) => $memberAssets === null
            ? $this->assetValuesAt($family, $d) : $this->assetValuesAt($family, $d)->whereIn('id', $memberAssets)->values();
        $manualOf = fn ($period, string $f) => $memberId ? null : $period->{$f};
        $target = $year * 12 + $month;
        [$cy, $cm] = $family->periodOf(now());
        $from = min($target, $cy * 12 + $cm);
        $opening = null;
        $openItems = [];
        $source = null;
        $result = null;
        $assetNames = null;
        for ($k = $from; $k <= $target; $k++) {
            $y = intdiv($k - 1, 12);
            $m = $k - $y * 12;
            $cacheKey = $family->id.':'.$k.':'.($memberId ?? 0);
            if (! isset($this->accumulationPlanCache[$cacheKey])) {
                $current = $k === $cy * 12 + $cm;
                if ($current) {
                    // Tháng hiện tại: thực tế hiện tại (đã gồm các khoản đã gửi) + phần kế hoạch chưa gửi.
                    $manual = $manualOf($family->period($y, $m), 'accumulation_actual');
                    if ($manual !== null) {
                        $opening = (float) $manual;
                        $openItems = ['opening' => ['name' => 'Thực tế hiện tại', 'value' => $opening]];
                    } else {
                        $vals = $values($family->periodRange($y, $m)[1]);
                        $opening = (float) $vals->sum('value');
                        $openItems = $vals->mapWithKeys(fn ($a) => ['a'.$a['id'] => ['name' => $a['name'], 'value' => $a['value']]])->all();
                    }
                    $source = 'actual_now';
                } elseif ($opening === null) {
                    // Đầu tháng = thực tế của tháng trước (tách theo tài sản; nhập tay thì một dòng).
                    $p = CarbonImmutable::create($y, $m, 1)->subMonth();
                    $ppManual = $manualOf($family->period($p->year, $p->month), 'accumulation_actual');
                    if ($ppManual !== null) {
                        $opening = (float) $ppManual;
                        $openItems = ['opening' => ['name' => 'Thực tế tháng trước', 'value' => $opening]];
                    } else {
                        $vals = $values($family->periodRange($p->year, $p->month)[1]);
                        $opening = (float) $vals->sum('value');
                        $openItems = $vals->mapWithKeys(fn ($a) => ['a'.$a['id'] => ['name' => $a['name'], 'value' => $a['value']]])->all();
                    }
                    $source = 'actual';
                }
                $assetNames ??= $family->assets()->pluck('name', 'id');
                $input = $manualOf($family->period($y, $m), 'accumulation_planned');
                $input = $input !== null ? round((float) $input, 2) : null;
                $fixed = app(RecurringExpenseService::class)->itemsFor($family, $y, $m, kind: 'saving')
                    ->when($memberId, fn ($c) => $c->where('assignee_id', $memberId));
                $extra = PlanItem::where('family_id', $family->id)->where('kind', 'saving')
                    ->when($memberId, fn ($q) => $q->where(fn ($q) => $q->where('assignee_id', $memberId)
                        ->orWhere(fn ($q) => $q->whereNull('assignee_id')->whereIn('asset_id', $memberAssets))))
                    ->whereDate('period', RecurringExpense::periodKey($y, $m))->orderBy('id')->get(['id', 'name', 'amount', 'asset_id', 'paid_at']);
                if ($current) {
                    [$fixed, $extra] = $this->savingLeft($family, $y, $m, $fixed, $extra);
                }
                $savingFixed = round((float) $fixed->sum('amount'), 2);
                $savingItems = round((float) $extra->sum('amount'), 2);
                $saving = round($savingFixed + $savingItems, 2);
                $computed = round($opening + $saving, 2);

                $rows = collect($openItems)->map(fn ($r) => ['name' => $r['name'], 'opening' => $r['value'], 'add' => 0.0])->all();
                $add = function (string $key, string $name, float $amount) use (&$rows) {
                    $rows[$key] ??= ['name' => $name, 'opening' => 0.0, 'add' => 0.0];
                    $rows[$key]['add'] += $amount;
                };
                foreach ($fixed as $f) {
                    $f['asset_id'] ? $add('a'.$f['asset_id'], $assetNames[$f['asset_id']] ?? $f['name'], (float) $f['amount'])
                        : $add('f'.$f['id'], $f['name'], (float) $f['amount']);
                }
                foreach ($extra as $e) {
                    $e->asset_id ? $add('a'.$e->asset_id, $assetNames[$e->asset_id] ?? $e->name, (float) $e->amount)
                        : $add('p'.$e->id, $e->name, (float) $e->amount);
                }
                if ($input !== null && abs($input - $computed) >= 0.01) {
                    $add('manual', 'Điều chỉnh (sửa tay)', $input - $computed);
                }
                $items = collect($rows)->map(fn ($r, $key) => [
                    'key' => $key, 'name' => $r['name'], 'opening' => round($r['opening'], 2),
                    'add' => round($r['add'], 2), 'value' => round($r['opening'] + $r['add'], 2),
                ])->filter(fn ($r) => $r['value'] != 0 || $r['opening'] != 0 || $r['add'] != 0)->values()->all();

                $this->accumulationPlanCache[$cacheKey] = [
                    'planned' => $input ?? $computed,
                    'computed' => $computed,
                    'planned_input' => $input,
                    'opening_planned' => round($opening, 2),
                    'opening_source' => $source ?? 'planned',
                    'saving_planned' => $saving,
                    'saving_fixed_planned' => $savingFixed,
                    'saving_items_planned' => $savingItems,
                    'items' => $items,
                ];
            }
            $result = $this->accumulationPlanCache[$cacheKey];
            $opening = $result['planned'];
            $openItems = collect($result['items'])->mapWithKeys(fn ($r) => [$r['key'] => ['name' => $r['name'], 'value' => $r['value']]])->all();
            $source = $result['planned_input'] !== null ? 'planned_input' : 'planned';
        }

        return $result;
    }

    /**
     * Phần kế hoạch tích lũy chưa gửi của tháng hiện tại (đã gửi thì đã nằm trong thực tế):
     *  - khoản cố định: đã tích → 0; chưa: KH − TT (TT vượt KH → TT);
     *  - kế hoạch thêm: gửi thêm trừ dần số đã gửi lẻ cùng tài sản; rút/giảm giữ nguyên.
     */
    private function savingLeft(Family $family, int $y, int $m, $fixed, $extra): array
    {
        $status = collect(app(RecurringExpenseService::class)->forPeriod($family, $y, $m, 'saving')['items'])->keyBy('id');
        $fixed = $fixed->map(function ($i) use ($status) {
            $st = $status[$i['id']] ?? null;
            $planned = (float) $i['amount'];
            $actual = (float) ($st['actual'] ?? 0);
            $i['amount'] = ($st['paid'] ?? false) ? 0.0 : round($planned >= $actual ? $planned - $actual : $actual, 2);

            return $i;
        });
        [$start, $end] = $family->periodRange($y, $m);
        $loose = AssetContribution::where('family_id', $family->id)->where('status', 'confirmed')
            ->whereNull('recurring_expense_id')->whereNull('plan_item_id')
            ->whereBetween('contribution_date', [$start->toDateString(), $end->toDateString()])
            ->get()->groupBy('asset_id')->map(fn ($g) => (float) $g->sum('amount'))->all();
        $extra = $extra->map(function ($p) use (&$loose) {
            $p = clone $p;
            if ($p->paid_at) {
                // Đã tích "Đã thanh toán": tiền đã đi qua khoản thu/chi (đã nằm trong thực tế).
                $p->amount = 0.0;
            } elseif ($p->amount > 0 && $p->asset_id) {
                $used = min((float) $p->amount, $loose[$p->asset_id] ?? 0);
                $loose[$p->asset_id] = ($loose[$p->asset_id] ?? 0) - $used;
                $p->amount = round((float) $p->amount - $used, 2);
            }

            return $p;
        });

        return [$fixed, $extra];
    }

    /**
     * Tổng giá trị tài sản tích lũy (tính vào tài sản ròng) tại một ngày.
     * Tháng hiện tại/tương lai: giá hiện tại. Tháng đã qua: số lượng còn nắm giữ tại ngày đó (đã trừ các lần bán)
     * × đơn giá định giá gần nhất trước ngày đó (không có thì giá gốc).
     */
    public function assetsValueAt(Family $family, CarbonImmutable $date): float
    {
        return round((float) $this->assetValuesAt($family, $date)->sum('value'), 2);
    }

    /** @var array<string, mixed> Tra cứu dùng lại trong một lần tính báo cáo (một instance / request). */
    private array $onceCache = [];

    private function once(string $key, \Closure $fn): mixed
    {
        return array_key_exists($key, $this->onceCache) ? $this->onceCache[$key] : ($this->onceCache[$key] = $fn());
    }

    /** id tài sản (kể cả đã xóa) giao cho thành viên. */
    private function memberAssetIds(Family $family, int $memberId): Collection
    {
        return $this->once("massets:{$family->id}:{$memberId}", fn () => $family->assets()->withTrashed()->assignedTo($memberId)->pluck('id'));
    }

    /** id khoản vay giao cho thành viên. */
    private function memberLoanIds(Family $family, int $memberId): Collection
    {
        return $this->once("mloans:{$family->id}:{$memberId}", fn () => $family->liabilities()->assignedTo($memberId)->pluck('id'));
    }

    /** id thẻ tín dụng do thành viên tạo. */
    private function memberCardIds(Family $family, int $memberId): Collection
    {
        return $this->once("mcards:{$family->id}:{$memberId}", fn () => $family->creditCards()->where('user_id', $memberId)->pluck('id'));
    }

    /** Giá trị tài sản tích lũy giao cho một thành viên tại một ngày (cùng cách tính với cả nhà). */
    public function memberAssetsValueAt(Family $family, CarbonImmutable $date, int $memberId): float
    {
        $ids = $this->memberAssetIds($family, $memberId)->all();

        return round((float) $this->assetValuesAt($family, $date)->whereIn('id', $ids)->sum('value'), 2);
    }

    /** Giá trị từng tài sản tích lũy tại một ngày: [{id, name, value}]. */
    public function assetValuesAt(Family $family, CarbonImmutable $date): Collection
    {
        $assets = $this->once('assets:'.$family->id,
            fn () => $family->assets()->where('include_in_net_worth', true)->with(['valuations', 'sales'])->orderBy('id')->get());
        $row = fn ($a, float $v) => ['id' => $a->id, 'name' => $a->name, 'value' => round($v, 2)];
        if ($date->greaterThanOrEqualTo(now()->startOfDay())) {
            return $assets->where('status', 'holding')->map(fn ($a) => $row($a, (float) $a->current_value))->values();
        }

        $day = $date->toDateString();

        return $assets
            ->filter(fn ($a) => ($a->acquired_at?->toDateString() ?? $a->created_at->toDateString()) <= $day)
            // Đánh dấu đã bán thủ công trước đây (không có lần bán) → hết nắm giữ từ ngày bán.
            ->reject(fn ($a) => $a->sold_at && $a->sold_at->toDateString() <= $day
                && $a->sales->where('status', 'confirmed')->isEmpty())
            ->map(function ($a) use ($day, $row) {
                $v = $a->valuations->filter(fn ($v) => $v->valuation_date->toDateString() <= $day)
                    ->sortBy(fn ($v) => $v->valuation_date->toDateString().sprintf('%010d', $v->id))->last();
                $price = $v ? (float) $v->unit_price : (float) $a->original_unit_price;

                return $row($a, AssetSaleService::quantityAt($a, $day) * $price);
            })->filter(fn ($r) => $r['value'] != 0)->values();
    }

    /**
     * Khoản chi có chi tiết phát sinh trong tháng, dạng cha – con: cha = tổng các khoản con đã xác nhận trong tháng.
     */
    public function expenseGroups(Family $family, CarbonImmutable $start, CarbonImmutable $end): array
    {
        $txs = $family->transactions()->where('status', 'confirmed')->where('kind', 'expense') // gồm cả chưa thanh toán
            ->whereNotNull('expense_group_id')
            ->whereBetween('report_date', [$start->toDateString(), $end->toDateString()])
            ->with(['group:id,name,planned_amount', 'category:id,name', 'performer:id,name'])
            ->orderBy('transaction_date')->orderBy('id')->get();

        return $txs->groupBy('expense_group_id')->map(function ($items) {
            $g = $items->first()->group;

            return [
                'id' => $g?->id,
                'name' => $g?->name,
                'planned_amount' => $g?->planned_amount !== null ? (float) $g->planned_amount : null,
                'total' => round((float) $items->whereNotNull('paid_at')->sum('amount'), 2),
                'pending' => round((float) $items->whereNull('paid_at')->sum('amount'), 2),
                'items' => $items->map(fn ($t) => [
                    'paid' => $t->paid_at !== null,
                    'id' => $t->id,
                    'name' => $t->description ?: $t->category?->name,
                    'category_name' => $t->category?->name,
                    'transaction_date' => $t->transaction_date->toDateString(),
                    'amount' => round((float) $t->amount, 2),
                    'performer' => $t->performer ? ['id' => $t->performer->id, 'name' => $t->performer->name] : null,
                ])->values()->all(),
            ];
        })->sortByDesc('total')->values()->all();
    }

    /**
     * Thu/chi thực tế theo thành viên thực hiện (performed_by) và tổng.
     * Phần không gắn được cho thành viên (lãi/phí khoản vay, giao dịch không có người thực hiện)
     * gom vào dòng "Chung" để tổng các dòng khớp với tổng Thu/Chi của Dashboard.
     */
    /**
     * Theo thành viên: thu, chi (đã thanh toán), chờ thanh toán, số giao dịch, tỷ trọng chi
     * và các danh mục chi/thu lớn nhất của từng người.
     */
    public function byMember(Family $family, CarbonImmutable $start, CarbonImmutable $end, ?array $ie = null): array
    {
        $ie ??= $this->incomeExpense($family, $start, $end);
        $range = [$start->toDateString(), $end->toDateString()];
        $rows = $family->transactions()->spent()->whereIn('kind', ['income', 'expense'])
            ->whereBetween('report_date', $range)
            ->selectRaw('performed_by, kind, category_id, SUM(amount) as total, COUNT(*) as cnt')
            ->groupBy('performed_by', 'kind', 'category_id')->get();
        $pending = $family->transactions()->unpaidExpense()
            ->whereBetween('report_date', $range)
            ->selectRaw('performed_by, SUM(amount) as total, COUNT(*) as cnt')->groupBy('performed_by')->get()
            ->keyBy(fn ($r) => (int) $r->performed_by);
        $cats = Category::whereIn('id', $rows->pluck('category_id')->filter()->unique())->pluck('name', 'id');

        $detail = function (?int $uid) use ($rows, $pending, $cats) {
            $mine = $rows->filter(fn ($r) => ($r->performed_by === null ? null : (int) $r->performed_by) === $uid);
            $top = fn (string $kind) => $mine->where('kind', $kind)->sortByDesc(fn ($r) => (float) $r->total)
                ->take(5)->map(fn ($r) => [
                    'category_id' => $r->category_id,
                    'name' => $cats[$r->category_id] ?? 'Khác',
                    'amount' => round((float) $r->total, 2),
                    'count' => (int) $r->cnt,
                ])->values()->all();
            $p = $pending[(int) $uid] ?? null;

            return [
                'income' => round((float) $mine->where('kind', 'income')->sum('total'), 2),
                'expense' => round((float) $mine->where('kind', 'expense')->sum('total'), 2),
                'pending' => round((float) ($p->total ?? 0), 2),
                'pending_count' => (int) ($p->cnt ?? 0),
                'count' => (int) $mine->sum('cnt'),
                'top_expense' => $top('expense'),
                'top_income' => $top('income'),
            ];
        };

        // Lãi + phí vay thuộc người được giao khoản vay (khoản vay chung → "Chung").
        $loanCosts = $family->liabilityPayments()->where('liability_payments.status', 'confirmed')
            ->whereBetween('payment_date', $range)
            ->join('liabilities', 'liabilities.id', '=', 'liability_payments.liability_id')
            ->selectRaw('liabilities.assignee_id as uid, COALESCE(SUM(interest_paid + fee_paid), 0) as total')
            ->groupBy('liabilities.assignee_id')->pluck('total', 'uid');
        $items = $family->members()->orderBy('family_members.id')->get(['users.id', 'users.name'])
            ->map(function ($u) use ($detail, $loanCosts) {
                $d = $detail($u->id);
                $d['expense'] = round($d['expense'] + (float) ($loanCosts[$u->id] ?? 0), 2);

                return ['id' => $u->id, 'name' => $u->name] + $d;
            })->values()->all();

        $totalIncome = $ie['income'];
        $totalExpense = round($ie['consumption'] + $ie['financial'], 2);
        $otherIncome = round($totalIncome - array_sum(array_column($items, 'income')), 2);
        $otherExpense = round($totalExpense - array_sum(array_column($items, 'expense')), 2);
        $common = $detail(null);
        if ($otherIncome != 0 || $otherExpense != 0 || $common['pending'] != 0) {
            $items[] = ['id' => null, 'name' => 'Chung'] + array_merge($common, ['income' => $otherIncome, 'expense' => $otherExpense]);
        }

        $items = array_map(fn ($i) => $i + [
            'net' => round($i['income'] - $i['expense'], 2),
            'expense_share' => $totalExpense > 0 ? round($i['expense'] / $totalExpense * 100, 1) : 0,
            'income_share' => $totalIncome > 0 ? round($i['income'] / $totalIncome * 100, 1) : 0,
        ], $items);

        return [
            'items' => $items,
            'total' => [
                'income' => $totalIncome,
                'expense' => $totalExpense,
                'pending' => round(array_sum(array_column($items, 'pending')), 2),
                'count' => array_sum(array_column($items, 'count')),
                'net' => round($totalIncome - $totalExpense, 2),
            ],
            'scope' => 'Theo thành viên thực hiện giao dịch. Chi = đã thanh toán; "Chờ thanh toán" = đã nhập chưa tích. '
                .'Lãi/phí vay thuộc người được giao khoản vay. "Chung" gồm khoản vay chung và giao dịch chưa gán thành viên',
        ];
    }

    /** @var array<string, array> */
    private array $remainingActualCache = [];

    /**
     * Còn lại thực tế cuối tháng tài chính (lũy kế, cùng cấu trúc với Còn lại kế hoạch):
     *   Tự tính = Còn lại thực tế tháng trước + Thu − Chi − Thẻ − Trả vay − Gửi tích lũy.
     *   Thu = đã nhận; Chi = khoản chi đã tích "Đã thanh toán" (có hay không trừ ví), KHÔNG gồm chi bằng thẻ;
     *   Thẻ = số đã thanh toán sao kê; Trả vay = gốc + lãi + phí đã trả.
     *   Tháng có nhập tay (finance_periods.remaining_actual) → Còn lại thực tế = số nhập tay, tháng sau lấy làm đầu kỳ.
     *
     * @return array{actual: float, computed: float, actual_input: ?float, opening: float, opening_source: string,
     *   income: float, expense: float, card: float, loan: float, saving: float}
     */
    public function remainingActual(Family $family, int $year, int $month): array
    {
        $target = $year * 12 + $month;
        $cacheKey = $family->id.':'.$target;
        if (isset($this->remainingActualCache[$cacheKey])) {
            return $this->remainingActualCache[$cacheKey];
        }

        $inputs = $family->periods()->whereNotNull('remaining_actual')
            ->whereRaw('year * 12 + month <= ?', [$target])->get(['year', 'month', 'remaining_actual'])
            ->mapWithKeys(fn ($p) => [$p->year * 12 + $p->month => (float) $p->remaining_actual]);

        // Tháng bắt đầu: tháng có dữ liệu sớm nhất (giao dịch, trả vay, gửi tích lũy, nhập tay).
        $firstDates = array_filter([
            $family->transactions()->spent()->min('report_date'),
            $family->creditCardPayments()->where('status', 'confirmed')->min('payment_date'),
            $family->liabilityPayments()->where('status', 'confirmed')->min('payment_date'),
            AssetContribution::where('family_id', $family->id)->where('status', 'confirmed')->min('contribution_date'),
        ]);
        $starts = array_map(function ($d) use ($family) {
            [$y, $m] = $family->periodOf(CarbonImmutable::parse($d));

            return $y * 12 + $m;
        }, array_values($firstDates));
        if ($inputs->isNotEmpty()) {
            $starts[] = $inputs->keys()->min();
        }
        $from = $starts ? min(min($starts), $target) : $target;

        $balance = 0.0;
        $result = null;
        for ($k = $from; $k <= $target; $k++) {
            $y = intdiv($k - 1, 12);
            $m = $k - $y * 12;
            $opening = $balance;
            [$start, $end] = $family->periodRange($y, $m);
            $ie = $this->incomeExpense($family, $start, $end);
            $expense = $ie['expense_non_card'];
            $loan = round($ie['loan_principal_paid'] + $ie['loan_costs'], 2);
            // Gửi / rút theo kế hoạch tích lũy thêm: tiền đã tính ở khoản thu/chi tương ứng → không trừ lại.
            $saving = round((float) AssetContribution::where('family_id', $family->id)->where('status', 'confirmed')
                ->whereNull('plan_item_id')
                ->whereBetween('contribution_date', [$start->toDateString(), $end->toDateString()])->sum('amount'), 2);
            $computed = round($opening + $ie['income'] - $expense - $ie['card_payments'] - $loan - $saving, 2);
            $input = $inputs[$k] ?? null;
            $balance = $input ?? $computed;
            $result = $this->remainingActualCache[$family->id.':'.$k] = [
                'actual' => round($balance, 2),
                'computed' => $computed,
                'actual_input' => $input !== null ? round($input, 2) : null,
                'opening' => round($opening, 2),
                // actual = Còn lại thực tế tháng trước; none = chưa có dữ liệu trước đó (bắt đầu từ 0).
                'opening_source' => $k === $from ? 'none' : 'actual',
                'income' => $ie['income'],
                'expense' => $expense, // chi đã thanh toán, không gồm chi bằng thẻ
                'card' => $ie['card_payments'], // thanh toán sao kê thẻ
                'loan' => $loan, // trả vay: gốc + lãi + phí
                'saving' => $saving,
            ];
        }

        return $result;
    }

    /**
     * Còn lại thực tế cuối tháng của một thành viên — cùng công thức với cả nhà (lũy kế), chỉ phần của thành viên:
     *   = Còn lại tháng trước + Thu − Chi (đã thanh toán, không gồm chi bằng thẻ) − Thẻ − Trả vay − Gửi tích lũy.
     *   Thu/Chi theo người thực hiện; Thẻ = thanh toán sao kê thẻ của thành viên (người tạo thẻ);
     *   Vay / Tích lũy = khoản vay / tài sản giao cho thành viên. Không có số nhập tay.
     *
     * @return array{actual: float, opening: float, income: float, expense: float, card: float, loan: float, saving: float}
     */
    public function memberRemainingActual(Family $family, int $year, int $month, int $memberId): array
    {
        $target = $year * 12 + $month;
        $cacheKey = $family->id.':'.$memberId.':';
        if (isset($this->memberRemainingCache[$cacheKey.$target])) {
            return $this->memberRemainingCache[$cacheKey.$target];
        }
        $txs = fn () => $family->transactions()->spent()->where('performed_by', $memberId);
        $cardIds = $this->memberCardIds($family, $memberId);
        $loanIds = $this->memberLoanIds($family, $memberId);
        $assetIds = $this->memberAssetIds($family, $memberId);
        $cardPay = fn () => $family->creditCardPayments()->where('status', 'confirmed')->whereIn('credit_card_id', $cardIds);
        $loanPay = fn () => $family->liabilityPayments()->where('status', 'confirmed')->whereIn('liability_id', $loanIds);
        // Gửi / rút theo kế hoạch tích lũy thêm đã tính ở khoản thu/chi → không trừ lại.
        $saving = fn () => AssetContribution::where('family_id', $family->id)->where('status', 'confirmed')->whereNull('plan_item_id')
            ->whereIn('asset_id', $assetIds);

        $firstDates = array_filter([
            $txs()->min('report_date'),
            $cardPay()->min('payment_date'),
            $loanPay()->min('payment_date'),
            $saving()->min('contribution_date'),
        ]);
        $starts = array_map(function ($d) use ($family) {
            [$y, $m] = $family->periodOf(CarbonImmutable::parse($d));

            return $y * 12 + $m;
        }, array_values($firstDates));
        $from = $starts ? min(min($starts), $target) : $target;

        $balance = 0.0;
        $row = null;
        for ($k = $from; $k <= $target; $k++) {
            $y = intdiv($k - 1, 12);
            $m = $k - $y * 12;
            [$start, $end] = $family->periodRange($y, $m);
            $range = [$start->toDateString(), $end->toDateString()];
            $income = round((float) $txs()->where('kind', 'income')->whereBetween('report_date', $range)->sum('amount'), 2);
            $expense = round((float) $txs()->where('kind', 'expense')->where('payment_method', '!=', 'credit_card')
                ->whereBetween('report_date', $range)->sum('amount'), 2);
            $card = round((float) $cardPay()->whereBetween('payment_date', $range)->sum('amount'), 2);
            $loan = round((float) $loanPay()->whereBetween('payment_date', $range)->sum('total_paid'), 2);
            $save = round((float) $saving()->whereBetween('contribution_date', $range)->sum('amount'), 2);
            $opening = $balance;
            $balance = round($opening + $income - $expense - $card - $loan - $save, 2);
            $row = [
                'actual' => $balance,
                'opening' => round($opening, 2),
                'opening_source' => $k === $from ? 'none' : 'actual',
                'income' => $income,
                'expense' => $expense,
                'card' => $card,
                'loan' => $loan,
                'saving' => $save,
            ];
            $this->memberRemainingCache[$cacheKey.$k] = $row;
        }

        return $row;
    }

    /** @var array<string, array> */
    private array $memberRemainingCache = [];

    /**
     * Kế hoạch tháng của một thành viên (cùng cấu trúc với cả nhà): khoản cố định + kế hoạch lẻ giao cho người đó
     * (thu gồm bên nhận chuyển tiền cố định; tích lũy chưa giao ai thuộc người được giao tài sản).
     *  - expense_non_card = chi KH không trả bằng thẻ (chi bằng thẻ trừ Còn lại khi thanh toán thẻ);
     *  - card = KH thanh toán các thẻ của thành viên (người tạo thẻ); loan = kỳ đến hạn của khoản vay được giao.
     *
     * @return array{income: float, expense: float, expense_non_card: float, card: float, loan: float, saving: float, has_plan: bool}
     */
    public function memberPlanTotals(Family $family, int $year, int $month, int $memberId): array
    {
        $cacheKey = "{$family->id}:{$memberId}:{$year}:{$month}";
        if (isset($this->memberPlanCache[$cacheKey])) {
            return $this->memberPlanCache[$cacheKey];
        }
        $recurring = app(RecurringExpenseService::class);
        $key = RecurringExpense::periodKey($year, $month);
        $memberAssets = $this->memberAssetIds($family, $memberId);
        $has = false;
        $fixedOf = fn (string $kind) => $recurring->itemsFor($family, $year, $month, kind: $kind)->where('assignee_id', $memberId);
        $itemsOf = fn (string $kind) => $family->planItems()->where('kind', $kind)
            ->where(fn ($q) => $q->where('assignee_id', $memberId)->when($kind === 'saving', fn ($q) => $q
                ->orWhere(fn ($q) => $q->whereNull('assignee_id')->whereIn('asset_id', $memberAssets))))
            ->whereDate('period', $key)->get(['amount']);
        $totals = [];
        foreach (['income', 'expense', 'saving'] as $kind) {
            $fixed = $fixedOf($kind);
            $items = $itemsOf($kind);
            // Khoản chi có chi tiết giao cho thành viên (không trả bằng thẻ).
            $groups = $kind === 'expense'
                ? $family->expenseGroups()->inPeriod($year, $month)->where('assignee_id', $memberId)->get(['planned_amount'])
                : collect();
            $has = $has || $fixed->isNotEmpty() || $items->isNotEmpty() || $groups->isNotEmpty();
            $totals[$kind] = round((float) $fixed->sum('amount') + (float) $items->sum('amount')
                + (float) $groups->sum('planned_amount'), 2);
            if ($kind === 'expense') {
                $totals['expense_by_card'] = round((float) $fixed->where('payment_method', 'credit_card')->sum('amount'), 2);
            }
        }
        $obligations = app(PlanObligationService::class);
        $loanIds = $this->memberLoanIds($family, $memberId)->all();
        $loans = $loanIds ? collect($obligations->loans($family, $year, $month)['items'])->whereIn('liability_id', $loanIds) : collect();
        $cardIds = $this->memberCardIds($family, $memberId)->all();
        $cards = $cardIds ? collect($obligations->cards($family, $year, $month)['items'])->whereIn('credit_card_id', $cardIds) : collect();
        $planned = fn ($i) => (float) ($i['planned'] ?? $i['amount']);

        return $this->memberPlanCache[$cacheKey] = [
            'income' => $totals['income'],
            'expense' => $totals['expense'],
            'expense_non_card' => round($totals['expense'] - $totals['expense_by_card'], 2),
            'expense_by_card' => $totals['expense_by_card'],
            'card' => round((float) $cards->sum($planned), 2),
            'loan' => round((float) $loans->sum($planned), 2),
            'saving' => $totals['saving'],
            'has_plan' => $has || $loans->isNotEmpty() || $cards->isNotEmpty(),
            // Dùng cho dự báo tháng hiện tại.
            '_cards' => $cards->values()->all(),
            '_loans' => $loans->values()->all(),
        ];
    }

    /** @var array<string, array> */
    private array $memberPlanCache = [];

    /** @var array<string, array> */
    private array $memberRemainingPlanCache = [];

    /**
     * Còn lại kế hoạch của thành viên — cùng cách tính với cả nhà (remainingPlanned), chỉ phần của người đó:
     *  - Tháng đã qua / tương lai: đầu tháng + Thu KH − Chi KH (không gồm chi bằng thẻ) − Thẻ KH − Vay KH − Tích lũy KH.
     *    Đầu tháng = Còn lại thực tế tháng trước (tháng trước đã qua / đang diễn ra), không thì KH tháng trước (lũy kế).
     *  - Tháng hiện tại (dự báo): Còn lại thực tế của thành viên + thu chưa nhận − phần chưa thanh toán của chi, thẻ, vay, tích lũy được giao.
     *
     * @return array<string, mixed>
     */
    public function memberRemainingPlanned(Family $family, int $year, int $month, int $memberId): array
    {
        $target = $year * 12 + $month;
        [$cy, $cm] = $family->periodOf(now());
        $current = $cy * 12 + $cm;
        $result = null;
        $prev = null;
        for ($k = min($target, $current); $k <= $target; $k++) {
            $y = intdiv($k - 1, 12);
            $m = $k - $y * 12;
            $cacheKey = "{$family->id}:{$memberId}:{$k}";
            if (! isset($this->memberRemainingPlanCache[$cacheKey])) {
                $plan = $this->memberPlanTotals($family, $y, $m, $memberId);
                if ($prev === null) {
                    $p = CarbonImmutable::create($y, $m, 1)->subMonth();
                    $opening = $this->memberRemainingActual($family, $p->year, $p->month, $memberId)['actual'];
                    $openingSource = 'actual';
                } else {
                    $opening = $prev;
                    $openingSource = 'planned';
                }
                $row = [
                    'opening' => round($opening, 2),
                    'opening_source' => $openingSource,
                    'income_planned' => $plan['income'],
                    'expense_planned' => $plan['expense_non_card'],
                    'expense_by_card' => $plan['expense_by_card'],
                    'card_planned' => $plan['card'],
                    'loan_planned' => $plan['loan'],
                    'saving_planned' => $plan['saving'],
                    'has_plan' => $plan['has_plan'],
                    'planned' => round($opening + $plan['income'] - $plan['expense_non_card'] - $plan['card']
                        - $plan['loan'] - $plan['saving'], 2),
                ];
                if ($k === $current) {
                    $row = $this->memberForecast($family, $y, $m, $memberId, $plan) + $row;
                    $row['planned'] = $row['forecast'];
                    unset($row['forecast']);
                }
                $this->memberRemainingPlanCache[$cacheKey] = $row;
            }
            $result = $this->memberRemainingPlanCache[$cacheKey];
            $prev = $result['planned'];
        }

        return $result;
    }

    /** Dự báo Còn lại cuối tháng hiện tại của thành viên: thực tế hiện tại + thu chưa nhận − phần kế hoạch chưa thanh toán (KH − TT). */
    private function memberForecast(Family $family, int $y, int $m, int $memberId, array $plan): array
    {
        $recurring = app(RecurringExpenseService::class);
        // Chưa tích: phần KH chưa thực hiện, nhưng không ít hơn số đã ghi nhận mà chưa thanh toán / chưa nhận.
        $left = fn (array $i) => ($i['paid'] ?? false) ? 0.0
            : max((float) $i['amount'] - (float) ($i['confirmed_amount'] ?? 0),
                (float) ($i['actual'] ?? 0) - (float) ($i['confirmed_amount'] ?? 0), 0);
        // Chi cố định (không trả bằng thẻ) / thu cố định + kế hoạch lẻ được giao: phần chưa thanh toán / chưa nhận.
        $flowLeft = function (string $kind) use ($family, $y, $m, $memberId, $recurring, $left): float {
            $sum = (float) collect($recurring->forPeriod($family, $y, $m, $kind)['items'])
                ->where('assignee_id', $memberId)->where('is_skipped', false)
                ->when($kind === 'expense', fn ($c) => $c->where('payment_method', '!=', 'credit_card'))->sum($left);
            $planItems = app(PlanItemService::class)->present($family->planItems()->where('kind', $kind)->where('assignee_id', $memberId)
                ->whereDate('period', RecurringExpense::periodKey($y, $m))->get());
            foreach ($planItems as $pi) {
                $sum += $pi['paid'] ? 0 : max((float) $pi['amount'] - (float) $pi['actual_amount'], (float) $pi['pending_amount'], 0);
            }
            if ($kind === 'expense') {
                foreach ($family->expenseGroups()->inPeriod($y, $m)->where('assignee_id', $memberId)->get() as $g) {
                    $sum += $g->plannedLeft();
                }
            }

            return $sum;
        };
        $expenseLeft = $flowLeft('expense');
        $incomeLeft = $flowLeft('income');
        // Tích lũy: khoản gửi cố định + kế hoạch lẻ của thành viên, phần chưa gửi (cùng cách với cả nhà).
        $memberAssets = $this->memberAssetIds($family, $memberId);
        $fixed = $recurring->itemsFor($family, $y, $m, kind: 'saving')->where('assignee_id', $memberId);
        $extra = PlanItem::where('family_id', $family->id)->where('kind', 'saving')
            ->where(fn ($q) => $q->where('assignee_id', $memberId)->orWhere(fn ($q) => $q->whereNull('assignee_id')->whereIn('asset_id', $memberAssets)))
            ->whereDate('period', RecurringExpense::periodKey($y, $m))->orderBy('id')->get(['id', 'name', 'amount', 'asset_id', 'paid_at']);
        [$fixed, $extra] = $this->savingLeft($family, $y, $m, $fixed, $extra);
        $savingLeft = (float) $fixed->sum('amount') + (float) $extra->sum('amount');
        $unpaid = fn (array $items) => (float) collect($items)->where('paid', false)->sum(fn ($i) => (float) ($i['planned'] ?? $i['amount']));
        $actualNow = $this->memberRemainingActual($family, $y, $m, $memberId)['actual'];
        $row = [
            'mode' => 'forecast',
            'actual_now' => $actualNow,
            'income_left' => round($incomeLeft, 2),
            'expense_left' => round($expenseLeft, 2),
            'card_left' => round($unpaid($plan['_cards']), 2),
            'loan_left' => round($unpaid($plan['_loans']), 2),
            'saving_left' => round($savingLeft, 2),
        ];
        $row['forecast'] = round($actualNow + $row['income_left'] - $row['expense_left'] - $row['card_left'] - $row['loan_left'] - $row['saving_left'], 2);

        return $row;
    }

    /**
     * Timeline 12 tháng của một thành viên (cùng cấu trúc với timeline cả nhà), chỉ phần của người đó:
     *  - Thực tế: Thu/Chi theo người thực hiện (Chi = chi không bằng thẻ + thanh toán thẻ của người đó), Vay = khoản vay được giao,
     *    Còn lại = cộng dồn của thành viên, Tích lũy = giá trị tài sản được giao cuối tháng.
     *  - Kế hoạch: Còn lại = đầu tháng (thực tế tháng trước; tháng tương lai = KH tháng trước) + Thu − Chi − Vay − Gửi tích lũy KH.
     */
    public function memberTimeline(Family $family, int $year, int $memberId): array
    {
        [$cy, $cm] = $family->periodOf(now());
        $current = $cy * 12 + $cm;
        $months = [];
        $prevPlannedAcc = $this->accumulationPlanned($family, $year - 1, 12, $memberId)['planned'];
        $prevActualAcc = $this->memberAssetsValueAt($family, $family->periodRange($year - 1, 12)[1], $memberId);
        for ($m = 1; $m <= 12; $m++) {
            $key = $year * 12 + $m;
            $status = $key < $current ? 'past' : ($key === $current ? 'current' : 'future');
            [$start, $end] = $family->periodRange($year, $m);
            $plan = $this->memberPlanTotals($family, $year, $m, $memberId);
            // Còn lại KH: cùng cách với cả nhà (tháng hiện tại = dự báo từ thực tế).
            $remainingPlanned = $this->memberRemainingPlanned($family, $year, $m, $memberId)['planned'];
            $accPlanned = $this->accumulationPlanned($family, $year, $m, $memberId)['planned'];

            $actual = null;
            if ($status !== 'future') {
                $ra = $this->memberRemainingActual($family, $year, $m, $memberId);
                $acc = $this->memberAssetsValueAt($family, $end, $memberId);
                $actual = [
                    'income' => $ra['income'],
                    'expense' => round($ra['expense'] + $ra['card'], 2),
                    ...$this->spentExpenseByMethod($family, $start, $end, $memberId),
                    'loan' => $ra['loan'],
                    'remaining' => $ra['actual'],
                    'saving' => round($acc - $prevActualAcc, 2),
                    'accumulation' => $acc,
                    'total_assets' => round($ra['actual'] + $acc, 2),
                ];
            }

            $months[] = [
                'year' => $year,
                'month' => $m,
                'start' => $start->toDateString(),
                'end' => $end->toDateString(),
                'status' => $status,
                'planned' => [
                    'income' => $plan['income'],
                    'expense' => round($plan['expense_non_card'] + $plan['card'], 2),
                    'expense_all' => $plan['expense'],
                    'expense_card' => $plan['expense_by_card'],
                    'loan' => $plan['loan'],
                    'remaining' => $remainingPlanned,
                    'saving' => round($accPlanned - $prevPlannedAcc, 2),
                    'accumulation' => $accPlanned,
                    'total_assets' => round($remainingPlanned + $accPlanned, 2),
                ],
                'actual' => $actual,
            ];
            $prevPlannedAcc = $accPlanned;
            $prevActualAcc = $actual['accumulation'] ?? $prevActualAcc;
        }

        $first = $family->transactions()->where('performed_by', $memberId)->min('report_date');

        return [
            'year' => $year,
            'member_id' => $memberId,
            'current' => ['year' => $cy, 'month' => $cm],
            'first_year' => $first ? $family->periodOf(CarbonImmutable::parse($first))[0] : $cy,
            'months' => $months,
        ];
    }

    /** @var array<string, array{planned: float, opening: float}> */
    private array $remainingPlanCache = [];

    /**
     * Còn lại kế hoạch (tự tính, không nhập tay):
     *   = Còn lại đầu tháng + Thu KH − Chi KH (không gồm chi bằng thẻ) − Thẻ (KH thanh toán thẻ trong tháng)
     *     − Vay (gốc + lãi) − Tích lũy.
     * Riêng tháng hiện tại: = Còn lại thực tế (ví, đã gồm thu đã nhận) + thu chưa nhận − phần chưa thanh toán của chi, thẻ, vay, tích lũy
     *     (khoản đã thanh toán = 0, chưa thanh toán = KH − TT).
     * Còn lại đầu tháng = Còn lại thực tế cuối tháng trước (tháng trước đã qua/đang diễn ra);
     * tháng trước còn ở tương lai thì lấy Còn lại kế hoạch của tháng trước (lũy kế kế hoạch).
     *
     * @return array<string, float>
     */
    public function remainingPlanned(Family $family, int $year, int $month): array
    {
        $target = $year * 12 + $month;
        [$cy, $cm] = $family->periodOf(now());
        $current = $cy * 12 + $cm;
        // Tháng trước đã kết thúc → đầu kỳ = thực tế tháng trước; tháng ở xa trong tương lai → lũy kế kế hoạch từ tháng hiện tại
        // (đầu kỳ tháng sau = dự báo cuối tháng hiện tại). Kế hoạch sửa tay của tháng chưa kết thúc → làm đầu kỳ cho tháng sau.
        $from = min($target, $current);
        $opening = null;
        $openingSource = null;
        $result = null;
        for ($k = $from; $k <= $target; $k++) {
            $y = intdiv($k - 1, 12);
            $m = $k - $y * 12;
            $cacheKey = $family->id.':'.$k;
            if (! isset($this->remainingPlanCache[$cacheKey])) {
                if ($opening === null) {
                    $p = CarbonImmutable::create($y, $m, 1)->subMonth();
                    // Tháng trước đã kết thúc (hiện tại thuộc tháng tài chính sau đó) → đầu kỳ luôn = thực tế tháng trước,
                    // bỏ qua kế hoạch cuối tháng sửa tay của tháng đó.
                    $prevEnded = $k - 1 < $current;
                    $prevInput = $prevEnded ? null : $family->period($p->year, $p->month)->remaining_planned;
                    $opening = $prevInput !== null
                        ? (float) $prevInput
                        : $this->remainingActual($family, $p->year, $p->month)['actual'];
                    $openingSource = $prevInput !== null ? 'planned_input' : 'actual';
                }
                $period = $family->period($y, $m);
                $plan = $this->budgetSummary($family, $period->id, $y, $m);
                // Cùng cấu trúc với thực tế: chi bằng thẻ tính vào Chi (lúc chi), không trừ thêm khi thanh toán thẻ;
                // chỉ trừ thêm kế hoạch loại "Thẻ" (chi tiêu dự kiến trên thẻ ngoài các khoản chi cố định).
                // Chi bằng thẻ không trừ lúc chi mà trừ khi thanh toán sao kê (Thẻ = kế hoạch trả thẻ của tháng).
                $expenseNonCard = round($plan['expense'] - $plan['expense_by_card'], 2);
                $computed = round($opening + $plan['income'] - $expenseNonCard
                    - $plan['card'] - $plan['loan'] - $plan['saving'], 2);
                $forecast = [];
                if ($k === $current) {
                    // Tháng hiện tại: Còn lại thực tế (= ví, đã gồm thu đã nhận) + thu kế hoạch chưa nhận − phần chưa
                    // thanh toán của chi, thẻ, vay, tích lũy. Khoản đã thanh toán / đã nhận → còn lại = 0; chưa → KH − TT.
                    $ra = $this->remainingActual($family, $y, $m);
                    $obligations = app(PlanObligationService::class);
                    $unpaid = fn (array $items) => round((float) collect($items)->where('paid', false)
                        ->sum(fn ($i) => (float) ($i['planned'] ?? $i['amount'])), 2);
                    $forecast = [
                        'mode' => 'forecast',
                        'actual_now' => $ra['actual'],
                        'income_left' => $this->remainingDetail($family, $y, $m, 'income')['left'],
                        'expense_left' => $this->remainingDetail($family, $y, $m, 'expense')['left'],
                        'card_left' => $unpaid($obligations->cards($family, $y, $m)['items']),
                        'loan_left' => $unpaid($obligations->loans($family, $y, $m)['items']),
                        'saving_left' => $this->remainingDetail($family, $y, $m, 'saving')['left'],
                    ];
                    $computed = round($ra['actual'] + $forecast['income_left'] - $forecast['expense_left'] - $forecast['card_left']
                        - $forecast['loan_left'] - $forecast['saving_left'], 2);
                }
                $input = $period->remaining_planned !== null ? round((float) $period->remaining_planned, 2) : null;
                $this->remainingPlanCache[$cacheKey] = $forecast + [
                    'planned' => $input ?? $computed,
                    'computed' => $computed,
                    'planned_input' => $input,
                    // Nguồn đầu kỳ: actual = thực tế tháng trước, planned_input = KH tháng trước sửa tay, planned = KH tháng trước.
                    'opening_source' => $openingSource ?? 'planned',
                    'opening' => round($opening, 2),
                    'income_planned' => $plan['income'],
                    'expense_planned' => $expenseNonCard, // không gồm chi bằng thẻ
                    'expense_by_card' => $plan['expense_by_card'],
                    'card_planned' => $plan['card'], // kế hoạch thanh toán thẻ trong tháng
                    'loan_planned' => $plan['loan'],
                    'saving_planned' => $plan['saving'],
                ];
            }
            $result = $this->remainingPlanCache[$cacheKey];
            $opening = $result['planned'];
            $openingSource = $result['planned_input'] !== null ? 'planned_input' : 'planned';
        }

        return $result;
    }

    /**
     * Chi tiết một dòng của Còn lại theo từng khoản: Còn lại = KH − TT (đã trả / đã nhận / đã gửi).
     *  - expense: chi cố định (không trả bằng thẻ) + dự kiến thêm theo danh mục; TT = khoản chi đã thanh toán, không gồm thẻ.
     *  - income : thu cố định + dự kiến thêm theo danh mục; TT = khoản thu đã nhận.
     *  - saving : gửi tích lũy cố định + kế hoạch lẻ; TT = số đã gửi vào tài sản.
     * TT không khớp khoản kế hoạch nào → dòng "ngoài kế hoạch" (KH = 0). Tổng khớp với dòng tương ứng của Còn lại.
     */
    public function remainingDetail(Family $family, int $year, int $month, string $kind): array
    {
        [$start, $end] = $family->periodRange($year, $month);
        $range = [$start->toDateString(), $end->toDateString()];
        $rows = [];
        // Đã thanh toán / đã nhận / đã gửi → còn lại = 0. Chưa: KH − TT; TT vượt KH → còn lại = TT (số thực tế phải trả).
        // Khoản ngoài kế hoạch luôn đã thực hiện.
        $row = fn (string $name, ?string $category, float $planned, float $actual, string $type, ?string $note = null,
            ?bool $paid = null) => [
                'name' => $name,
                'category' => $category,
                'planned' => round($planned, 2),
                'actual' => round($actual, 2),
                'paid' => $paid ??= $type === 'unplanned',
                'left' => $paid ? 0.0 : round($planned >= $actual ? $planned - $actual : $actual, 2),
                'type' => $type, // fixed | group | item | extra | unplanned
                'note' => $note,
            ];
        $periodItems = collect(app(RecurringExpenseService::class)->forPeriod($family, $year, $month, $kind)['items'])
            ->keyBy('id');
        $paidIds = $periodItems->where('paid', true)->keys()->all();
        // TT khoản cố định chưa tích: gồm cả số thực tế đã ghi nhận nhưng chưa thanh toán.
        $fixedActual = fn (array $i, float $done) => in_array($i['id'], $paidIds) ? $done
            : max($done, (float) ($periodItems[$i['id']]['actual'] ?? 0));
        // Còn lại của khoản cố định chưa tích: phần KH chưa thực hiện, nhưng không ít hơn số đã ghi nhận mà chưa
        // thanh toán / chưa nhận (số đó chưa vào ví). [$done] = số đã thanh toán / đã nhận / đã gửi.
        $fixedRow = function (string $name, ?string $category, array $i, float $done, string $note) use ($row, $fixedActual, $paidIds) {
            $r = $row($name, $category, (float) $i['amount'], $fixedActual($i, $done), 'fixed', $note, in_array($i['id'], $paidIds));
            if (! $r['paid']) {
                $r['left'] = round(max((float) $i['amount'] - $done, $r['actual'] - $done, 0), 2);
            }

            return $r;
        };

        if ($kind === 'saving') {
            $fixed = app(RecurringExpenseService::class)->itemsFor($family, $year, $month, kind: 'saving');
            $done = AssetContribution::where('family_id', $family->id)->where('status', 'confirmed')
                ->whereBetween('contribution_date', $range)->with('asset:id,name')->get();
            $fixedIds = $fixed->pluck('id')->all();
            foreach ($fixed as $i) {
                $rows[] = $fixedRow($i['name'] ?: ($i['asset']?->name ?? 'Tích lũy'), null, $i,
                    (float) $done->where('recurring_expense_id', $i['id'])->sum('amount'), 'Ngày '.$i['day_of_month']);
            }
            // Số gửi lẻ (không theo khoản cố định), theo tài sản; trừ dần vào kế hoạch lẻ cùng tài sản.
            // Gửi / rút theo kế hoạch tích lũy thêm đã tích: tiền nằm ở khoản thu/chi → dòng đã thanh toán, không cộng lại.
            $loose = $done->reject(fn ($c) => in_array($c->recurring_expense_id, $fixedIds) || $c->plan_item_id)
                ->groupBy('asset_id')->map(fn ($g) => (float) $g->sum('amount'))->all();
            foreach (PlanItem::where('family_id', $family->id)->where('kind', 'saving')
                ->whereDate('period', RecurringExpense::periodKey($year, $month))->orderBy('id')->get() as $p) {
                if ($p->paid_at) {
                    $rows[] = $row($p->name, null, (float) $p->amount, (float) $p->amount, 'extra', 'Đã ghi vào thu/chi', true);

                    continue;
                }
                $used = $p->amount > 0 ? min((float) $p->amount, $loose[$p->asset_id] ?? 0) : 0;
                if ($p->asset_id && $used > 0) {
                    $loose[$p->asset_id] -= $used;
                }
                $rows[] = $row($p->name, null, (float) $p->amount, $used, 'extra');
            }
            foreach ($loose as $assetId => $amount) {
                if (round($amount, 2) != 0) {
                    $rows[] = $row($done->firstWhere('asset_id', $assetId)?->asset?->name ?? 'Tích lũy', null, 0, $amount, 'unplanned');
                }
            }
        } else {
            $fixed = app(RecurringExpenseService::class)->itemsFor($family, $year, $month, kind: $kind)
                ->when($kind === 'expense', fn ($c) => $c->where('payment_method', '!=', 'credit_card'));
            $done = $family->transactions()->spent()->where('kind', $kind)
                ->when($kind === 'expense', fn ($q) => $q->where('payment_method', '!=', 'credit_card'))
                ->whereBetween('report_date', $range)->with('category:id,name')->get();
            $fixedIds = $fixed->pluck('id')->all();
            foreach ($fixed as $i) {
                $rows[] = $fixedRow($i['name'] ?: ($i['category']?->name ?? ''), $i['category']?->name, $i,
                    (float) $done->where('recurring_expense_id', $i['id'])->sum('amount'), 'Ngày '.$i['day_of_month']);
            }
            $loose = $done->reject(fn ($t) => $t->recurring_expense_id && in_array($t->recurring_expense_id, $fixedIds));
            if ($kind === 'expense') {
                // Khoản chi có chi tiết của tháng: KH = dự kiến, TT = chi tiết (chưa tích: gồm cả chi tiết chưa thanh toán).
                $groups = $family->expenseGroups()->inPeriod($year, $month)->orderBy('id')->get();
                $recorded = $family->transactions()->where('kind', 'expense')->where('status', 'confirmed')
                    ->where('payment_method', '!=', 'credit_card')->whereNull('recurring_expense_id')
                    ->whereIn('expense_group_id', $groups->pluck('id'))->whereBetween('report_date', $range)
                    ->selectRaw('expense_group_id, SUM(amount) as total')->groupBy('expense_group_id')->pluck('total', 'expense_group_id');
                foreach ($groups as $g) {
                    $spent = (float) $loose->where('expense_group_id', $g->id)->sum('amount');
                    $paid = $g->paid_at !== null;
                    $rows[] = $row($g->name, null, (float) $g->planned_amount,
                        $paid ? $spent : max($spent, (float) ($recorded[$g->id] ?? 0)), 'group', 'Có chi tiết', $paid);
                }
                $loose = $loose->reject(fn ($t) => $t->expense_group_id && $groups->contains('id', $t->expense_group_id));
            }
            // Kế hoạch phát sinh thêm theo từng khoản: TT = giao dịch gắn vào khoản.
            // Còn lại = phần KH chưa chi, nhưng không ít hơn số đã ghi nhận mà chưa thanh toán.
            $planItems = PlanItem::where('family_id', $family->id)->where('kind', $kind)
                ->whereDate('period', RecurringExpense::periodKey($year, $month))->with('category:id,name')->orderBy('id')->get();
            // Đã ghi nhận nhưng chưa thanh toán (chi) / chưa nhận (thu nháp).
            $pendingByItem = ($kind === 'expense'
                ? $family->transactions()->unpaidExpense()->where('payment_method', '!=', 'credit_card')
                : $family->transactions()->where('kind', 'income')->where('status', 'draft'))
                ->whereIn('plan_item_id', $planItems->pluck('id'))->whereBetween('report_date', $range)
                ->selectRaw('plan_item_id, SUM(amount) as total')->groupBy('plan_item_id')->pluck('total', 'plan_item_id');
            foreach ($planItems as $pi) {
                $spent = (float) $loose->where('plan_item_id', $pi->id)->sum('amount');
                $pend = (float) ($pendingByItem[$pi->id] ?? 0);
                // Đã tích → 0; chưa: phần KH chưa chi, nhưng không ít hơn số đã ghi nhận mà chưa thanh toán.
                $r = $row($pi->name, $pi->category?->name, (float) $pi->amount, $spent, 'item', $pi->category?->name, false);
                $r['paid'] = $pi->paid_at !== null;
                $r['left'] = $r['paid'] ? 0.0 : round(max((float) $pi->amount - $spent, $pend, 0), 2);
                $rows[] = $r;
            }
            $loose = $loose->reject(fn ($t) => $t->plan_item_id && $planItems->contains('id', $t->plan_item_id));
            $budgets = $family->budgets()->where('finance_period_id', $family->period($year, $month)->id)
                ->join('categories', 'categories.id', '=', 'budgets.category_id')->where('categories.type', $kind)
                ->where('budgets.planned_amount', '!=', 0)
                ->get(['budgets.category_id', 'categories.name as name', 'budgets.planned_amount as amount']);
            foreach ($budgets as $b) {
                $rows[] = $row($b->name, $b->name, (float) $b->amount,
                    (float) $loose->where('category_id', $b->category_id)->sum('amount'), 'extra');
            }
            $budgetCats = $budgets->pluck('category_id')->all();
            foreach ($loose->reject(fn ($t) => in_array($t->category_id, $budgetCats))->groupBy('category_id') as $g) {
                $cat = $g->first()->category?->name;
                $name = $g->count() === 1 ? ($g->first()->description ?: $cat) : ($cat ?? 'Khác');
                $rows[] = $row($name ?? 'Khác', $cat, 0, (float) $g->sum('amount'), 'unplanned',
                    $g->count() > 1 ? $g->count().' khoản' : null);
            }
        }

        return [
            'kind' => $kind,
            'planned' => round(array_sum(array_column($rows, 'planned')), 2),
            'actual' => round(array_sum(array_column($rows, 'actual')), 2),
            'left' => round(array_sum(array_column($rows, 'left')), 2),
            'items' => $rows,
        ];
    }

    /** Tổng dự kiến: nhập tay theo danh mục + khoản chi cố định hàng tháng. */
    private function budgetSummary(Family $family, int $periodId, int $year, int $month): array
    {
        return $this->budgetSummaryCache["{$family->id}:{$periodId}"] ??= $this->computeBudgetSummary($family, $periodId, $year, $month);
    }

    /** @var array<string, array> */
    private array $budgetSummaryCache = [];

    private function computeBudgetSummary(Family $family, int $periodId, int $year, int $month): array
    {
        $rows = $family->budgets()->where('finance_period_id', $periodId)
            ->join('categories', 'categories.id', '=', 'budgets.category_id')
            ->selectRaw('categories.type as type, SUM(budgets.planned_amount) as total')
            ->groupBy('categories.type')->pluck('total', 'type');
        $items = app(RecurringExpenseService::class)->itemsFor($family, $year, $month, kind: null);
        $recurring = $items->groupBy('kind')->map(fn ($g) => (float) $g->sum('amount'));
        // Chi cố định trả bằng thẻ (thông tin; đã nằm trong Chi kế hoạch).
        $expenseByCard = (float) $items->where('kind', 'expense')->where('payment_method', 'credit_card')->sum('amount');
        // Chuyển tiền cố định: bên chi nằm trong Chi kế hoạch, bên nhận là thu kế hoạch (Thu − Chi không đổi).
        $transferIn = (float) $items->where('kind', 'expense')->where('is_transfer', true)->sum('amount');
        $recurring['income'] = ($recurring['income'] ?? 0) + $transferIn;
        $obligations = app(PlanObligationService::class);
        // Khoản chi có chi tiết áp dụng cho tháng: kế hoạch chi của tháng (không trả bằng thẻ).
        $groups = round((float) $family->expenseGroups()->inPeriod($year, $month)->sum('planned_amount'), 2);

        // Kế hoạch thu/chi phát sinh thêm theo từng khoản.
        $incomeItems = PlanItem::totalFor($family->id, 'income', $year, $month);
        $expenseItems = PlanItem::totalFor($family->id, 'expense', $year, $month);

        return [
            'income' => round((float) ($rows['income'] ?? 0) + ($recurring['income'] ?? 0) + $incomeItems, 2),
            'expense' => round((float) ($rows['expense'] ?? 0) + ($recurring['expense'] ?? 0) + $groups + $expenseItems, 2),
            'expense_groups' => $groups,
            // Tách: cố định (thu/chi cố định hàng tháng) và phát sinh thêm (nhập theo danh mục).
            'income_fixed' => round($recurring['income'] ?? 0, 2),
            'expense_fixed' => round($recurring['expense'] ?? 0, 2),
            'expense_by_card' => round($expenseByCard, 2),
            // Kế hoạch loại "Thẻ" (chi tiêu dự kiến trên thẻ, ngoài các khoản chi cố định).
            'card_fixed' => round($recurring['card'] ?? 0, 2),
            // Tiền ra khỏi tài khoản: thẻ = kế hoạch thanh toán thẻ của tháng (tab Kế hoạch → Thẻ);
            // vay = gốc + lãi các kỳ đến hạn; tích lũy = gửi tích lũy cố định.
            'card' => $obligations->cards($family, $year, $month)['planned_total'],
            'loan' => $obligations->loans($family, $year, $month)['planned_total'],
            // Tích lũy = gửi cố định + kế hoạch lẻ của tháng (số âm = rút về, làm tăng Còn lại).
            'saving' => round(($recurring['saving'] ?? 0) + PlanItem::totalFor($family->id, 'saving', $year, $month), 2),
        ];
    }

    /**
     * Ngân sách theo danh mục:
     *  - planned_amount  = recurring_amount (chi cố định hàng tháng) + extra_planned (dự kiến nhập thêm)
     *  - actual_amount   = tổng giao dịch đã thực chi/thu trong tháng (khoản chi: đã tích "Đã thanh toán")
     *  - pending_amount  = khoản chi đã nhập nhưng chưa thanh toán
     */
    public function budgetLines(Family $family, string $type, int $year, int $month): array
    {
        $period = $family->period($year, $month);
        [$start, $end] = $family->periodRange($year, $month);

        $planned = $family->budgets()->where('finance_period_id', $period->id)->get()->keyBy('category_id');
        $actual = $family->transactions()->spent()->where('kind', $type)
            ->whereBetween('report_date', [$start->toDateString(), $end->toDateString()])
            ->selectRaw('category_id, SUM(amount) as total')->groupBy('category_id')->pluck('total', 'category_id');
        // Khoản chi đã nhập nhưng chưa tích "Đã thanh toán".
        $pending = $type === 'expense'
            ? $family->transactions()->unpaidExpense()
                ->whereBetween('report_date', [$start->toDateString(), $end->toDateString()])
                ->selectRaw('category_id, SUM(amount) as total')->groupBy('category_id')->pluck('total', 'category_id')
            : collect();
        $recurring = app(RecurringExpenseService::class)->itemsFor($family, $year, $month, kind: $type)->groupBy('category_id')
            ->map(fn ($g) => (object) ['total' => $g->sum('amount'), 'cnt' => $g->count()]);
        // Thực tế từ khoản cố định (giao dịch gắn khoản cố định) → phần còn lại là phát sinh thêm.
        $recurringActual = $family->transactions()->spent()->where('kind', $type)->whereNotNull('recurring_expense_id')
            ->whereBetween('report_date', [$start->toDateString(), $end->toDateString()])
            ->selectRaw('category_id, SUM(amount) as total')->groupBy('category_id')->pluck('total', 'category_id');
        // Thực tế thuộc khoản chi có chi tiết của tháng (hiện ở mục riêng) → không tính vào phát sinh thêm.
        $groupActual = $type === 'expense'
            ? $family->transactions()->spent()->where('kind', 'expense')->whereNull('recurring_expense_id')
                ->whereIn('expense_group_id', $family->expenseGroups()->inPeriod($year, $month)->select('id'))
                ->whereBetween('report_date', [$start->toDateString(), $end->toDateString()])
                ->selectRaw('category_id, SUM(amount) as total')->groupBy('category_id')->pluck('total', 'category_id')
            : collect();

        // Thực tế gắn vào khoản kế hoạch phát sinh thêm (hiện theo từng khoản) → không tính lại theo danh mục.
        $itemActual = $family->transactions()->spent()->where('kind', $type)->whereNull('recurring_expense_id')
            ->whereNotNull('plan_item_id')
            ->whereBetween('report_date', [$start->toDateString(), $end->toDateString()])
            ->selectRaw('category_id, SUM(amount) as total')->groupBy('category_id')->pluck('total', 'category_id');

        return $family->categories()->where('type', $type)->ordered()->get()
            ->filter(fn ($c) => ! $c->is_hidden || isset($planned[$c->id]) || isset($actual[$c->id]) || isset($recurring[$c->id]) || isset($pending[$c->id]))
            ->map(function ($c) use ($planned, $actual, $recurring, $pending, $recurringActual, $groupActual, $itemActual) {
                $extra = (float) ($planned[$c->id]->planned_amount ?? 0);
                $rec = round((float) ($recurring[$c->id]->total ?? 0), 2);
                $p = round($extra + $rec, 2);
                $a = round((float) ($actual[$c->id] ?? 0), 2);
                $pend = round((float) ($pending[$c->id] ?? 0), 2);
                $recA = round((float) ($recurringActual[$c->id] ?? 0), 2);
                $groupA = round((float) ($groupActual[$c->id] ?? 0), 2) + round((float) ($itemActual[$c->id] ?? 0), 2);

                return [
                    'category_id' => $c->id,
                    'category_name' => $c->name,
                    'is_hidden' => $c->is_hidden,
                    'recurring_amount' => $rec,
                    'recurring_count' => (int) ($recurring[$c->id]->cnt ?? 0),
                    'extra_planned' => $extra,
                    'planned_amount' => $p,
                    'actual_amount' => $a,
                    'difference' => round($a - $p, 2),
                    'note' => $planned[$c->id]->note ?? null,
                    // Mục 18.1: thực tế = đã thanh toán; pending = đã nhập, chưa thanh toán.
                    'pending_amount' => $pend,
                    'outstanding' => round(max($p - $a, 0), 2),
                    // Cố định vs phát sinh thêm.
                    'recurring_actual' => $recA,
                    'group_actual' => $groupA,
                    'extra_actual' => round($a - $recA - $groupA, 2),
                ];
            })->values()->all();
    }

    /** Kế hoạch và thực tế theo loại danh mục Thu / Chi của tháng. */
    public function categoryBreakdown(Family $family, int $year, int $month, ?int $memberId = null): array
    {
        [$start, $end] = $family->periodRange($year, $month);
        $range = [$start->toDateString(), $end->toDateString()];
        $period = RecurringExpense::periodKey($year, $month);
        $recurring = app(RecurringExpenseService::class);
        $result = [];

        foreach (['expense', 'income'] as $type) {
            $amounts = [];
            if ($memberId === null) {
                foreach ($this->budgetLines($family, $type, $year, $month) as $line) {
                    $id = (int) $line['category_id'];
                    $amounts[$id]['planned'] = (float) ($amounts[$id]['planned'] ?? 0) + (float) $line['planned_amount'];
                }
            } else {
                foreach ($recurring->itemsFor($family, $year, $month, kind: $type)->where('assignee_id', $memberId) as $item) {
                    if ($item['category_id'] !== null) {
                        $id = (int) $item['category_id'];
                        $amounts[$id]['planned'] = (float) ($amounts[$id]['planned'] ?? 0) + (float) $item['amount'];
                    }
                }
            }

            $plannedItems = $family->planItems()->where('kind', $type)->whereDate('period', $period)
                ->whereNotNull('category_id')
                ->when($memberId, fn ($q) => $q->where('assignee_id', $memberId))
                ->selectRaw('category_id, SUM(amount) as total')->groupBy('category_id')->get();
            foreach ($plannedItems as $item) {
                $id = (int) $item->category_id;
                $amounts[$id]['planned'] = (float) ($amounts[$id]['planned'] ?? 0) + (float) $item->total;
            }

            $actualItems = $family->transactions()->spent()->where('kind', $type)
                ->when($memberId, fn ($q) => $q->where('performed_by', $memberId))
                ->whereBetween('report_date', $range)
                ->selectRaw('category_id, SUM(amount) as total')->groupBy('category_id')->get();
            foreach ($actualItems as $item) {
                if ($item->category_id !== null) {
                    $id = (int) $item->category_id;
                    $amounts[$id]['actual'] = (float) $item->total;
                }
            }

            $categories = $family->categories()->where('type', $type)->get(['id', 'name'])->keyBy('id');
            $result[$type] = collect($amounts)
                ->map(fn ($amount, $id) => [
                    'category_id' => (int) $id,
                    'name' => $categories[$id]->name ?? 'Khác',
                    'planned' => round((float) ($amount['planned'] ?? 0), 2),
                    'actual' => round((float) ($amount['actual'] ?? 0), 2),
                ])
                ->filter(fn ($item) => $item['planned'] != 0 || $item['actual'] != 0)
                ->sortByDesc(fn ($item) => max($item['planned'], $item['actual']))
                ->values()->all();
        }

        return $result;
    }

    public function cashFlow(Family $family, CarbonImmutable $start, CarbonImmutable $end): array
    {
        $rows = $family->accountEntries()->whereNull('voided_at')
            ->whereBetween('entry_date', [$start->toDateString(), $end->toDateString()])
            ->whereNotIn('flow_type', ['transfer_in', 'transfer_out']) // chuyển nội bộ không phải dòng tiền vào/ra
            ->selectRaw('flow_type, SUM(amount) as total')->groupBy('flow_type')->pluck('total', 'flow_type')
            ->map(fn ($v) => round((float) $v, 2));

        $in = round($rows->filter(fn ($v) => $v > 0)->sum(), 2);
        $out = round(-$rows->filter(fn ($v) => $v < 0)->sum(), 2);

        return [
            'inflow' => $in,
            'outflow' => $out,
            'net' => round($in - $out, 2),
            'by_type' => $rows->all(),
            'scope' => 'Tiền thực vào/ra tài khoản; mua bằng thẻ chưa tính, chỉ tính khi thanh toán thẻ',
        ];
    }

    /**
     * Tài sản ròng. Nguồn chuẩn: số dư tài khoản tiền (financial_accounts) + tài sản (assets, không gồm
     * tài khoản thanh toán; tiền gửi có kỳ hạn nhập ở assets). Không cộng hạn mức thẻ.
     */
    public function netWorth(Family $family): array
    {
        $accounts = $family->accounts()->where('status', 'active')->get()
            ->sum(fn ($a) => (float) $a->currentBalance());
        $assets = $family->assets()->where('status', 'holding')->where('include_in_net_worth', true)->get()
            ->sum(fn ($a) => $a->current_value);
        $cardDebt = $family->creditCards()->get()->sum(fn ($c) => max(0, $c->currentDebt()));
        $loanDebt = $family->liabilities()->whereIn('status', ['active', 'paused'])->get()
            ->sum(fn ($l) => $l->outstandingPrincipal());

        $totalAssets = round($accounts + $assets, 2);
        $totalDebt = round($cardDebt + $loanDebt, 2);

        return [
            'cash_accounts' => round($accounts, 2),
            'assets' => round($assets, 2),
            'total_assets' => $totalAssets,
            'card_debt' => round($cardDebt, 2),
            'loan_debt' => round($loanDebt, 2),
            'total_debt' => $totalDebt,
            'net_worth' => round($totalAssets - $totalDebt, 2),
        ];
    }

    public function dueSoon(Family $family): array
    {
        $limit = now()->addDays(self::DUE_SOON_DAYS)->toDateString();
        $items = [];

        foreach ($family->creditCardStatements()->with('card')->whereDate('due_date', '<=', $limit)
            ->whereColumn('paid_amount', '<', 'statement_amount')->get() as $s) {
            $items[] = [
                'type' => 'credit_card',
                'id' => $s->id,
                'parent_id' => $s->credit_card_id,
                'name' => $s->card?->card_name,
                'due_date' => $s->due_date->toDateString(),
                'amount' => (float) $s->remaining_amount,
                'overdue' => $s->status === 'overdue',
            ];
        }

        $loanIds = $family->liabilities()->where('status', 'active')->pluck('name', 'id');
        $rows = LiabilitySchedule::query()
            ->whereIn('liability_id', $loanIds->keys())
            ->whereHas('version', fn ($q) => $q->where('status', 'applied'))
            ->whereIn('status', ['unpaid', 'partial'])
            ->whereDate('due_date', '<=', $limit)->get();
        foreach ($rows as $r) {
            $items[] = [
                'type' => 'loan',
                'id' => $r->id,
                'parent_id' => $r->liability_id,
                'name' => $loanIds[$r->liability_id],
                'due_date' => $r->due_date->toDateString(),
                'amount' => $r->remaining_due,
                'overdue' => $r->due_date->lt(now()->startOfDay()),
            ];
        }

        usort($items, fn ($a, $b) => strcmp($a['due_date'], $b['due_date']));

        return [
            'total' => round(array_sum(array_column($items, 'amount')), 2),
            'items' => $items,
        ];
    }

    private function overBudget(Family $family, int $year, int $month): array
    {
        return collect($this->budgetLines($family, 'expense', $year, $month))
            ->filter(fn ($l) => $l['planned_amount'] > 0 && $l['actual_amount'] > $l['planned_amount'])
            ->values()->all();
    }

    /** Timeline năm có cache 24h; tự hết hiệu lực khi dữ liệu gia đình thay đổi; $refresh → tính lại ngay. */
    public function cachedTimeline(Family $family, int $year, bool $refresh = false, ?int $memberId = null): array
    {
        $version = Cache::get(EnsureFamilyMember::versionKey($family->id), '0');
        $key = "finance:timeline:v6:{$family->id}:{$year}:{$version}".($memberId ? ":m{$memberId}" : '');
        if ($refresh) {
            Cache::forget($key);
        }

        return Cache::remember($key, now()->addDay(), fn () => ($memberId
            ? $this->memberTimeline($family, $year, $memberId)
            : $this->timeline($family, $year)) + ['cached_at' => now()->toIso8601String()]);
    }

    /**
     * Số thực tế của năm để đánh giá mục tiêu năm (cùng khóa với timeline):
     *  - Thu, Chi, Vay, Tích lũy trong tháng: cộng dồn các tháng đã có số thực tế;
     *  - Còn lại, Tích lũy, Tổng tài sản: số của tháng gần nhất đã có số thực tế.
     * Thành viên ($memberId): Thu/Chi = giao dịch người đó thực hiện; Vay = trả các khoản vay người đó tạo;
     * Tích lũy trong tháng = gửi vào tài sản người đó tạo; Còn lại = Thu − Chi; Tích lũy = giá trị tài sản người đó tạo;
     * Tổng tài sản = Còn lại + Tích lũy.
     *
     * @return array{actual: array<string, float>|null, through: array{year: int, month: int}|null}
     */
    public function yearActuals(Family $family, int $year, ?int $memberId = null): array
    {
        $months = $this->cachedTimeline($family, $year)['months'];
        $done = array_values(array_filter($months, fn ($m) => $m['actual'] !== null));
        if (! $done) {
            return ['actual' => null, 'through' => null];
        }
        $last = end($done);
        $through = ['year' => $last['year'], 'month' => $last['month']];

        if ($memberId === null) {
            $sum = fn (string $k) => round(array_sum(array_map(fn ($m) => (float) $m['actual'][$k], $done)), 2);

            return ['actual' => [
                'income' => $sum('income'),
                'expense' => $sum('expense'),
                'loan' => $sum('loan'),
                'saving' => $sum('saving'),
                'remaining' => (float) $last['actual']['remaining'],
                'accumulation' => (float) $last['actual']['accumulation'],
                'total_assets' => (float) $last['actual']['total_assets'],
            ], 'through' => $through];
        }

        // Cùng định nghĩa với timeline cả nhà để cả nhà = tổng các thành viên + phần chung:
        //  Chi = chi đã thanh toán không bằng thẻ + thanh toán sao kê thẻ; Vay = gốc + lãi + phí đã trả;
        //  Gửi tích lũy = tích lũy cuối kỳ − cuối năm trước; Còn lại, Tích lũy = số cuối kỳ.
        [$from] = $family->periodRange($year, 1);
        $to = $family->periodRange($last['year'], $last['month'])[1];
        $range = [$from->toDateString(), $to->toDateString()];
        $txs = fn () => $family->transactions()->spent()->where('performed_by', $memberId)->whereBetween('report_date', $range);
        $income = round((float) $txs()->where('kind', 'income')->sum('amount'), 2);
        $cards = $this->memberCardIds($family, $memberId);
        $expense = round((float) $txs()->where('kind', 'expense')->where('payment_method', '!=', 'credit_card')->sum('amount')
            + (float) $family->creditCardPayments()->where('status', 'confirmed')->whereIn('credit_card_id', $cards)
                ->whereBetween('payment_date', $range)->sum('amount'), 2);
        $loanIds = $this->memberLoanIds($family, $memberId);
        $loan = round((float) $family->liabilityPayments()->where('status', 'confirmed')->whereIn('liability_id', $loanIds)
            ->whereBetween('payment_date', $range)->sum('total_paid'), 2);
        $accumulation = $this->memberAssetsValueAt($family, $to, $memberId);
        $prevEnd = $family->periodRange($year - 1, 12)[1];
        $saving = round($accumulation - $this->memberAssetsValueAt($family, $prevEnd, $memberId), 2);
        // Còn lại cộng dồn của thành viên (giống dashboard) tại tháng có số liệu cuối cùng.
        $remaining = $this->memberRemainingActual($family, $last['year'], $last['month'], $memberId)['actual'];

        return ['actual' => [
            'income' => $income,
            'expense' => $expense,
            'loan' => $loan,
            'saving' => $saving,
            'remaining' => $remaining,
            'accumulation' => $accumulation,
            'total_assets' => round($remaining + $accumulation, 2),
        ], 'through' => $through];
    }

    /** Tháng cuối của biểu đồ 6 tháng trên dashboard: bắt đầu từ tháng đang xem − 2 → kết thúc ở tháng + 3. */
    private function trendEnd(int $year, int $month): array
    {
        $end = CarbonImmutable::create($year, $month, 1)->addMonths(3);

        return [$end->year, $end->month];
    }

    /** Thu chi $count tháng tài chính, kết thúc ở tháng (năm, tháng) cho trước. */
    public function trend(Family $family, int $year, int $month, int $count): array
    {
        $out = [];
        for ($i = $count - 1; $i >= 0; $i--) {
            $m = CarbonImmutable::create($year, $month, 1)->subMonths($i);
            [$s, $e] = $family->periodRange($m->year, $m->month);
            $r = $this->incomeExpense($family, $s, $e);
            $out[] = [
                'year' => $m->year,
                'month' => $m->month,
                'start' => $s->toDateString(),
                'end' => $e->toDateString(),
                'income' => $r['income'],
                'expense' => round($r['consumption'] + $r['financial'], 2),
            ];
        }

        return $out;
    }

    /**
     * Timeline tóm tắt 12 tháng tài chính của một năm (màn Kế hoạch → Timeline), cùng cấu trúc với Còn lại:
     *   Còn lại = Còn lại đầu tháng + Thu − Chi − Vay − Gửi tích lũy (lũy kế).
     *  - Kế hoạch: Chi = chi KH không bằng thẻ + KH thanh toán thẻ; Vay = gốc + lãi các kỳ đến hạn.
     *  - Thực tế:  Chi = khoản chi đã thanh toán (không bằng thẻ) + số đã thanh toán thẻ; Vay = gốc + lãi + phí đã trả.
     * Tháng tương lai: thực tế = null.
     */
    public function timeline(Family $family, int $year): array
    {
        [$cy, $cm] = $family->periodOf(now());
        $current = $cy * 12 + $cm;
        $months = [];
        // Tích lũy cuối tháng trước (để tính phần tăng trong tháng).
        $prevPlanned = $this->accumulationPlanned($family, $year - 1, 12)['planned'];
        $prevActual = $this->accumulationActualAt($family, $year - 1, 12);
        for ($m = 1; $m <= 12; $m++) {
            $key = $year * 12 + $m;
            $status = $key < $current ? 'past' : ($key === $current ? 'current' : 'future');
            [$start, $end] = $family->periodRange($year, $m);
            $plan = $this->budgetSummary($family, $family->period($year, $m)->id, $year, $m);
            $remainingPlanned = $this->remainingPlanned($family, $year, $m)['planned'];
            $accPlanned = $this->accumulationPlanned($family, $year, $m)['planned'];

            $actual = null;
            if ($status !== 'future') {
                $ie = $this->incomeExpense($family, $start, $end);
                $ra = $this->remainingActual($family, $year, $m);
                $remaining = $ra['actual'];
                $acc = $this->accumulationActualAt($family, $year, $m);
                $actual = [
                    'income' => $ie['income'],
                    'expense' => round($ra['expense'] + $ra['card'], 2),
                    ...$this->spentExpenseByMethod($family, $start, $end),
                    'loan' => $ra['loan'],
                    'remaining' => $remaining,
                    'saving' => round($acc - $prevActual, 2),
                    'accumulation' => $acc,
                    'total_assets' => round($remaining + $acc, 2),
                ];
            }

            $months[] = [
                'year' => $year,
                'month' => $m,
                'start' => $start->toDateString(),
                'end' => $end->toDateString(),
                'status' => $status,
                'planned' => [
                    'income' => $plan['income'],
                    'expense' => round($plan['expense'] - $plan['expense_by_card'] + $plan['card'], 2),
                    // Thống kê theo loại: chi bằng thẻ tính ngay khi chi (cố định trả bằng thẻ + kế hoạch loại Thẻ).
                    'expense_all' => round($plan['expense'] + $plan['card_fixed'], 2),
                    'expense_card' => round($plan['expense_by_card'] + $plan['card_fixed'], 2),
                    'loan' => $plan['loan'],
                    'remaining' => $remainingPlanned,
                    'saving' => round($accPlanned - $prevPlanned, 2),
                    'accumulation' => $accPlanned,
                    'total_assets' => round($remainingPlanned + $accPlanned, 2),
                ],
                'actual' => $actual,
            ];
            $prevPlanned = $accPlanned;
            $prevActual = $actual['accumulation'] ?? $prevActual;
        }

        // Năm có dữ liệu sớm nhất (để app biết cuộn ngược tới đâu).
        $first = $family->transactions()->min('report_date');

        return [
            'year' => $year,
            'current' => ['year' => $cy, 'month' => $cm],
            'first_year' => $first ? $family->periodOf(CarbonImmutable::parse($first))[0] : $cy,
            'months' => $months,
        ];
    }

    /**
     * Chi thực tế để thống kê theo loại: gộp giao dịch thường và giao dịch thẻ (chi bằng thẻ tính theo ngày chi,
     * không chờ thanh toán sao kê). Thành viên: giao dịch người đó thực hiện.
     *
     * @return array{expense_all: float, expense_card: float}
     */
    private function spentExpenseByMethod(Family $family, CarbonImmutable $start, CarbonImmutable $end, ?int $memberId = null): array
    {
        $rows = $family->transactions()->spent()->where('kind', 'expense')
            ->whereBetween('report_date', [$start->toDateString(), $end->toDateString()])
            ->when($memberId, fn ($q) => $q->where('performed_by', $memberId))
            ->selectRaw("CASE WHEN payment_method = 'credit_card' THEN 'card' ELSE 'other' END as method, SUM(amount) as total")
            ->groupBy('method')->pluck('total', 'method');
        $card = round((float) ($rows['card'] ?? 0), 2);

        return ['expense_all' => round((float) ($rows['other'] ?? 0) + $card, 2), 'expense_card' => $card];
    }

    /** Tích lũy thực tế lũy kế cuối tháng: số nhập tay của tháng, không có thì tổng giá trị tài sản tích lũy. */
    private function accumulationActualAt(Family $family, int $year, int $month): float
    {
        $input = $family->period($year, $month)->accumulation_actual;

        return $input !== null ? round((float) $input, 2) : $this->assetsValueAt($family, $family->periodRange($year, $month)[1]);
    }

    /** Báo cáo tháng/năm: tách chi phí tiêu dùng, chi phí tài chính, trả gốc, thanh toán thẻ, dòng tiền. */
    public function periodReport(Family $family, CarbonImmutable $start, CarbonImmutable $end): array
    {
        $ie = $this->incomeExpense($family, $start, $end);
        $byCategory = $family->transactions()->spent()->where('kind', 'expense')
            ->whereBetween('report_date', [$start->toDateString(), $end->toDateString()])
            ->join('categories', 'categories.id', '=', 'transactions.category_id')
            ->selectRaw('categories.name as name, SUM(transactions.amount) as total')
            ->groupBy('categories.name')->orderByDesc('total')->get()
            ->map(fn ($r) => ['name' => $r->name, 'total' => round((float) $r->total, 2)]);

        return [
            'from' => $start->toDateString(),
            'to' => $end->toDateString(),
            'income' => $ie['income'],
            'consumption_expense' => $ie['consumption'],
            'financial_expense' => $ie['financial'],
            'loan_principal_paid' => $ie['loan_principal_paid'],
            'card_payments' => $ie['card_payments'],
            'cash_flow' => $this->cashFlow($family, $start, $end),
            'expense_by_category' => $byCategory,
        ];
    }

    /**
     * Báo cáo năm (năm quá khứ, hiện tại hoặc tương lai): kế hoạch – thực tế – chênh lệch
     * theo từng tháng, cả năm, theo danh mục và theo thành viên.
     * Tháng tương lai chỉ có kế hoạch (thực tế = null).
     */
    public function yearReport(Family $family, int $year): array
    {
        [$cy, $cm] = $family->periodOf(now());
        $current = $cy * 12 + $cm;
        $pa = fn (float $p, ?float $a) => [
            'planned' => round($p, 2),
            'actual' => $a === null ? null : round($a, 2),
            'difference' => $a === null ? null : round($a - $p, 2),
        ];

        $months = [];
        $cats = ['income' => [], 'expense' => []];
        for ($m = 1; $m <= 12; $m++) {
            $key = $year * 12 + $m;
            $status = $key < $current ? 'past' : ($key === $current ? 'current' : 'future');
            $future = $status === 'future';
            [$start, $end] = $family->periodRange($year, $m);
            $period = $family->period($year, $m);
            $plan = $this->budgetSummary($family, $period->id, $year, $m);
            $ie = $future ? null : $this->incomeExpense($family, $start, $end);
            $remaining = [
                'planned' => $this->remainingPlanned($family, $year, $m)['planned'],
                'actual' => $this->remainingActual($family, $year, $m)['actual'],
            ];
            $acc = $this->accumulation($family, $year, $m);

            $income = $ie['income'] ?? null;
            $expense = $ie ? $ie['consumption'] + $ie['financial'] : null;
            $months[] = [
                'month' => $m,
                'start' => $start->toDateString(),
                'end' => $end->toDateString(),
                'status' => $status,
                'income' => $pa($plan['income'], $income),
                'expense' => $pa($plan['expense'], $expense),
                'net' => $pa($plan['income'] - $plan['expense'], $ie ? $income - $expense : null),
                'pending' => $ie['pending_expense'] ?? 0,
                'remaining' => $pa($remaining['planned'], $future ? null : $remaining['actual']),
                'accumulation' => $pa($acc['planned'], $future ? null : $acc['actual']),
                'total_assets' => $pa($remaining['planned'] + $acc['planned'], $future ? null : $remaining['actual'] + $acc['actual']),
            ];

            foreach (['income', 'expense'] as $type) {
                foreach ($this->budgetLines($family, $type, $year, $m) as $l) {
                    $c = &$cats[$type][$l['category_id']];
                    $c ??= ['category_id' => $l['category_id'], 'name' => $l['category_name'], 'planned' => 0.0, 'actual' => 0.0];
                    $c['planned'] += $l['planned_amount'];
                    $c['actual'] += $future ? 0 : $l['actual_amount'];
                    unset($c);
                }
            }
        }

        $sum = fn (string $k) => $pa(
            array_sum(array_map(fn ($r) => $r[$k]['planned'], $months)),
            collect($months)->every(fn ($r) => $r[$k]['actual'] === null)
                ? null : array_sum(array_map(fn ($r) => $r[$k]['actual'] ?? 0, $months)),
        );
        $last = collect($months)->last(fn ($r) => $r['status'] !== 'future') ?? $months[11];
        $categories = fn (string $type) => collect($cats[$type])
            ->filter(fn ($c) => $c['planned'] != 0 || $c['actual'] != 0)
            ->map(fn ($c) => $c + $pa($c['planned'], $c['actual']))
            ->sortByDesc(fn ($c) => max($c['planned'], $c['actual']))->values()->all();
        $yearStart = $family->periodRange($year, 1)[0];
        $yearEnd = $family->periodRange($year, 12)[1];
        $actualEnd = $last['status'] === 'future' ? null : CarbonImmutable::parse($last['end']);

        return [
            'year' => $year,
            'status' => $year < $cy ? 'past' : ($year === $cy ? 'current' : 'future'),
            'from' => $yearStart->toDateString(),
            'to' => $yearEnd->toDateString(),
            'actual_until' => $actualEnd?->toDateString(),
            'totals' => [
                'income' => $sum('income'),
                'expense' => $sum('expense'),
                'net' => $sum('net'),
                // Còn lại, tích lũy: số cuối năm (lũy kế), thực tế lấy tháng gần nhất đã có.
                'remaining' => $pa($months[11]['remaining']['planned'], $last['remaining']['actual']),
                'accumulation' => $pa($months[11]['accumulation']['planned'], $last['accumulation']['actual']),
                'total_assets' => $pa($months[11]['total_assets']['planned'], $last['total_assets']['actual']),
            ],
            'months' => $months,
            'expense_categories' => $categories('expense'),
            'income_categories' => $categories('income'),
            'by_member' => $actualEnd ? $this->byMember($family, $yearStart, $actualEnd) : null,
            'scope' => 'Kế hoạch = kế hoạch từng tháng (gồm chi cố định). Thực tế = giao dịch đã xác nhận, khoản chi đã thanh toán. '
                .'Tháng tương lai chỉ có kế hoạch. Còn lại, Tích lũy, Tài sản tổng là số lũy kế cuối kỳ. '
                .'Còn lại kế hoạch = Còn lại thực tế cuối tháng trước + Thu KH − Chi KH; Tài sản tổng = Còn lại + Tích lũy',
        ];
    }
}
