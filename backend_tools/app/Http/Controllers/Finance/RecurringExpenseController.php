<?php

namespace App\Http\Controllers\Finance;

use App\Http\Controllers\Controller;
use App\Models\Finance\Family;
use App\Models\Finance\RecurringExpense;
use App\Services\Finance\RecurringExpenseService;
use Illuminate\Http\Request;

class RecurringExpenseController extends Controller
{
    public function __construct(private RecurringExpenseService $service) {}

    /** Checklist chi cố định của tháng (năm, tháng) kèm trạng thái đã chi. */
    public function index(Request $request, Family $family)
    {
        $data = $this->period($request);

        return $this->service->forPeriod($family, $data['year'], $data['month']);
    }

    /** Tất cả khoản cố định (kể cả đã ngừng) để quản lý. */
    public function all(Family $family)
    {
        return $family->recurringExpenses()->with(['category:id,name', 'account:id,name,type', 'creditCard:id,card_name'])
            ->orderByRaw('end_period IS NOT NULL')->orderBy('day_of_month')->get();
    }

    public function store(Request $request, Family $family)
    {
        return response()->json($this->service->create($family, $request->validate($this->rules())), 201);
    }

    public function update(Request $request, Family $family, RecurringExpense $recurringExpense)
    {
        $rules = collect($this->rules())->map(fn ($r) => str_replace('required', 'sometimes', $r))->all();

        return $this->service->update($recurringExpense, $request->validate($rules));
    }

    public function stop(Request $request, Family $family, RecurringExpense $recurringExpense)
    {
        $data = $this->period($request);

        return $this->service->stop($recurringExpense, $data['year'], $data['month']);
    }

    public function pay(Request $request, Family $family, RecurringExpense $recurringExpense)
    {
        $data = $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
            'amount' => 'nullable|numeric|gt:0',
            'transaction_date' => 'nullable|date',
            'payment_method' => 'nullable|in:cash,bank,ewallet,credit_card,other',
            'financial_account_id' => 'nullable|integer',
            'credit_card_id' => 'nullable|integer',
            'note' => 'nullable|string|max:1000',
            'deduct_account' => 'nullable|boolean',
            'deduct_remaining' => 'nullable|boolean',
        ]);

        return response()->json($this->service->pay($recurringExpense, $data['year'], $data['month'], $data), 201);
    }

    public function unpay(Request $request, Family $family, RecurringExpense $recurringExpense)
    {
        $data = $this->period($request);
        $this->service->unpay($recurringExpense, $data['year'], $data['month']);

        return response()->noContent();
    }

    private function period(Request $request): array
    {
        return $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
        ]);
    }

    private function rules(): array
    {
        return [
            'name' => 'required|string|max:150',
            'category_id' => 'required|integer',
            'amount' => 'required|numeric|gt:0',
            'payment_method' => 'nullable|in:cash,bank,ewallet,credit_card,other',
            'financial_account_id' => 'nullable|integer',
            'credit_card_id' => 'nullable|integer',
            'day_of_month' => 'nullable|integer|min:1|max:31',
            'start_year' => 'nullable|integer|min:2000|max:2100',
            'start_month' => 'nullable|integer|min:1|max:12',
            'note' => 'nullable|string|max:500',
        ];
    }
}
