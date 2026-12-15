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
            // Theo tháng tài chính áp dụng (tab Kế hoạch → Chi).
            ->when($request->query('year') && $request->query('month'),
                fn ($q) => $q->inPeriod((int) $request->query('year'), (int) $request->query('month')))
            ->orderBy('status')->orderByDesc('id')->get()
            ->map(fn (ExpenseGroup $g) => $g->summary());
    }

    public function store(Request $request, Family $family)
    {
        $group = $family->expenseGroups()->create($this->values($family, $request->validate($this->rules())));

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
            // Chi tiết ghi chú {name, amount}: không ảnh hưởng số tiền.
            'details' => 'nullable|array|max:200',
            'details.*.name' => 'nullable|string|max:255',
            'details.*.amount' => 'nullable|numeric|min:-9999999999999999|max:9999999999999999',
            // Tháng tài chính áp dụng; gửi year = null để bỏ gắn tháng.
            'year' => 'nullable|integer|min:2000|max:2100',
            'month' => 'nullable|required_with:year|integer|min:1|max:12',
        ];
    }

    /** year/month → period; paid → paid_at; kiểm tra thành viên phụ trách thuộc gia đình. */
    private function values(Family $family, array $data, ?ExpenseGroup $group = null): array
    {
        if (array_key_exists('assignee_id', $data)) {
            $data['assignee_id'] = app(RecurringExpenseService::class)->assertAssignee($family, 'expense', $data['assignee_id']);
        }
        if (array_key_exists('year', $data)) {
            $data['period'] = $data['year'] ? RecurringExpense::periodKey((int) $data['year'], (int) $data['month']) : null;
        }
        if (array_key_exists('paid', $data)) {
            $data['paid_at'] = $data['paid'] ? ($group?->paid_at ?? now()) : null;
        }
        unset($data['year'], $data['month'], $data['paid']);

        return $data;
    }
}
