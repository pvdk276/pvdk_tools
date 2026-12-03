<?php

namespace App\Http\Controllers\Finance;

use App\Http\Controllers\Controller;
use App\Models\Finance\Family;
use App\Models\Finance\RemainingItem;
use App\Services\Finance\RemainingService;
use App\Services\Finance\ReportService;
use Illuminate\Http\Request;

/** Mục "Còn lại": do người dùng nhập, lũy kế từ tháng trước, không ghi đè bằng Thu - Chi. */
class RemainingController extends Controller
{
    public function index(Request $request, Family $family, RemainingService $service)
    {
        $data = $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
        ]);

        return $service->forPeriod($family, $data['year'], $data['month']);
    }

    /** Còn lại kế hoạch (tự tính) = Còn lại đầu tháng + Thu kế hoạch − Chi kế hoạch. */
    public function plan(Request $request, Family $family, ReportService $reports)
    {
        $data = $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
        ]);

        return $reports->remainingPlanned($family, $data['year'], $data['month']);
    }

    /** Sửa kế hoạch Còn lại cuối tháng (kể cả tháng trước); null = tự tính. Các tháng sau lấy số này làm đầu kỳ. */
    public function updatePlan(Request $request, Family $family, ReportService $reports)
    {
        $data = $request->validate([
            'year' => 'required|integer|min:2000|max:2100',
            'month' => 'required|integer|min:1|max:12',
            'planned_amount' => 'nullable|numeric|min:-9999999999999999|max:9999999999999999',
        ]);
        $family->period($data['year'], $data['month'])->update(['remaining_planned' => $data['planned_amount'] ?? null]);

        return $reports->remainingPlanned($family, $data['year'], $data['month']);
    }

    /** Lưu số nhập tay (thực tế; kế hoạch tự tính nên bỏ qua); trường không gửi giữ nguyên, gửi null = chuyển từ tháng trước. */
    public function upsert(Request $request, Family $family, RemainingService $service)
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
        // validate() bỏ các khóa không gửi lên → giữ phân biệt "không gửi" và "gửi null".
        $items = collect($request->input('items'))->map(fn ($i) => collect($i)
            ->only(['remaining_item_id', 'actual_amount', 'note'])->all())->all();
        $service->save($family, $data['year'], $data['month'], $items);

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
