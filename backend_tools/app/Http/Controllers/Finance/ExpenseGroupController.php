<?php

namespace App\Http\Controllers\Finance;

use App\Http\Middleware\EnsureFamilyMember;
use App\Http\Controllers\Controller;
use App\Models\Finance\ExpenseGroup;
use App\Models\Finance\Family;
use App\Models\Finance\RecurringExpense;
use App\Services\Finance\RecurringExpenseService;
use Illuminate\Http\Request;

/** Khoản chi có chi tiết (vd: "Đi về Tết" gồm vé xe, quà, ăn uống...). */
class ExpenseGroupController extends Controller
{
    public function index(Request $request, Family $family)
    {
        return $family->expenseGroups()
            // Chỉ xem của mình: khoản do mình tạo hoặc được giao cho mình.
            ->when(EnsureFamilyMember::ownOnly($request), fn ($q) => $q->where(fn ($q) => $q
                ->where('user_id', $request->user()->id)->orWhere('assignee_id', $request->user()->id)))
            ->when($request->query('status'), fn ($q, $s) => $q->where('status', $s))
            // Khoản chi (mặc định) / khoản thu có chi tiết; kind=all → cả hai.
            ->when($request->query('kind', 'expense') !== 'all', fn ($q) => $q->where('kind', $request->query('kind', 'expense')))
            // Theo tháng tài chính áp dụng (tab Kế hoạch → Chi).
            ->when($request->query('year') && $request->query('month'),
                fn ($q) => $q->inPeriod((int) $request->query('year'), (int) $request->query('month')))
            ->orderBy('status')->orderByDesc('id')->get()
            ->map(fn (ExpenseGroup $g) => $g->summary());
    }

    public function store(Request $request, Family $family)
    {
        $data = $request->validate($this->rules() + ['kind' => 'nullable|in:expense,income']);
        $data['kind'] ??= 'expense';
        $group = $family->expenseGroups()->create($this->values($family, $data));

        return response()->json($group->summary(), 201);
    }

    public function show(Family $family, ExpenseGroup $expenseGroup)
    {
        return $expenseGroup->summary() + [
            'transactions' => $expenseGroup->transactions()
                ->with(['category:id,name', 'account:id,name,type', 'creditCard:id,card_name', 'performer:id,name'])
                ->orderByDesc('transaction_date')->orderByDesc('id')->get(),
            'by_category' => $expenseGroup->transactions()->spent()
                ->join('categories', 'categories.id', '=', 'transactions.category_id')
                ->selectRaw('categories.name as name, SUM(transactions.amount) as total')
                ->groupBy('categories.name')->orderByDesc('total')->get(),
        ];
    }

    public function update(Request $request, Family $family, ExpenseGroup $expenseGroup)
    {
        // Chỉ đổi "required" đứng đầu (giữ nguyên required_with của tháng áp dụng).
        $rules = collect($this->rules())->map(fn ($r) => preg_replace('/^required\|/', 'sometimes|', $r))->all();
        $rules['status'] = 'sometimes|in:open,closed';
        $rules['paid'] = 'sometimes|boolean';
        $expenseGroup->update($this->values($family, $request->validate($rules), $expenseGroup));

        return $expenseGroup->summary();
    }

    public function destroy(Family $family, ExpenseGroup $expenseGroup)
    {
        abort_if($expenseGroup->transactions()->where('status', '!=', 'cancelled')->exists(), 422,
            'Khoản chi còn chi tiết; hãy hủy hoặc chuyển các chi tiết trước.');
        $expenseGroup->delete();

        return response()->noContent();
    }

    private function rules(): array
    {
        return [
            'name' => 'required|string|max:150',
            'planned_amount' => 'nullable|numeric|min:0',
            'start_date' => 'nullable|date',
            'note' => 'nullable|string|max:1000',
            'assignee_id' => 'nullable|integer', // thành viên phụ trách; null = chung
            // Hạng mục {key, name, planned}: có hạng mục → KH khoản chi = tổng KH hạng mục.
            // TT hạng mục = giao dịch gắn hạng mục (transactions.expense_group_item).
            'details' => 'nullable|array|max:200',
            'details.*.key' => 'nullable|string|max:36',
            'details.*.name' => 'nullable|string|max:255',
            'details.*.planned' => 'nullable|numeric|min:0|max:9999999999999999',
            'details.*.amount' => 'nullable|numeric|min:0|max:9999999999999999', // kiểu cũ = planned
            // Tháng tài chính áp dụng; gửi year = null để bỏ gắn tháng.
            'year' => 'nullable|integer|min:2000|max:2100',
            'month' => 'nullable|required_with:year|integer|min:1|max:12',
        ];
    }

    /** year/month → period; paid → paid_at; kiểm tra thành viên phụ trách thuộc gia đình. */
    private function values(Family $family, array $data, ?ExpenseGroup $group = null): array
    {
        if (array_key_exists('assignee_id', $data)) {
            $data['assignee_id'] = app(RecurringExpenseService::class)->assertAssignee($family, $data['kind'] ?? $group?->kind ?? 'expense', $data['assignee_id']);
        }
        if (array_key_exists('year', $data)) {
            $data['period'] = $data['year'] ? RecurringExpense::periodKey((int) $data['year'], (int) $data['month']) : null;
        }
        if (array_key_exists('paid', $data)) {
            $data['paid_at'] = $data['paid'] ? ($group?->paid_at ?? now()) : null;
        }
        if (array_key_exists('details', $data)) {
            $items = ExpenseGroup::normalizeDetails($data['details']);
            $data['details'] = $items ?: null;
            if ($group) {
                // Hạng mục bị xóa → giao dịch của nó về "Chưa phân hạng mục" (vẫn thuộc khoản chi).
                $group->transactions()->whereNotNull('expense_group_item')
                    ->whereNotIn('expense_group_item', array_column($items, 'key'))->update(['expense_group_item' => null]);
            }
        }
        // Có hạng mục → KH khoản chi = tổng KH hạng mục (bỏ qua số nhập tay).
        $items = array_key_exists('details', $data) ? ($data['details'] ?? []) : ($group?->items() ?? []);
        if ($items) {
            $data['planned_amount'] = round((float) array_sum(array_column($items, 'planned')), 2);
        }
        unset($data['year'], $data['month'], $data['paid']);

        return $data;
    }
}
