<?php

namespace App\Http\Controllers\Finance;

use App\Http\Middleware\EnsureFamilyMember;
use App\Http\Controllers\Controller;
use App\Models\Finance\Asset;
use App\Models\Finance\AssetContribution;
use App\Models\Finance\AssetSale;
use App\Models\Finance\AssetValuation;
use App\Services\Finance\AssetSaleService;
use App\Models\Finance\Family;
use App\Models\Finance\RecurringExpense;
use App\Services\Finance\LedgerService;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

class AssetController extends Controller
{
    public function index(Request $request, Family $family)
    {
        $assets = $family->assets()
            ->when(EnsureFamilyMember::ownOnly(request()), fn ($q) => $q->assignedTo(request()->user()->id))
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
        $data = $request->validate($this->rules() + ['cash_balance' => 'nullable|numeric|min:0']);
        if (array_key_exists('assignee_id', $data)) {
            $data['assignee_id'] = Asset::validAssignee($family->id, $data['assignee_id']);
        }
        if ($data['asset_type'] === 'stock') {
            // Tài khoản chứng khoán: bắt đầu bằng tiền mặt; thêm mã cổ phiếu ở màn chi tiết.
            $data['cash_balance'] = round((float) ($data['cash_balance'] ?? 0), 2);
            $data['quantity'] = 1;
            $data['unit'] = null;
            $data['original_unit_price'] = $data['current_unit_price'] = $data['cash_balance'];
        } else {
            unset($data['cash_balance']);
            $data['current_unit_price'] ??= $data['original_unit_price'];
        }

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
        $this->assertNotPortfolio($asset, 'Bán từng mã ở mục Cổ phiếu.');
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

    public function detail(Asset $asset): array
    {
        $out = $asset->toArray() + [
            'valuations' => $asset->valuations()->orderByDesc('valuation_date')->orderByDesc('id')->get(),
            'sales' => $asset->sales()->with('account:id,name')->orderByDesc('sale_date')->orderByDesc('id')->get(),
        ];
        if ($asset->isPortfolio()) {
            $holdings = $asset->holdings()->get();
            $out += [
                'holdings' => $holdings,
                'stock_value' => round($holdings->sum('market_value'), 2),
                'stock_cost' => round($holdings->sum('cost_value'), 2),
                'trades' => $asset->trades()->with(['holding:id,symbol', 'account:id,name'])
                    ->orderByDesc('trade_date')->orderByDesc('id')->get(),
                'contributions' => $asset->contributions()->with('account:id,name')
                    ->orderByDesc('contribution_date')->orderByDesc('id')->get(),
            ];
        }

        return $out;
    }

    private function assertNotPortfolio(Asset $asset, string $message): void
    {
        if ($asset->isPortfolio()) {
            throw ValidationException::withMessages(['asset' => $message]);
        }
    }

    public function update(Request $request, Family $family, Asset $asset)
    {
        $rules = collect($this->rules())->except(['quantity', 'current_unit_price'])
            ->map(fn ($r) => preg_replace('/required(_unless:[^|]+)?/', 'sometimes', $r))->all();
        $data = $request->validate($rules + ['status' => 'sometimes|in:holding,sold', 'sold_at' => 'nullable|date']);
        if (array_key_exists('assignee_id', $data)) {
            $data['assignee_id'] = Asset::validAssignee($family->id, $data['assignee_id']);
        }
        if (isset($data['asset_type']) && ($data['asset_type'] === 'stock') !== $asset->isPortfolio()) {
            throw ValidationException::withMessages(['asset_type' => 'Không đổi được loại tài sản sang/từ cổ phiếu. Hãy tạo tài sản mới.']);
        }
        if ($asset->isPortfolio()) {
            // Giá trị tính từ tiền mặt + các mã cổ phiếu.
            unset($data['original_unit_price'], $data['unit'], $data['status'], $data['sold_at']);
        }
        // Đánh dấu bán thủ công (không qua "Bán"): giữ ngày bán để tính tích lũy các tháng trước.
        if (isset($data['status'])) {
            $data['sold_at'] = $data['status'] === 'sold' ? ($data['sold_at'] ?? $asset->sold_at?->toDateString() ?? now()->toDateString()) : null;
        }
        $asset->update($data);

        return $asset;
    }

    /**
     * Xoá tài sản. Đang gắn với khoản tích lũy cố định còn hiệu lực → không cho xoá.
     * revert_money (mặc định có): hoàn lại các giao dịch tiền liên quan (nạp/gửi thêm, bán, rút) vào tài khoản.
     */
    public function destroy(Request $request, Family $family, Asset $asset, LedgerService $ledger)
    {
        [$y, $m] = $family->periodOf(now());
        $used = RecurringExpense::where('family_id', $family->id)->where('kind', 'saving')
            ->where('asset_id', $asset->id)->where(fn ($q) => $q->whereNull('end_period')
                ->orWhereDate('end_period', '>=', RecurringExpense::periodKey($y, $m)))
            ->pluck('name');
        if ($used->isNotEmpty()) {
            throw ValidationException::withMessages(['asset' => 'Tài sản đang dùng trong tích lũy cố định: '
                .$used->join(', ').'. Hãy xoá hoặc kết thúc khoản đó trước.']);
        }

        DB::transaction(function () use ($request, $asset, $ledger) {
            if ($request->boolean('revert_money', true)) {
                $records = collect()
                    ->merge($asset->contributions()->where('status', 'confirmed')->get())
                    ->merge($asset->sales()->where('status', 'confirmed')->get())
                    ->merge($asset->trades()->where('status', 'confirmed')->get());
                $transactions = app(\App\Services\Finance\TransactionService::class);
                foreach ($records as $r) {
                    // Gửi / rút theo kế hoạch tích lũy thêm: hủy khoản thu/chi đã ghi, khoản kế hoạch về chưa thanh toán.
                    if ($r instanceof AssetContribution && $r->plan_item_id) {
                        $plan = \App\Models\Finance\PlanItem::find($r->plan_item_id);
                        $plan?->records()->where('status', '!=', 'cancelled')->get()
                            ->each(fn ($tx) => $transactions->cancel($tx, 'Xoá tài sản '.$asset->name));
                        $plan?->update(['paid_at' => null]);
                    }
                    // Khoản thu trong lịch sử từ bán / rút tiền.
                    match (true) {
                        $r instanceof AssetSale => $transactions->cancelAssetIncome('asset_sale_id', $r->id),
                        $r instanceof \App\Models\Finance\AssetTrade => $transactions->cancelAssetIncome('asset_trade_id', $r->id),
                        default => null,
                    };
                    $ledger->voidFor($r);
                    $r->update(['status' => 'cancelled', 'cancelled_at' => now()]);
                }
            }
            $asset->delete();
        });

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
        $this->assertNotPortfolio($asset, 'Cập nhật giá từng mã ở mục Cổ phiếu.');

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
        $this->assertNotPortfolio($asset, 'Lịch sử định giá của tài khoản chứng khoán được ghi tự động.');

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
            // Lần định giá tạo từ khoản gửi thêm: bỏ liên kết (khoản gửi vẫn giữ) rồi mới xoá được.
            AssetContribution::where('asset_valuation_id', $valuation->id)->update(['asset_valuation_id' => null]);
            $valuation->delete();
            // Tài khoản chứng khoán: giá trị hiện tại tính từ tiền mặt + các mã, chỉ xoá điểm lịch sử.
            if (! $asset->isPortfolio()) {
                $this->syncFromValuations($asset);
            }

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
            'quantity' => 'required_unless:asset_type,stock|numeric|min:0',
            'original_unit_price' => 'required_unless:asset_type,stock|numeric|min:0',
            'current_unit_price' => 'nullable|numeric|min:0',
            'currency' => 'nullable|string|size:3',
            'acquired_at' => 'nullable|date',
            'include_in_net_worth' => 'nullable|boolean',
            'note' => 'nullable|string|max:500',
            'assignee_id' => 'nullable|integer',
        ];
    }
}
