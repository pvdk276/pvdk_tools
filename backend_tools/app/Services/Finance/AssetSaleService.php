<?php

namespace App\Services\Finance;

use App\Models\Finance\Asset;
use App\Models\Finance\AssetSale;
use App\Models\Finance\FinancialAccount;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

/**
 * Bán tài sản: bán một phần hoặc toàn bộ, có ngày bán và giá bán.
 *  - Số lượng nắm giữ giảm; bán hết → trạng thái "đã bán", ghi ngày bán hết.
 *  - Giá vốn = số lượng bán × đơn giá gốc; lãi/lỗ đã thực hiện = tiền thu − giá vốn.
 *  - Có chọn tài khoản nhận tiền → tài khoản tăng (không phải thu nhập, chỉ chuyển tài sản thành tiền).
 */
class AssetSaleService
{
    public function __construct(private LedgerService $ledger) {}

    public function sell(Asset $asset, array $data): AssetSale
    {
        $qty = round((float) $data['quantity'], 6);
        $held = (float) $asset->quantity;
        if ($qty <= 0 || $qty > $held + 1e-9) {
            throw ValidationException::withMessages(['quantity' => 'Số lượng bán phải lớn hơn 0 và không vượt quá số đang nắm giữ ('.rtrim(rtrim(number_format($held, 6, '.', ''), '0'), '.').').']);
        }
        $date = CarbonImmutable::parse($data['sale_date'])->toDateString();
        if ($asset->acquired_at && $date < $asset->acquired_at->toDateString()) {
            throw ValidationException::withMessages(['sale_date' => 'Ngày bán phải sau ngày mua.']);
        }
        $account = null;
        if (! empty($data['financial_account_id'])) {
            $account = FinancialAccount::where('family_id', $asset->family_id)->find($data['financial_account_id']);
            if (! $account) {
                throw ValidationException::withMessages(['financial_account_id' => 'Tài khoản không hợp lệ.']);
            }
        }

        return DB::transaction(function () use ($asset, $data, $qty, $held, $date, $account) {
            $total = round($data['total_amount'] ?? $qty * (float) $data['unit_price'], 2);
            $cost = round($qty * (float) $asset->original_unit_price, 2);
            $sale = AssetSale::create([
                'family_id' => $asset->family_id,
                'asset_id' => $asset->id,
                'sale_date' => $date,
                'quantity' => $qty,
                'unit_price' => $data['unit_price'],
                'total_amount' => $total,
                'cost_basis' => $cost,
                'profit' => round($total - $cost, 2),
                'financial_account_id' => $account?->id,
                'note' => $data['note'] ?? null,
            ]);

            $remaining = round($held - $qty, 6);
            $asset->update([
                'quantity' => $remaining,
                'status' => $remaining <= 0 ? 'sold' : 'holding',
                'sold_at' => $remaining <= 0 ? $date : null,
            ]);

            if ($account) {
                // Tiền bán về tài khoản: ghi khoản thu trong lịch sử (tài khoản tăng qua khoản thu này).
                app(TransactionService::class)->recordAssetIncome($asset->family, $account, $total, $date,
                    'Bán '.$asset->name, ['asset_sale_id' => $sale->id]);
            }

            return $sale->fresh('account:id,name');
        });
    }

    /** Hoàn tác một lần bán: trả lại số lượng, đảo bút toán tài khoản. */
    public function cancel(AssetSale $sale): AssetSale
    {
        if ($sale->status === 'cancelled') {
            return $sale;
        }

        return DB::transaction(function () use ($sale) {
            $asset = $sale->asset;
            $asset->update([
                'quantity' => round((float) $asset->quantity + (float) $sale->quantity, 6),
                'status' => 'holding',
                'sold_at' => null,
            ]);
            app(TransactionService::class)->cancelAssetIncome('asset_sale_id', $sale->id);
            $this->ledger->voidFor($sale); // lần bán cũ ghi thẳng vào tài khoản
            $sale->update(['status' => 'cancelled', 'cancelled_at' => now()]);

            return $sale->fresh();
        });
    }

    /**
     * Số lượng nắm giữ tại cuối ngày $day: số lượng của lần định giá gần nhất (≤ $day)
     * trừ các lần bán ghi nhận sau lần định giá đó và có ngày bán ≤ $day.
     * Không có định giá: số lượng hiện tại + các lần bán sau $day.
     */
    public static function quantityAt(Asset $asset, string $day): float
    {
        $sales = $asset->sales->where('status', 'confirmed');
        $v = $asset->valuations->filter(fn ($v) => $v->valuation_date->toDateString() <= $day)
            ->sortBy(fn ($v) => $v->valuation_date->toDateString().sprintf('%010d', $v->id))->last();

        if (! $v) {
            return (float) $asset->quantity + (float) $sales->filter(fn ($s) => $s->sale_date->toDateString() > $day)->sum('quantity');
        }

        $sold = $sales->filter(fn ($s) => $s->sale_date->toDateString() <= $day && $s->created_at->greaterThanOrEqualTo($v->created_at))
            ->sum('quantity');

        return max(0, (float) $v->quantity - (float) $sold);
    }
}
