<?php

namespace App\Http\Controllers\Finance;

use App\Http\Middleware\EnsureFamilyMember;
use App\Http\Controllers\Controller;
use App\Models\Finance\Family;
use App\Models\Finance\RecurringExpense;
use App\Services\Finance\AiHabitService;
use App\Services\Finance\RecurringExpenseService;
use App\Services\Finance\DuplicateGuard;
use App\Models\Finance\AssetContribution;
use App\Models\Finance\Transaction;
use Illuminate\Http\Request;

class RecurringExpenseController extends Controller
{
    public function __construct(private RecurringExpenseService $service) {}

    /** Checklist chi cố định của tháng (năm, tháng) kèm trạng thái đã chi. */
    public function index(Request $request, Family $family)
    {
        $data = $this->period($request);

        $kind = $this->kind($request);
        $result = $this->service->forPeriod($family, $data['year'], $data['month'], $kind);

        // Thành viên chỉ xem của mình: chỉ khoản được giao cho mình, tính lại tổng.
        if (EnsureFamilyMember::ownOnly($request)) {
            $items = $result['items']->where('assignee_id', $request->user()->id)->values();
            $paid = $items->where('paid', true);
            $result = array_merge($result, [
                'items' => $items,
                'planned_total' => round((float) $items->where('is_skipped', false)->sum('amount'), 2),
                'paid_total' => round((float) $paid->sum('confirmed_amount'), 2),
                'paid_count' => $paid->count(),
                'extra' => null,
            ]);
        }

        return $result;
    }

    /** Tất cả khoản cố định (kể cả đã ngừng) để quản lý. */
    public function all(Request $request, Family $family)
    {
        return $family->recurringExpenses()->where('kind', $this->kind($request))
            ->with(['category:id,name', 'account:id,name,type', 'creditCard:id,card_name', 'liability:id,name', 'asset:id,name'])
            ->orderByRaw('end_period IS NOT NULL')->orderBy('day_of_month')->get();
    }

    public function store(Request $request, Family $family)
    {
        $item = $this->service->create($family, $request->validate($this->rules()));
        app(AiHabitService::class)->learnCreated($item);

        return response()->json($item->toArray() + ['warnings' => app(DuplicateGuard::class)->recurring($family, $item)], 201);
    }

    public function update(Request $request, Family $family, RecurringExpense $recurringExpense)
    {
        $rules = collect($this->rules())->map(fn ($r) => str_replace('required', 'sometimes', $r))->all();

        $before = app(AiHabitService::class)->snapshot($recurringExpense);
        $item = $this->service->update($recurringExpense, $request->validate($rules));
        app(AiHabitService::class)->learnUpdated($item, $before);

        return $item->toArray() + ['warnings' => app(DuplicateGuard::class)->recurring($family, $item)];
    }

    public function destroy(Family $family, RecurringExpense $recurringExpense)
    {
        $this->service->delete($recurringExpense);

        return response()->noContent();
    }

    public function stop(Request $request, Family $family, RecurringExpense $recurringExpense)
    {
        $data = $this->period($request);

        return $this->service->stop($recurringExpense, $data['year'], $data['month']);
    }

    /** Sửa riêng một tháng (kể cả tháng đã qua), có thể bỏ khoản này trong tháng. */
    public function updateMonth(Request $request, Family $family, RecurringExpense $recurringExpense)
    {
        $rules = collect($this->rules())->except(['kind', 'start_year', 'start_month', 'end_year', 'end_month', 'assignee_id', 'details', 'details.*.name', 'details.*.amount', 'to_account_id', 'to_credit_card_id', 'receiver_id'])
            ->map(fn ($r) => str_replace('required', 'sometimes', $r))->all();
        $data = $request->validate($rules + [
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
            'is_skipped' => 'sometimes|boolean',
            'apply_forward' => 'sometimes|boolean', // áp dụng cho tháng này và các tháng tiếp theo
        ]);
        if ($request->boolean('apply_forward')) {
            return $this->service->updateFromMonth($recurringExpense, $data['year'], $data['month'], $data);
        }

        return $this->service->updateMonth($recurringExpense, $data['year'], $data['month'], $data);
    }

    /** Bỏ sửa riêng tháng hiện tại/tương lai → theo cài đặt chung. */
    public function resetMonth(Request $request, Family $family, RecurringExpense $recurringExpense)
    {
        $data = $this->period($request);
        $this->service->resetMonth($recurringExpense, $data['year'], $data['month']);

        return response()->noContent();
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
            'record_only' => 'nullable|boolean', // chỉ ghi nhận số thực tế, chưa thanh toán
            'deduct_remaining' => 'nullable|boolean',
        ]);

        $result = $this->service->pay($recurringExpense, $data['year'], $data['month'], $data);
        // Cảnh báo trùng khoản chi ↔ gửi tích lũy.
        $guard = app(DuplicateGuard::class);
        $warnings = match (true) {
            $result instanceof AssetContribution => $guard->savingVsExpense($family, $result->contribution_date->toDateString(),
                (float) $result->amount, $result->financial_account_id),
            $result instanceof Transaction && $result->kind === 'expense' => $guard->expenseVsSaving($family,
                $result->transaction_date->toDateString(), (float) $result->amount, $result->financial_account_id),
            default => [],
        };
        $body = $result instanceof \Illuminate\Database\Eloquent\Model ? $result->toArray() : $result;

        return response()->json(is_array($body) ? $body + ['warnings' => $warnings] : $body, 201);
    }

    public function unpay(Request $request, Family $family, RecurringExpense $recurringExpense)
    {
        $data = $this->period($request);
        $this->service->unpay($recurringExpense, $data['year'], $data['month']);

        return response()->noContent();
    }

    private function kind(Request $request): string
    {
        $k = $request->query('kind', 'expense');

        return in_array($k, RecurringExpenseService::KINDS, true) ? $k : 'expense';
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
            'kind' => 'nullable|in:expense,income,card,saving',
            'name' => 'required|string|max:150',
            'category_id' => 'nullable|integer', // bắt buộc với thu/chi (kiểm tra trong service)
            'asset_id' => 'nullable|integer',
            'amount' => 'required|numeric|min:0',
            'payment_method' => 'nullable|in:cash,bank,ewallet,credit_card,other',
            'financial_account_id' => 'nullable|integer',
            'credit_card_id' => 'nullable|integer',
            'day_of_month' => 'nullable|integer|min:1|max:31',
            'start_year' => 'nullable|integer|min:2000|max:2100',
            'start_month' => 'nullable|integer|min:1|max:12',
            'end_year' => 'nullable|integer|min:2000|max:2100', // thời hạn: tháng cuối áp dụng
            'end_month' => 'nullable|integer|min:1|max:12',
            'note' => 'nullable|string|max:500',
            'assignee_id' => 'nullable|integer', // thành viên phụ trách (thu/chi)
            // Chi cố định là chuyển tiền: tài khoản hoặc thẻ nhận + người nhận (trống = người phụ trách).
            'to_account_id' => 'nullable|integer',
            'to_credit_card_id' => 'nullable|integer',
            'receiver_id' => 'nullable|integer',
            // Chi tiết ghi chú {name, amount}: không ảnh hưởng số tiền kế hoạch.
            'details' => 'nullable|array|max:200',
            'details.*.name' => 'nullable|string|max:255',
            'details.*.amount' => 'nullable|numeric|min:-9999999999999999|max:9999999999999999',
        ];
    }
}
