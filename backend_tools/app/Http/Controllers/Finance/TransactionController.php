<?php

namespace App\Http\Controllers\Finance;

use App\Http\Middleware\EnsureFamilyMember;
use App\Http\Controllers\Controller;
use App\Models\Finance\Family;
use App\Models\Finance\Transaction;
use App\Services\Finance\RecurringExpenseService;
use App\Services\Finance\TransactionService;
use Illuminate\Http\Request;

class TransactionController extends Controller
{
    public function __construct(private TransactionService $service) {}

    public function index(Request $request, Family $family)
    {
        $q = $family->transactions()->with([
            'category:id,name', 'account:id,name,type', 'toAccount:id,name', 'creditCard:id,card_name', 'group:id,name', 'performer:id,name', 'recurringExpense:id,name', 'planItem:id,name',
        ]);

        if ($request->boolean('mine') || EnsureFamilyMember::ownOnly($request)) {
            // Chỉ giao dịch của tôi: do tôi nhập hoặc tôi là người thực hiện.
            $me = $request->user()->id;
            $q->where(fn ($q) => $q->where('user_id', $me)->orWhere('performed_by', $me));
        }
        foreach (['kind', 'status', 'category_id', 'financial_account_id', 'credit_card_id', 'payment_method', 'expense_group_id', 'performed_by', 'recurring_expense_id', 'plan_item_id'] as $f) {
            $q->when($request->query($f), fn ($q, $v) => $q->where($f, $v));
        }
        if ($request->filled('paid')) {
            $request->boolean('paid') ? $q->whereNotNull('paid_at') : $q->unpaidExpense();
        }
        $range = null;
        if ($request->filled('year') && $request->filled('month')) {
            [$start, $end] = $family->periodRange($request->integer('year'), $request->integer('month'));
            $range = [$start->toDateString(), $end->toDateString()];
            // Gồm cả chi bằng thẻ tháng trước được tính vào tháng này (sau ngày chốt sao kê).
            $q->where(fn ($q) => $q->whereBetween('transaction_date', $range)->orWhereBetween('report_date', $range));
        }
        $q->when($request->query('from'), fn ($q, $d) => $q->whereDate('transaction_date', '>=', $d))
            ->when($request->query('to'), fn ($q, $d) => $q->whereDate('transaction_date', '<=', $d))
            ->when($request->query('search'), fn ($q, $s) => $q->where('description', 'like', "%{$s}%"));

        $page = $q->orderByDesc('transaction_date')->orderByDesc('id')->paginate($request->integer('per_page', 50));
        if ($range) {
            // period_shift: next = chi tháng này nhưng tính vào tháng sau; prev = chi tháng trước, tính vào tháng này.
            $page->through(fn ($t) => $t->setAttribute('period_shift', match (true) {
                $t->report_date && $t->report_date->toDateString() > $range[1] => 'next',
                $t->transaction_date->toDateString() < $range[0] => 'prev',
                default => null,
            }));
        }

        return $page;
    }

    public function store(Request $request, Family $family, RecurringExpenseService $recurring)
    {
        $data = $this->validated($request);
        $makeRecurring = (bool) ($data['make_recurring'] ?? false) && in_array($data['kind'], ['expense', 'income'], true);
        unset($data['make_recurring']);
        // Nhập thu thuộc khoản cố định (kế hoạch): chỉ ghi nhận số thực tế; tích "Đã nhận" mới xác nhận vào tài khoản.
        // (Khoản chi luôn chỉ được lưu; tích "Đã thanh toán" mới xác nhận thanh toán.)
        if (! $makeRecurring && $data['kind'] === 'income' && ! empty($data['recurring_expense_id'])) {
            $data['status'] = 'draft';
        }

        // Ô "Chi cố định hàng tháng": tạo khoản cố định và gắn giao dịch này là khoản đã chi của tháng.
        [$tx, $warnings] = $makeRecurring
            ? $recurring->createWithTransaction($family, $data)
            : $this->service->create($family, $data);

        return response()->json(['data' => $tx, 'warnings' => $warnings], 201);
    }

