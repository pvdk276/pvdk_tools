<?php

namespace App\Http\Controllers\Finance;

use App\Http\Middleware\EnsureFamilyMember;
use App\Http\Controllers\Controller;
use App\Models\Finance\Family;
use App\Models\Finance\PlanItem;
use App\Models\Finance\RecurringExpense;
use App\Services\Finance\AiHabitService;
use App\Services\Finance\PlanItemService;
use App\Services\Finance\RecurringExpenseService;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

/**
 * Kế hoạch lẻ theo tháng:
 *  - saving: tích lũy + gửi thêm, − rút/giảm;
 *  - expense / income: kế hoạch chi/thu phát sinh thêm, mỗi khoản riêng (tên = nội dung, loại để thống kê).
 */
class PlanItemController extends Controller
{
    /** Loại kế hoạch mà tích "Đã thanh toán" ghi khoản thu/chi mới (không gắn giao dịch có sẵn). */
    private const RECORD_KINDS = ['saving', 'loan'];

    public function index(Request $request, Family $family)
    {
        $data = $request->validate($this->periodRules() + ['kind' => 'nullable|in:saving,expense,income,loan']);
        $kind = $data['kind'] ?? 'saving';
        $items = $family->planItems()->with(['asset:id,name', 'category:id,name', 'liability:id,name'])->where('kind', $kind)
            // Thành viên chỉ xem của mình: chỉ kế hoạch được giao cho mình.
            ->when(EnsureFamilyMember::ownOnly($request), fn ($q) => $q->where('assignee_id', $request->user()->id))
            ->whereDate('period', RecurringExpense::periodKey($data['year'], $data['month']))->orderBy('id')->get();

        $service = app(PlanItemService::class);
        $total = round((float) $items->sum('amount'), 2);
        if (in_array($kind, self::RECORD_KINDS, true)) {
            // Tích lũy / vay: ô "Đã thanh toán" ghi khoản thu/chi thật.
            $rows = $service->presentRecords($items);
            $paid = collect($rows)->where('paid', true);

            return ['items' => $rows, 'total' => $total, 'paid_count' => $paid->count(),
                'paid_total' => round((float) $paid->sum('actual'), 2)];
        }

        // Trạng thái như khoản cố định: đã tích, đã ghi nhận, thực tế, giao dịch chờ.
        return ['items' => $service->present($items), 'total' => $total];
    }

    public function store(Request $request, Family $family)
    {
        $data = $request->validate($this->periodRules() + $this->rules() + ['kind' => 'nullable|in:saving,expense,income,loan']);
        $kind = $data['kind'] ?? 'saving';
        $this->checkRefs($family, $kind, $data);
        $item = $family->planItems()->create([
            'kind' => $kind,
            'period' => RecurringExpense::periodKey($data['year'], $data['month']),
            'assignee_id' => app(RecurringExpenseService::class)->assertAssignee($family, $kind, $data['assignee_id'] ?? null),
        ] + collect($data)->only(['name', 'amount', 'asset_id', 'liability_id', 'category_id', 'note', 'details'])->all());
        app(AiHabitService::class)->learnCreated($item);

        return response()->json($item->load(['asset:id,name', 'category:id,name', 'liability:id,name']), 201);
    }

    public function update(Request $request, Family $family, PlanItem $planItem)
    {
        $rules = collect($this->rules())->map(fn ($r) => preg_replace('/^required\|/', 'sometimes|', $r))->all();
        $data = $request->validate($rules + $this->periodRules(false));
        $this->checkRefs($family, $planItem->kind, $data);
        if (array_key_exists('assignee_id', $data)) {
            $data['assignee_id'] = app(RecurringExpenseService::class)->assertAssignee($family, $planItem->kind, $data['assignee_id']);
        }
        if ($planItem->paid_at && in_array($planItem->kind, self::RECORD_KINDS, true)) {
            $changed = collect(['amount', 'asset_id', 'year', 'month'])->filter(fn ($k) => array_key_exists($k, $data)
                && ($k === 'amount' ? round((float) $data[$k], 2) !== round((float) $planItem->amount, 2)
                    : ($k === 'asset_id' ? $data[$k] != $planItem->asset_id
                        : (int) $data[$k] !== ($k === 'year' ? $planItem->period->year : $planItem->period->month))));
            if ($changed->isNotEmpty()) {
                throw ValidationException::withMessages(['amount' => 'Khoản đã thanh toán: bỏ tích trước khi sửa số tiền, tài sản hoặc tháng.']);
            }
        }
        if (isset($data['year'], $data['month'])) {
            $data['period'] = RecurringExpense::periodKey($data['year'], $data['month']);
        }
        unset($data['year'], $data['month']);
        $before = app(AiHabitService::class)->snapshot($planItem);
        $planItem->update($data);
        app(AiHabitService::class)->learnUpdated($planItem, $before);

        return $planItem->load(['asset:id,name', 'category:id,name', 'liability:id,name']);
    }

