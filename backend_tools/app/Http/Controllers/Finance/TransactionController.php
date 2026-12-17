<?php

namespace App\Http\Controllers\Finance;

use App\Http\Middleware\EnsureFamilyMember;
use App\Http\Controllers\Controller;
use App\Models\Finance\Family;
use App\Models\Finance\Transaction;
use App\Services\Finance\AiHabitService;
use App\Services\Finance\ReceiptImageService;
use App\Services\Finance\RecurringExpenseService;
use App\Services\Finance\TransactionService;
use App\Services\Finance\TransferService;
use Illuminate\Validation\ValidationException;
use Illuminate\Http\Request;

class TransactionController extends Controller
{
    public function __construct(private TransactionService $service, private TransferService $transfers) {}

    public function index(Request $request, Family $family)
    {
        $q = $family->transactions()->with([
            'category:id,name', 'account:id,name,type', 'toAccount:id,name', 'creditCard:id,card_name', 'group:id,name', 'performer:id,name', 'recurringExpense:id,name', 'planItem:id,name',
            'pair:id,kind,financial_account_id,credit_card_id,performed_by',
        ]);

        // Lọc theo thành viên thực hiện giao dịch. Chỉ xem của mình → luôn là mình.
        $member = EnsureFamilyMember::ownOnly($request) || $request->boolean('mine')
            ? $request->user()->id
            : ($request->integer('member_id') ?: null);
        if ($member) {
            $q->where('performed_by', $member);
        }
        // Chuyển tiền nằm trong mục Chi.
        if ($request->query('kind') === 'expense' && $request->boolean('include_transfer')) {
            $q->whereIn('kind', ['expense', 'transfer']);
            $request->query->remove('kind');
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
            // Tìm theo mô tả, ghi chú, số tham chiếu hoặc tên danh mục.
            ->when(trim((string) $request->query('search')), fn ($q, $s) => $q->where(fn ($q) => $q
                ->where('description', 'like', "%{$s}%")->orWhere('note', 'like', "%{$s}%")
                ->orWhere('reference_no', 'like', "%{$s}%")
                ->orWhereHas('category', fn ($c) => $c->where('name', 'like', "%{$s}%"))));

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

    public function store(Request $request, Family $family, RecurringExpenseService $recurring, AiHabitService $habits)
    {
        $data = $this->validated($request);
        // Giao dịch do AI điền sẵn (ghi nhanh / chat / quét hóa đơn): học thói quen từ lựa chọn cuối cùng của người dùng.
        $ai = $request->validate([
            'ai_context' => 'nullable|array',
            'ai_context.source' => 'required_with:ai_context|string|in:'.implode(',', AiHabitService::SOURCES),
            'ai_context.text' => 'nullable|string|max:255',
            'ai_context.suggested' => 'nullable|array',
        ])['ai_context'] ?? null;
        // Chuyển tiền: cặp chi (người chuyển) + thu (người nhận), sửa/hủy cùng nhau.
        if ($data['kind'] === 'transfer') {
            return response()->json(['data' => $this->transfers->create($family, $data), 'warnings' => []], 201);
        }
        unset($data['receiver_id'], $data['to_credit_card_id']);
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
        $habits->learnCreated($tx, $ai);

        return response()->json(['data' => $tx, 'warnings' => $warnings], 201);
    }

    /** Nhập nhiều dòng một lần. */
    public function bulkStore(Request $request, Family $family, AiHabitService $habits)
    {
        $request->validate(['items' => 'required|array|min:1|max:100']);
        $results = [];
        foreach ($request->input('items') as $i => $item) {
            $data = validator($item, $this->rules())->validate();
            [$tx, $warnings] = $data['kind'] === 'transfer'
                ? [$this->transfers->create($family, $data), []]
                : $this->service->create($family, collect($data)->except(['receiver_id', 'to_credit_card_id'])->all());
            $habits->learnCreated($tx);
            $results[] = ['index' => $i, 'data' => $tx, 'warnings' => $warnings];
        }

        return response()->json($results, 201);
    }

    public function show(Family $family, Transaction $transaction)
    {
        return $transaction->load([
            'category', 'account', 'toAccount', 'creditCard', 'performer:id,name', 'creator:id,name', 'accountEntries',
            'cardEntries', 'group:id,name', 'recurringExpense:id,name', 'planItem:id,name',
            'pair:id,kind,financial_account_id,credit_card_id,performed_by', 'pair.account:id,name', 'pair.creditCard:id,card_name',
            'pair.performer:id,name',
        ]);
    }

    public function update(Request $request, Family $family, Transaction $transaction, AiHabitService $habits)
    {
        $rules = collect($this->rules())->map(fn ($r) => str_replace('required', 'sometimes', $r))->all();
        $data = $request->validate($rules);
        if ($transaction->transfer_pair_id) {
            return $this->transfers->update($transaction, $data);
        }
        // Ghi từ kế hoạch tích lũy / vay: chỉ sửa được mô tả, danh mục…, không đổi số tiền / loại / tài khoản / ngày.
        $differs = fn (string $k) => array_key_exists($k, $data) && match ($k) {
            'amount' => abs((float) $data[$k] - (float) $transaction->amount) > 0.001,
            'transaction_date' => substr((string) $data[$k], 0, 10) !== $transaction->transaction_date->toDateString(),
            default => (string) $data[$k] !== (string) $transaction->$k,
        };
        if ($transaction->plan_record_id
            && collect(['kind', 'amount', 'financial_account_id', 'transaction_date', 'payment_method', 'status'])->contains($differs)) {
            $this->notPlanRecord($transaction);
        }

        $before = $habits->snapshot($transaction);
        $result = $this->service->update($transaction, collect($data)->except(['receiver_id', 'to_credit_card_id'])->all());
        // Sửa danh mục / cách trả / tài khoản → thói quen mới (lần sau gợi ý theo lựa chọn này).
        $habits->learnUpdated($transaction, $before);

        return $result;
    }

    /** Ảnh hóa đơn đính kèm: {image (base64), mime, uploaded_at, expires_at}; 404 nếu không có / đã tự xóa. */
    public function receipt(Family $family, Transaction $transaction, ReceiptImageService $receipts)
    {
        return $receipts->read($transaction) ?? abort(404, 'Ảnh hóa đơn không còn (ảnh chỉ lưu '.ReceiptImageService::KEEP_DAYS.' ngày).');
    }

    /** Đính kèm / thay ảnh hóa đơn (base64). Ảnh tự xóa sau 30 ngày. */
    public function storeReceipt(Request $request, Family $family, Transaction $transaction, ReceiptImageService $receipts)
    {
        $data = $request->validate(['image' => 'required|string|max:12000000']);

        return $receipts->store($transaction, $data['image']);
    }

    public function destroyReceipt(Family $family, Transaction $transaction, ReceiptImageService $receipts)
    {
        $receipts->delete($transaction);

        return response()->noContent();
    }

    /** Sửa số tiền thực tế (kể cả giao dịch đã thanh toán / đã nhận: hoàn lại rồi ghi lại theo số mới). */
    public function changeAmount(Request $request, Family $family, Transaction $transaction)
    {
        $data = $request->validate(['amount' => 'required|numeric|gt:0|max:9999999999999999']);
        $this->notAssetIncome($transaction);
        $this->notPlanRecord($transaction);
        if ($transaction->transfer_pair_id) {
            return $this->transfers->update($transaction, ['amount' => (float) $data['amount']]);
        }

        return $this->service->changeAmount($transaction, (float) $data['amount']);
    }

    public function confirm(Family $family, Transaction $transaction)
    {
        $this->notTransfer($transaction);

        return $this->service->confirm($transaction);
    }

    /** Tích "Đã thanh toán": xác nhận trừ Còn lại thực tế, tùy chọn trừ số dư tài khoản / ghi nợ thẻ. */
    public function pay(Request $request, Family $family, Transaction $transaction)
    {
        $data = $request->validate([
            'deduct_account' => 'nullable|boolean',
            'deduct_remaining' => 'nullable|boolean',
        ]);
        $this->notTransfer($transaction);

        return $this->service->pay($transaction, (bool) ($data['deduct_account'] ?? true), (bool) ($data['deduct_remaining'] ?? true));
    }

    public function unpay(Family $family, Transaction $transaction)
    {
        $this->notTransfer($transaction);
        $this->notPlanRecord($transaction);

        return $this->service->unpay($transaction);
    }

    /** Bỏ tích "Đã nhận" khoản thu: về trạng thái chờ, giữ số đã ghi nhận. */
    public function unconfirm(Family $family, Transaction $transaction)
    {
        $this->notTransfer($transaction);
        $this->notAssetIncome($transaction);
        $this->notPlanRecord($transaction);

        return $this->service->unconfirm($transaction);
    }

    public function cancel(Request $request, Family $family, Transaction $transaction)
    {
        $this->notAssetIncome($transaction);
        $this->notPlanRecord($transaction);
        if ($transaction->transfer_pair_id) {
            // Hủy chuyển tiền = bỏ tích: chỉ người chuyển (người thực hiện bên chi).
            [$out] = $this->transfers->pairOf($transaction);
            app(RecurringExpenseService::class)->assertTransferSender($out->performed_by);

            return $this->transfers->cancel($transaction, $request->input('reason'));
        }

        return $this->service->cancel($transaction, $request->input('reason'));
    }

    /** Chuyển tiền luôn đã thực hiện: không tích / bỏ tích riêng từng bên. */
    private function notTransfer(Transaction $tx): void
    {
        if ($tx->transfer_pair_id) {
            throw ValidationException::withMessages(['status' => 'Chuyển tiền: sửa hoặc hủy ở giao dịch (áp dụng cho cả hai bên).']);
        }
    }

    /** Khoản thu/chi ghi khi tích kế hoạch tích lũy / vay: số tiền và trạng thái đi theo ô tích ở Kế hoạch. */
    private function notPlanRecord(Transaction $tx): void
    {
        if ($tx->plan_record_id) {
            throw ValidationException::withMessages(['status' => 'Khoản này ghi từ kế hoạch tích lũy / vay: bỏ tích ở Kế hoạch để hoàn tác.']);
        }
    }

    /** Khoản thu từ bán tài sản / rút tiền tích lũy: số tiền và trạng thái đi theo lần bán/rút. */
    private function notAssetIncome(Transaction $tx): void
    {
        if ($tx->asset_sale_id || $tx->asset_trade_id) {
            throw ValidationException::withMessages(['status' => 'Khoản thu từ bán/rút tích lũy: hoàn tác ở tài sản tích lũy.']);
        }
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
            'expense_group_item' => 'nullable|string|max:36', // hạng mục của khoản chi có chi tiết
            'plan_item_id' => 'nullable|integer',
            'make_recurring' => 'nullable|boolean',
            'recurring_expense_id' => 'nullable|integer',
            'recurring_period' => 'nullable|date',
            'performed_by' => 'nullable|integer',
            'receiver_id' => 'nullable|integer', // chuyển tiền: người nhận (trống = chính người chuyển)
            'to_credit_card_id' => 'nullable|integer', // chuyển tiền vào thẻ tín dụng (trả thẻ)
            'paid' => 'nullable|boolean',
            'deduct_account' => 'nullable|boolean',
            'deduct_remaining' => 'nullable|boolean',
        ];
    }
}
