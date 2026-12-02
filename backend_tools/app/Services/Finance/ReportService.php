<?php

namespace App\Services\Finance;

use App\Models\Finance\Family;
use App\Models\Finance\LiabilitySchedule;
use Carbon\CarbonImmutable;

/**
 * Báo cáo. Mỗi chỉ số ghi rõ phạm vi: chi phí ≠ dòng tiền ≠ dư nợ ≠ tài sản.
 */
class ReportService
{
    public const DUE_SOON_DAYS = 10;

    public function dashboard(Family $family, int $year, int $month): array
    {
        [$start, $end] = $family->periodRange($year, $month);
        $period = $family->period($year, $month);

        $income = $this->incomeExpense($family, $start, $end);
        $budgets = $this->budgetSummary($family, $period->id, $year, $month);

        $remaining = $family->remainingRecords()->where('finance_period_id', $period->id);
        $netWorth = $this->netWorth($family);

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
                'scope' => 'Tổng giao dịch thu đã xác nhận trong tháng',
            ],
            'expense' => [
                'planned' => $budgets['expense'],
                'actual' => round($income['consumption'] + $income['financial'], 2),
                'consumption' => $income['consumption'],
                'financial' => $income['financial'],
                'scope' => 'Chi tiêu ghi nhận theo ngày giao dịch (gồm mua bằng thẻ), không gồm trả nợ gốc và thanh toán thẻ',
            ],
            'remaining' => [
                'planned' => round((float) (clone $remaining)->sum('planned_amount'), 2),
                'actual' => round((float) (clone $remaining)->sum('actual_amount'), 2),
                'scope' => 'Do người dùng tự nhập, không tự tính',
                'reference_income_minus_expense' => round($income['income'] - $income['consumption'] - $income['financial'], 2),
            ],
            'cash_flow' => $this->cashFlow($family, $start, $end),
            'net_worth' => $netWorth,
            'due_soon' => $this->dueSoon($family),
            'over_budget' => $this->overBudget($family, $year, $month),
            'trend' => $this->trend($family, $year, $month, 6),
        ];
    }

    public function incomeExpense(Family $family, CarbonImmutable $start, CarbonImmutable $end): array
    {
        $base = fn () => $family->transactions()->where('status', 'confirmed')
            ->whereBetween('transaction_date', [$start->toDateString(), $end->toDateString()]);

        $loanCosts = (float) $family->liabilityPayments()->where('status', 'confirmed')
            ->whereBetween('payment_date', [$start->toDateString(), $end->toDateString()])
            ->selectRaw('COALESCE(SUM(interest_paid + fee_paid), 0) as s')->value('s');

        $loanPrincipal = (float) $family->liabilityPayments()->where('status', 'confirmed')
            ->whereBetween('payment_date', [$start->toDateString(), $end->toDateString()])
            ->sum('principal_paid');

        $cardPayments = (float) $family->creditCardPayments()->where('status', 'confirmed')
            ->whereBetween('payment_date', [$start->toDateString(), $end->toDateString()])
            ->sum('amount');

        return [
            'income' => round((float) $base()->where('kind', 'income')->sum('amount'), 2),
            'consumption' => round((float) $base()->where('kind', 'expense')->where('expense_nature', 'consumption')->sum('amount'), 2),
            'financial' => round((float) $base()->where('kind', 'expense')->where('expense_nature', 'financial')->sum('amount') + $loanCosts, 2),
            'loan_principal_paid' => round($loanPrincipal, 2),
            'card_payments' => round($cardPayments, 2),
        ];
    }

    /** Tổng dự kiến: nhập tay theo danh mục + khoản chi cố định hàng tháng. */
    private function budgetSummary(Family $family, int $periodId, int $year, int $month): array
    {
        $rows = $family->budgets()->where('finance_period_id', $periodId)
            ->join('categories', 'categories.id', '=', 'budgets.category_id')
            ->selectRaw('categories.type as type, SUM(budgets.planned_amount) as total')
            ->groupBy('categories.type')->pluck('total', 'type');
        $recurring = (float) $family->recurringExpenses()->activeIn($year, $month)->sum('amount');

        return [
            'income' => round((float) ($rows['income'] ?? 0), 2),
            'expense' => round((float) ($rows['expense'] ?? 0) + $recurring, 2),
        ];
    }

    /**
     * Ngân sách theo danh mục:
     *  - planned_amount  = recurring_amount (chi cố định hàng tháng) + extra_planned (dự kiến nhập thêm)
     *  - actual_amount   = tổng giao dịch đã xác nhận trong tháng
     */
    public function budgetLines(Family $family, string $type, int $year, int $month): array
    {
        $period = $family->period($year, $month);
        [$start, $end] = $family->periodRange($year, $month);

        $planned = $family->budgets()->where('finance_period_id', $period->id)->get()->keyBy('category_id');
        $actual = $family->transactions()->where('status', 'confirmed')->where('kind', $type)
            ->whereBetween('transaction_date', [$start->toDateString(), $end->toDateString()])
            ->selectRaw('category_id, SUM(amount) as total')->groupBy('category_id')->pluck('total', 'category_id');
        $recurring = $type === 'expense'
            ? $family->recurringExpenses()->activeIn($year, $month)
                ->selectRaw('category_id, SUM(amount) as total, COUNT(*) as cnt')->groupBy('category_id')->get()->keyBy('category_id')
            : collect();

        return $family->categories()->where('type', $type)->orderBy('sort_order')->get()
            ->filter(fn ($c) => ! $c->is_hidden || isset($planned[$c->id]) || isset($actual[$c->id]) || isset($recurring[$c->id]))
            ->map(function ($c) use ($planned, $actual, $recurring) {
                $extra = (float) ($planned[$c->id]->planned_amount ?? 0);
                $rec = round((float) ($recurring[$c->id]->total ?? 0), 2);
                $p = round($extra + $rec, 2);
                $a = round((float) ($actual[$c->id] ?? 0), 2);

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
                ];
            })->values()->all();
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

    /** Báo cáo tháng/năm: tách chi phí tiêu dùng, chi phí tài chính, trả gốc, thanh toán thẻ, dòng tiền. */
    public function periodReport(Family $family, CarbonImmutable $start, CarbonImmutable $end): array
    {
        $ie = $this->incomeExpense($family, $start, $end);
        $byCategory = $family->transactions()->where('transactions.status', 'confirmed')->where('kind', 'expense')
            ->whereBetween('transaction_date', [$start->toDateString(), $end->toDateString()])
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
}
