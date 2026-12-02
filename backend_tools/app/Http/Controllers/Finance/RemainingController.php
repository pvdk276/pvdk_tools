<?php

namespace App\Http\Controllers\Finance;

use App\Http\Controllers\Controller;
use App\Models\Finance\Family;
use App\Models\Finance\RemainingItem;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

/** Mục "Còn lại": dữ liệu độc lập do người dùng nhập, không ghi đè bằng Thu - Chi. */
class RemainingController extends Controller
{
    public function index(Request $request, Family $family)
    {
        $data = $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
        ]);
        $period = $family->period($data['year'], $data['month']);
        $records = $family->remainingRecords()->where('finance_period_id', $period->id)->get()->keyBy('remaining_item_id');

        return $family->remainingItems()->orderBy('sort_order')->get()
            ->filter(fn ($i) => ! $i->is_hidden || isset($records[$i->id]))
            ->map(fn ($i) => [
                'remaining_item_id' => $i->id,
                'name' => $i->name,
                'is_hidden' => $i->is_hidden,
                'planned_amount' => $records[$i->id]->planned_amount ?? null,
                'actual_amount' => $records[$i->id]->actual_amount ?? null,
                'note' => $records[$i->id]->note ?? null,
            ])->values();
    }

    public function upsert(Request $request, Family $family)
    {
        $data = $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
            'items' => 'required|array',
            'items.*.remaining_item_id' => 'required|integer',
            'items.*.planned_amount' => 'nullable|numeric',
            'items.*.actual_amount' => 'nullable|numeric',
            'items.*.note' => 'nullable|string|max:500',
        ]);
        $period = $family->period($data['year'], $data['month']);
        $ids = $family->remainingItems()->pluck('id')->all();

        DB::transaction(function () use ($family, $period, $data, $ids) {
            foreach ($data['items'] as $item) {
                abort_unless(in_array($item['remaining_item_id'], $ids), 422, 'Mục không hợp lệ.');
                $family->remainingRecords()->updateOrCreate(
                    ['finance_period_id' => $period->id, 'remaining_item_id' => $item['remaining_item_id']],
                    collect($item)->only(['planned_amount', 'actual_amount', 'note'])->all(),
                );
            }
        });

        return response()->json(['ok' => true]);
    }

    public function storeItem(Request $request, Family $family)
    {
        $data = $request->validate(['name' => 'required|string|max:100']);
        $data['sort_order'] = (int) $family->remainingItems()->max('sort_order') + 1;

        return response()->json($family->remainingItems()->create($data), 201);
    }

    public function updateItem(Request $request, Family $family, RemainingItem $remainingItem)
    {
        $remainingItem->update($request->validate([
            'name' => 'sometimes|string|max:100',
            'is_hidden' => 'sometimes|boolean',
        ]));

        return $remainingItem;
    }
}
