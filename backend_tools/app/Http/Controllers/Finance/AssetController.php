<?php

namespace App\Http\Controllers\Finance;

use App\Http\Controllers\Controller;
use App\Models\Finance\Asset;
use App\Models\Finance\AssetSale;
use App\Models\Finance\AssetValuation;
use App\Services\Finance\AssetSaleService;
use App\Models\Finance\Family;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

class AssetController extends Controller
{
    public function index(Request $request, Family $family)
    {
        $assets = $family->assets()
            ->when($request->query('status'), fn ($q, $s) => $q->where('status', $s))
            ->orderBy('asset_type')->orderBy('name')->get();

        return [
            'data' => $assets,
            'totals' => [
                'original_value' => round($assets->sum('original_value'), 2),
                'current_value' => round($assets->sum('current_value'), 2),
                'profit' => round($assets->sum('profit'), 2),
                'realized_profit' => round($assets->sum('realized_profit'), 2),
            ],
        ];
    }

    public function store(Request $request, Family $family)
    {
        $data = $request->validate($this->rules());
        $data['current_unit_price'] ??= $data['original_unit_price'];

        $asset = DB::transaction(function () use ($family, $data) {
            $asset = $family->assets()->create($data);
            $this->snapshot($asset, $data['acquired_at'] ?? now()->toDateString(), 'Ghi nhận ban đầu');

            return $asset;
        });

        return response()->json($asset, 201);
    }

    public function show(Family $family, Asset $asset)
    {
        return $this->detail($asset);
    }

    /** Bán tài sản (một phần hoặc toàn bộ). */
    public function sell(Request $request, Family $family, Asset $asset, AssetSaleService $service)
    {
        $data = $request->validate([
            'sale_date' => 'required|date',
            'quantity' => 'required|numeric|gt:0',
            'unit_price' => 'required|numeric|min:0',
            'total_amount' => 'nullable|numeric|min:0',
            'financial_account_id' => 'nullable|integer',
            'note' => 'nullable|string|max:500',
        ]);
        $service->sell($asset, $data);

        return response()->json($this->detail($asset->fresh()), 201);
    }

    /** Hoàn tác một lần bán. */
    public function cancelSale(Family $family, Asset $asset, AssetSale $sale, AssetSaleService $service)
    {
        abort_unless($sale->asset_id === $asset->id, 404);
        $service->cancel($sale);

        return $this->detail($asset->fresh());
    }

    private function detail(Asset $asset): array
    {
        return $asset->toArray() + [
            'valuations' => $asset->valuations()->orderByDesc('valuation_date')->orderByDesc('id')->get(),
            'sales' => $asset->sales()->with('account:id,name')->orderByDesc('sale_date')->orderByDesc('id')->get(),
        ];
    }

    public function update(Request $request, Family $family, Asset $asset)
    {
        $rules = collect($this->rules())->except(['quantity', 'current_unit_price'])
            ->map(fn ($r) => str_replace('required', 'sometimes', $r))->all();
        $data = $request->validate($rules + ['status' => 'sometimes|in:holding,sold', 'sold_at' => 'nullable|date']);
        // Đánh dấu bán thủ công (không qua "Bán"): giữ ngày bán để tính tích lũy các tháng trước.
        if (isset($data['status'])) {
            $data['sold_at'] = $data['status'] === 'sold' ? ($data['sold_at'] ?? $asset->sold_at?->toDateString() ?? now()->toDateString()) : null;
        }
        $asset->update($data);

        return $asset;
    }

    public function destroy(Family $family, Asset $asset)
    {
        $asset->delete();

        return response()->noContent();
    }

    /** Cập nhật định giá: lưu lịch sử, không chỉ ghi đè giá hiện tại. */
    public function revalue(Request $request, Family $family, Asset $asset)
    {
        $data = $request->validate([
            'valuation_date' => 'required|date',
            'unit_price' => 'required|numeric|min:0',
            'quantity' => 'nullable|numeric|min:0',
            'note' => 'nullable|string|max:500',
        ]);

        return DB::transaction(function () use ($asset, $data) {
            $asset->update([
                'current_unit_price' => $data['unit_price'],
                'quantity' => $data['quantity'] ?? $asset->quantity,
            ]);
            $this->snapshot($asset, $data['valuation_date'], $data['note'] ?? null);

            return $this->detail($asset->fresh());
        });
    }

    /** Sửa một lần định giá đã ghi (ngày, đơn giá, số lượng, ghi chú). */
    public function updateValuation(Request $request, Family $family, Asset $asset, AssetValuation $valuation)
    {
        abort_unless($valuation->asset_id === $asset->id, 404);
        $data = $request->validate([
            'valuation_date' => 'sometimes|date',
            'unit_price' => 'sometimes|numeric|min:0',
            'quantity' => 'sometimes|numeric|min:0',
            'note' => 'nullable|string|max:500',
        ]);

        return DB::transaction(function () use ($asset, $valuation, $data) {
            $valuation->fill($data);
            $valuation->total_value = round((float) $valuation->quantity * (float) $valuation->unit_price, 2);
            $valuation->save();
            $this->syncFromValuations($asset);

            return $this->detail($asset->fresh());
        });
    }

    /** Xoá một lần định giá (giữ lại ít nhất một). */
    public function destroyValuation(Family $family, Asset $asset, AssetValuation $valuation)
    {
        abort_unless($valuation->asset_id === $asset->id, 404);
        if ($asset->valuations()->count() <= 1) {
            throw ValidationException::withMessages(['valuation' => 'Phải giữ lại ít nhất một lần định giá.']);
        }

        return DB::transaction(function () use ($asset, $valuation) {
            $valuation->delete();
            $this->syncFromValuations($asset);

            return $this->detail($asset->fresh());
        });
    }

    /** Giá và số lượng hiện tại theo lần định giá mới nhất (trừ các lần bán sau đó). */
    private function syncFromValuations(Asset $asset): void
    {
        $asset->load(['valuations', 'sales']);
        $latest = $asset->valuations->sortBy(fn ($v) => $v->valuation_date->toDateString().sprintf('%010d', $v->id))->last();
        if (! $latest) {
            return;
        }
        $asset->update([
            'current_unit_price' => $latest->unit_price,
            'quantity' => AssetSaleService::quantityAt($asset, '9999-12-31'),
        ]);
    }

    private function snapshot(Asset $asset, string $date, ?string $note): void
    {
        $asset->valuations()->create([
            'valuation_date' => $date,
            'quantity' => $asset->quantity,
            'unit_price' => $asset->current_unit_price,
            'total_value' => $asset->current_value,
            'note' => $note,
        ]);
    }

    private function rules(): array
    {
        return [
            'name' => 'required|string|max:150',
            'asset_type' => 'required|in:term_deposit,gold,foreign_currency,stock,real_estate,other',
            'unit' => 'nullable|string|max:30',
            'quantity' => 'required|numeric|min:0',
            'original_unit_price' => 'required|numeric|min:0',
            'current_unit_price' => 'nullable|numeric|min:0',
            'currency' => 'nullable|string|size:3',
            'acquired_at' => 'nullable|date',
            'include_in_net_worth' => 'nullable|boolean',
            'note' => 'nullable|string|max:500',
        ];
    }
}