    /** Nhập nhiều dòng một lần. */
    public function bulkStore(Request $request, Family $family)
    {
        $request->validate(['items' => 'required|array|min:1|max:100']);
        $results = [];
        foreach ($request->input('items') as $i => $item) {
            $data = validator($item, $this->rules())->validate();
            [$tx, $warnings] = $this->service->create($family, $data);
            $results[] = ['index' => $i, 'data' => $tx, 'warnings' => $warnings];
        }

        return response()->json($results, 201);
    }

    public function show(Family $family, Transaction $transaction)
    {
        return $transaction->load([
            'category', 'account', 'toAccount', 'creditCard', 'performer:id,name', 'creator:id,name', 'accountEntries',
            'cardEntries', 'group:id,name', 'recurringExpense:id,name', 'planItem:id,name',
        ]);
    }

    public function update(Request $request, Family $family, Transaction $transaction)
    {
        $rules = collect($this->rules())->map(fn ($r) => str_replace('required', 'sometimes', $r))->all();

        return $this->service->update($transaction, $request->validate($rules));
    }

    /** Sửa số tiền thực tế (kể cả giao dịch đã thanh toán / đã nhận: hoàn lại rồi ghi lại theo số mới). */
    public function changeAmount(Request $request, Family $family, Transaction $transaction)
    {
        $data = $request->validate(['amount' => 'required|numeric|gt:0|max:9999999999999999']);

        return $this->service->changeAmount($transaction, (float) $data['amount']);
    }

    public function confirm(Family $family, Transaction $transaction)
    {
        return $this->service->confirm($transaction);
    }

    /** Tích "Đã thanh toán": xác nhận trừ Còn lại thực tế, tùy chọn trừ số dư tài khoản / ghi nợ thẻ. */
    public function pay(Request $request, Family $family, Transaction $transaction)
    {
        $data = $request->validate([
            'deduct_account' => 'nullable|boolean',
            'deduct_remaining' => 'nullable|boolean',
        ]);

        return $this->service->pay($transaction, (bool) ($data['deduct_account'] ?? true), (bool) ($data['deduct_remaining'] ?? true));
    }

    public function unpay(Family $family, Transaction $transaction)
    {
        return $this->service->unpay($transaction);
    }

    /** Bỏ tích "Đã nhận" khoản thu: về trạng thái chờ, giữ số đã ghi nhận. */
    public function unconfirm(Family $family, Transaction $transaction)
    {
        return $this->service->unconfirm($transaction);
    }

    public function cancel(Request $request, Family $family, Transaction $transaction)
    {
        return $this->service->cancel($transaction, $request->input('reason'));
    }

    private function validated(Request $request): array
    {
        return $request->validate($this->rules());
    }

    private function rules(): array
    {
        return [
            'kind' => 'required|in:expense,income,transfer',
            'expense_nature' => 'nullable|in:consumption,financial',
            'category_id' => 'nullable|integer',
            'transaction_date' => 'required|date',
            'description' => 'nullable|string|max:255',
            'amount' => 'required|numeric|gt:0|max:9999999999999999',
            'currency' => 'nullable|string|size:3',
            'payment_method' => 'nullable|in:cash,bank,ewallet,credit_card,other',
            'financial_account_id' => 'nullable|integer',
            'to_account_id' => 'nullable|integer',
            'credit_card_id' => 'nullable|integer',
            'reference_no' => 'nullable|string|max:100',
            'status' => 'nullable|in:draft,confirmed',
            'note' => 'nullable|string|max:1000',
            // Chi tiết ghi chú tự do (tên, số tiền có thể âm) — không ảnh hưởng số tiền giao dịch.
            'details' => 'nullable|array|max:200',
            'details.*.name' => 'nullable|string|max:255',
            'details.*.amount' => 'nullable|numeric|min:-9999999999999999|max:9999999999999999',
            'expense_group_id' => 'nullable|integer',
            'plan_item_id' => 'nullable|integer',
            'make_recurring' => 'nullable|boolean',
            'recurring_expense_id' => 'nullable|integer',
            'recurring_period' => 'nullable|date',
            'performed_by' => 'nullable|integer',
            'paid' => 'nullable|boolean',
            'deduct_account' => 'nullable|boolean',
            'deduct_remaining' => 'nullable|boolean',
        ];
    }
}
