<?php

namespace App\Http\Controllers\Finance;

use App\Http\Controllers\Controller;
use App\Models\Finance\Family;
use App\Models\Finance\PlanItem;
use App\Models\Finance\RecurringExpense;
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
    public function index(Request $request, Family $family)
    {
        $data = $request->validate($this->periodRules() + ['kind' => 'nullable|in:saving,expense,income']);
        $kind = $data['kind'] ?? 'saving';
        $items = $family->planItems()->with(['asset:id,name', 'category:id,name'])->where('kind', $kind)
            ->whereDate('period', RecurringExpense::periodKey($data['year'], $data['month']))->orderBy('id')->get();

        if ($kind !== 'saving') {
            // Thực tế = giao dịch gắn vào khoản (chi: đã thanh toán; chưa thanh toán tính riêng).
            $txs = $family->transactions()->whereIn('plan_item_id', $items->pluck('id'))->where('status', 'confirmed')
                ->get(['plan_item_id', 'kind', 'amount', 'paid_at', 'payment_method']);
            $items = $items->map(function (PlanItem $i) use ($txs) {
                $mine = $txs->where('plan_item_id', $i->id);
                $paid = $mine->filter(fn ($t) => $t->kind !== 'expense' || $t->paid_at !== null);

                return $i->toArray() + [
                    'actual_amount' => round((float) $paid->sum('amount'), 2),
                    'pending_amount' => round((float) $mine->sum('amount') - (float) $paid->sum('amount'), 2),
                    'items_count' => $mine->count(),
                ];
            });
        }

        return ['items' => $items->values(), 'total' => round((float) $items->sum('amount'), 2)];
    }

    public function store(Request $request, Family $family)
    {
        $data = $request->validate($this->periodRules() + $this->rules() + ['kind' => 'nullable|in:saving,expense,income']);
        $kind = $data['kind'] ?? 'saving';
        $this->checkRefs($family, $kind, $data);
        $item = $family->planItems()->create([
            'kind' => $kind,
            'period' => RecurringExpense::periodKey($data['year'], $data['month']),
        ] + collect($data)->only(['name', 'amount', 'asset_id', 'category_id', 'note'])->all());

        return response()->json($item->load(['asset:id,name', 'category:id,name']), 201);
    }

    public function update(Request $request, Family $family, PlanItem $planItem)
    {
        $rules = collect($this->rules())->map(fn ($r) => preg_replace('/^required\|/', 'sometimes|', $r))->all();
        $data = $request->validate($rules + $this->periodRules(false));
        $this->checkRefs($family, $planItem->kind, $data);
        if (isset($data['year'], $data['month'])) {
            $data['period'] = RecurringExpense::periodKey($data['year'], $data['month']);
        }
        unset($data['year'], $data['month']);
        $planItem->update($data);

        return $planItem->load(['asset:id,name', 'category:id,name']);
    }

    public function destroy(Family $family, PlanItem $planItem)
    {
        DB::transaction(function () use ($planItem) {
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
            'amount' => 'required|numeric|not_in:0|min:-9999999999999999|max:9999999999999999',
            'asset_id' => 'nullable|integer',
            'category_id' => 'nullable|integer',
            'note' => 'nullable|string|max:500',
        ];
    }
}
