<?php

namespace App\Http\Controllers\Finance;

use App\Http\Controllers\Controller;
use App\Models\Finance\Family;
use App\Models\Finance\PlanItem;
use App\Models\Finance\RecurringExpense;
use Illuminate\Http\Request;
use Illuminate\Validation\ValidationException;

/** Kế hoạch lẻ theo tháng (tích lũy): + gửi thêm, − rút/giảm. */
class PlanItemController extends Controller
{
    public function index(Request $request, Family $family)
    {
        $data = $request->validate($this->periodRules() + ['kind' => 'nullable|in:saving']);
        $items = $family->planItems()->with('asset:id,name')->where('kind', $data['kind'] ?? 'saving')
            ->whereDate('period', RecurringExpense::periodKey($data['year'], $data['month']))->orderBy('id')->get();

        return ['items' => $items, 'total' => round((float) $items->sum('amount'), 2)];
    }

    public function store(Request $request, Family $family)
    {
        $data = $request->validate($this->periodRules() + $this->rules());
        $this->checkAsset($family, $data['asset_id'] ?? null);
        $item = $family->planItems()->create([
            'kind' => 'saving',
            'period' => RecurringExpense::periodKey($data['year'], $data['month']),
        ] + collect($data)->only(['name', 'amount', 'asset_id', 'note'])->all());

        return response()->json($item->load('asset:id,name'), 201);
    }

    public function update(Request $request, Family $family, PlanItem $planItem)
    {
        $data = $request->validate(collect($this->rules())->map(fn ($r) => str_replace('required', 'sometimes', $r))->all());
        $this->checkAsset($family, $data['asset_id'] ?? null);
        $planItem->update($data);

        return $planItem->load('asset:id,name');
    }

    public function destroy(Family $family, PlanItem $planItem)
    {
        $planItem->delete();

        return response()->noContent();
    }

    private function checkAsset(Family $family, $assetId): void
    {
        if ($assetId && ! $family->assets()->whereKey($assetId)->exists()) {
            throw ValidationException::withMessages(['asset_id' => 'Tài sản không hợp lệ.']);
        }
    }

    private function periodRules(): array
    {
        return ['year' => 'required|integer|min:2000|max:2100', 'month' => 'required|integer|min:1|max:12'];
    }

    private function rules(): array
    {
        return [
            'name' => 'required|string|max:150',
            'amount' => 'required|numeric|not_in:0|min:-9999999999999999|max:9999999999999999',
            'asset_id' => 'nullable|integer',
            'note' => 'nullable|string|max:500',
        ];
    }
}