    /** Tích "Đã thanh toán" / "Đã nhận", hoặc chỉ ghi nhận số thực tế (record_only). */
    public function pay(Request $request, Family $family, PlanItem $planItem, PlanItemService $service)
    {
        $data = $request->validate([
            'amount' => 'nullable|numeric|gt:0|max:9999999999999999',
            'transaction_date' => 'nullable|date',
            'financial_account_id' => 'nullable|integer',
            'record_only' => 'nullable|boolean',
        ]);
        if (! empty($data['financial_account_id']) && ! $family->accounts()->whereKey($data['financial_account_id'])->exists()) {
            throw ValidationException::withMessages(['financial_account_id' => 'Tài khoản không hợp lệ.']);
        }
        if (in_array($planItem->kind, self::RECORD_KINDS, true)) {
            return $service->payRecord($family, $planItem, $data);
        }

        return $service->pay($family, $planItem, $data);
    }

    public function unpay(Family $family, PlanItem $planItem, PlanItemService $service)
    {
        if (in_array($planItem->kind, self::RECORD_KINDS, true)) {
            return $service->unpayRecord($planItem);
        }

        return $service->unpay($planItem);
    }

    public function destroy(Family $family, PlanItem $planItem, PlanItemService $service)
    {
        DB::transaction(function () use ($planItem, $service) {
            // Tích lũy / vay đã tích: hủy luôn khoản thu/chi và gửi/rút tài sản đã ghi.
            if (in_array($planItem->kind, self::RECORD_KINDS, true)) {
                $service->cancelRecords($planItem);
            }
            // Giao dịch đã gắn vẫn giữ, chỉ bỏ liên kết (thành phát sinh ngoài kế hoạch).
            $planItem->transactions()->update(['plan_item_id' => null]);
            $planItem->delete();
        });

        return response()->noContent();
    }

    private function checkRefs(Family $family, string $kind, array $data): void
    {
        if (! empty($data['asset_id']) && ! $family->assets()->whereKey($data['asset_id'])->exists()) {
            throw ValidationException::withMessages(['asset_id' => 'Tài sản không hợp lệ.']);
        }
        if (! empty($data['liability_id']) && ! $family->liabilities()->whereKey($data['liability_id'])->exists()) {
            throw ValidationException::withMessages(['liability_id' => 'Khoản vay không hợp lệ.']);
        }
        if (! empty($data['category_id'])
            && ! $family->categories()->whereKey($data['category_id'])->where('type', $kind)->exists()) {
            throw ValidationException::withMessages(['category_id' => 'Loại không hợp lệ.']);
        }
    }

    private function periodRules(bool $required = true): array
    {
        $r = $required ? 'required' : 'sometimes';

        return ['year' => "$r|integer|min:2000|max:2100", 'month' => "$r|integer|min:1|max:12"];
    }

    private function rules(): array
    {
        return [
            'name' => 'required|string|max:150',
            'amount' => 'required|numeric|min:-9999999999999999|max:9999999999999999',
            'asset_id' => 'nullable|integer',
            'liability_id' => 'nullable|integer', // kế hoạch trả vay: khoản vay liên quan
            'category_id' => 'nullable|integer',
            'note' => 'nullable|string|max:500',
            'assignee_id' => 'nullable|integer', // thành viên phụ trách (thu/chi)
            // Chi tiết ghi chú {name, amount}: không ảnh hưởng số tiền kế hoạch.
            'details' => 'nullable|array|max:200',
            'details.*.name' => 'nullable|string|max:255',
            'details.*.amount' => 'nullable|numeric|min:-9999999999999999|max:9999999999999999',
        ];
    }
}
