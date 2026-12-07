<?php

namespace App\Services\Finance;

use App\Models\Finance\Asset;
use App\Models\Finance\AssetHolding;
use App\Models\Finance\AssetTrade;
use App\Models\Finance\AssetValuation;
use App\Models\Finance\FinancialAccount;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

/**
 * Tài khoản chứng khoán (tài sản loại cổ phiếu) gồm 2 phần:
 *  - Tiền mặt: tiền nạp vào (gửi tích lũy, nạp tiền) mặc định vào đây; mua trừ tiền mặt, bán/cổ tức cộng tiền mặt.
 *  - Cổ phiếu: nhiều mã, mỗi mã có số lượng, giá vốn bình quân, giá hiện tại.
 * Giá trị tài sản = tiền mặt + Σ số lượng × giá hiện tại; giá vốn = tiền mặt + Σ số lượng × giá vốn.
 * Mỗi thay đổi ghi một lần định giá để tích lũy các tháng tính đúng.
 */
class StockPortfolioService
{
    public function __construct(private LedgerService $ledger) {}

    public function assertPortfolio(Asset $asset): void
    {
        if (! $asset->isPortfolio()) {
            throw ValidationException::withMessages(['asset' => 'Chỉ áp dụng cho tài sản cổ phiếu.']);
        }
    }

    /** Tổng hợp tiền mặt + các mã lên tài sản và ghi một lần định giá. */
    public function sync(Asset $asset, string $date, ?string $note = null): AssetValuation
    {
        $holdings = $asset->holdings()->get();
        $cash = (float) $asset->cash_balance;
        $cost = round($cash + $holdings->sum('cost_value'), 2);
        $value = round($cash + $holdings->sum('market_value'), 2);
        $asset->update([
            'quantity' => 1,
            'original_unit_price' => $cost,
            'current_unit_price' => $value,
            'status' => 'holding',
            'sold_at' => null,
        ]);

        return $asset->valuations()->create([
            'valuation_date' => $date,
            'quantity' => 1,
            'unit_price' => $value,
            'total_value' => $value,
            'note' => $note,
        ]);
    }

    /** Cộng/trừ tiền mặt; không cho âm. */
    public function moveCash(Asset $asset, float $delta, string $failMessage = 'Tiền mặt không đủ'): void
    {
        $cash = round((float) $asset->cash_balance + $delta, 2);
        if ($cash < 0) {
            throw ValidationException::withMessages(['cash' => $failMessage.' (tiền mặt còn '.$this->vnd((float) $asset->cash_balance).').']);
        }
        $asset->update(['cash_balance' => $cash]);
    }

    /** Mua (hoặc thêm mã đang có khi $data['use_cash'] = false). */
    public function buy(Asset $asset, array $data): AssetTrade
    {
        $this->assertPortfolio($asset);
        $symbol = $this->symbol($data['symbol']);
        $qty = round((float) $data['quantity'], 6);
        $price = (float) $data['price'];
        $fee = round((float) ($data['fee'] ?? 0), 2);
        $useCash = (bool) ($data['use_cash'] ?? true);
        $date = $this->day($data['trade_date'] ?? null);

        return DB::transaction(function () use ($asset, $symbol, $qty, $price, $fee, $useCash, $date, $data) {
            $h = $asset->holdings()->firstOrCreate(['symbol' => $symbol], ['family_id' => $asset->family_id]);
            $cost = round($qty * $price + $fee, 2);
            if ($useCash) {
                $this->moveCash($asset, -$cost, 'Tiền mặt không đủ để mua. Nạp tiền trước hoặc bỏ chọn "Trừ tiền mặt"');
            }
            $before = (float) $h->avg_price;
            $newQty = round((float) $h->quantity + $qty, 6);
            $h->update([
                'quantity' => $newQty,
                'avg_price' => $newQty > 0 ? round(((float) $h->quantity * $before + $cost) / $newQty, 6) : 0,
                'current_price' => $price,
            ]);
            $trade = AssetTrade::create([
                'family_id' => $asset->family_id,
                'asset_id' => $asset->id,
                'asset_holding_id' => $h->id,
                'type' => 'buy',
                'trade_date' => $date,
                'quantity' => $qty,
                'price' => $price,
                'fee' => $fee,
                'cash_change' => $useCash ? -$cost : 0,
                'avg_price_before' => $before,
                'note' => $data['note'] ?? ($useCash ? null : 'Thêm mã đang có (không trừ tiền mặt)'),
            ]);
            $this->sync($asset, $date, ($useCash ? 'Mua ' : 'Thêm ').$symbol);

            return $trade;
        });
    }

    /** Bán một phần/toàn bộ một mã: tiền về tiền mặt; lãi/lỗ = tiền thu − giá vốn bình quân. */
    public function sell(Asset $asset, AssetHolding $h, array $data): AssetTrade
    {
        $this->assertPortfolio($asset);
        $qty = round((float) $data['quantity'], 6);
        if ($qty <= 0 || $qty > (float) $h->quantity + 1e-9) {
            throw ValidationException::withMessages(['quantity' => 'Số lượng bán phải lớn hơn 0 và không vượt quá '.$this->qty((float) $h->quantity).'.']);
        }
        $price = (float) $data['price'];
        $fee = round((float) ($data['fee'] ?? 0), 2);
        $date = $this->day($data['trade_date'] ?? null);

        return DB::transaction(function () use ($asset, $h, $qty, $price, $fee, $date, $data) {
            $proceeds = round($qty * $price - $fee, 2);
            $profit = round($proceeds - $qty * (float) $h->avg_price, 2);
            $h->update(['quantity' => round((float) $h->quantity - $qty, 6), 'current_price' => $price]);
            $this->moveCash($asset, $proceeds);
            $trade = AssetTrade::create([
                'family_id' => $asset->family_id,
                'asset_id' => $asset->id,
                'asset_holding_id' => $h->id,
                'type' => 'sell',
                'trade_date' => $date,
                'quantity' => $qty,
                'price' => $price,
                'fee' => $fee,
                'cash_change' => $proceeds,
                'profit' => $profit,
                'note' => $data['note'] ?? null,
            ]);
            $this->sync($asset, $date, 'Bán '.$h->symbol);

            return $trade;
        });
    }

    /** Rút tiền mặt về tài khoản thanh toán. */
    public function withdraw(Asset $asset, array $data): AssetTrade
    {
        $this->assertPortfolio($asset);
        $account = FinancialAccount::where('family_id', $asset->family_id)->find($data['financial_account_id']);
        if (! $account) {
            throw ValidationException::withMessages(['financial_account_id' => 'Tài khoản không hợp lệ.']);
        }
        $amount = round((float) $data['amount'], 2);
        $date = $this->day($data['trade_date'] ?? null);

        return DB::transaction(function () use ($asset, $account, $amount, $date, $data) {
            $this->moveCash($asset, -$amount);
            $trade = AssetTrade::create([
                'family_id' => $asset->family_id,
                'asset_id' => $asset->id,
                'type' => 'withdraw',
                'trade_date' => $date,
                'cash_change' => -$amount,
                'financial_account_id' => $account->id,
                'note' => $data['note'] ?? null,
            ]);
            // Tiền rút về tài khoản: ghi khoản thu trong lịch sử (tài khoản tăng qua khoản thu này).
            app(TransactionService::class)->recordAssetIncome($asset->family, $account, $amount, $date,
                'Rút tiền từ '.$asset->name, ['asset_trade_id' => $trade->id]);
            $this->sync($asset, $date, 'Rút tiền');

            return $trade;
        });
    }

    /** Cổ tức tiền mặt: cộng tiền mặt, tính là lãi đã chốt. */
    public function dividend(Asset $asset, array $data): AssetTrade
    {
        $this->assertPortfolio($asset);
        $h = ! empty($data['asset_holding_id']) ? $asset->holdings()->findOrFail($data['asset_holding_id']) : null;
        $amount = round((float) $data['amount'], 2);
        $date = $this->day($data['trade_date'] ?? null);

        return DB::transaction(function () use ($asset, $h, $amount, $date, $data) {
            $this->moveCash($asset, $amount);
            $trade = AssetTrade::create([
                'family_id' => $asset->family_id,
                'asset_id' => $asset->id,
                'asset_holding_id' => $h?->id,
                'type' => 'dividend',
                'trade_date' => $date,
                'cash_change' => $amount,
                'profit' => $amount,
                'note' => $data['note'] ?? null,
            ]);
            $this->sync($asset, $date, 'Cổ tức'.($h ? ' '.$h->symbol : ''));

            return $trade;
        });
    }

    /** Hoàn tác giao dịch. Mua/bán chỉ hoàn tác được giao dịch mới nhất của mã đó. */
    public function cancel(AssetTrade $trade): void
    {
        if ($trade->status === 'cancelled') {
            return;
        }
        $asset = $trade->asset;
        DB::transaction(function () use ($trade, $asset) {
            $h = $trade->holding;
            if ($h && in_array($trade->type, ['buy', 'sell'])) {
                $later = AssetTrade::where('asset_holding_id', $h->id)->where('status', 'confirmed')
                    ->whereIn('type', ['buy', 'sell'])->where('id', '>', $trade->id)->exists();
                if ($later) {
                    throw ValidationException::withMessages(['trade' => 'Hãy hoàn tác các giao dịch sau của mã '.$h->symbol.' trước.']);
                }
                if ($trade->type === 'buy') {
                    $qty = round((float) $h->quantity - (float) $trade->quantity, 6);
                    if ($qty < -1e-9) {
                        throw ValidationException::withMessages(['trade' => 'Số lượng '.$h->symbol.' không đủ để hoàn tác.']);
                    }
                    $h->update(['quantity' => max(0, $qty), 'avg_price' => $qty > 0 ? $trade->avg_price_before : 0]);
                } else {
                    $h->update(['quantity' => round((float) $h->quantity + (float) $trade->quantity, 6)]);
                }
            }
            $this->moveCash($asset, -(float) $trade->cash_change, 'Tiền mặt không đủ để hoàn tác');
            app(TransactionService::class)->cancelAssetIncome('asset_trade_id', $trade->id);
            $this->ledger->voidFor($trade); // lần rút cũ ghi thẳng vào tài khoản
            $trade->update(['status' => 'cancelled', 'cancelled_at' => now()]);
            $this->sync($asset, now()->toDateString(), 'Hoàn tác '.$this->typeLabel($trade->type).($h ? ' '.$h->symbol : ''));
        });
    }

    /** Sửa trực tiếp một mã (mã, số lượng, giá vốn, giá hiện tại). */
    public function updateHolding(AssetHolding $h, array $data): void
    {
        DB::transaction(function () use ($h, $data) {
            if (isset($data['symbol'])) {
                $data['symbol'] = $this->symbol($data['symbol']);
                if ($h->asset->holdings()->where('symbol', $data['symbol'])->whereKeyNot($h->id)->exists()) {
                    throw ValidationException::withMessages(['symbol' => 'Mã '.$data['symbol'].' đã có.']);
                }
            }
            $h->update($data);
            $this->sync($h->asset, now()->toDateString(), 'Sửa mã '.$h->symbol);
        });
    }

    public function deleteHolding(AssetHolding $h): void
    {
        if (AssetTrade::where('asset_holding_id', $h->id)->where('status', 'confirmed')->exists()) {
            throw ValidationException::withMessages(['holding' => 'Mã '.$h->symbol.' còn giao dịch. Hoàn tác các giao dịch trước khi xoá.']);
        }
        DB::transaction(function () use ($h) {
            AssetTrade::where('asset_holding_id', $h->id)->update(['asset_holding_id' => null]);
            $asset = $h->asset;
            $symbol = $h->symbol;
            $h->delete();
            $this->sync($asset, now()->toDateString(), 'Xoá mã '.$symbol);
        });
    }

    /** Cập nhật giá hiện tại nhiều mã cùng lúc. */
    public function updatePrices(Asset $asset, array $prices, string $date): void
    {
        $this->assertPortfolio($asset);
        DB::transaction(function () use ($asset, $prices, $date) {
            foreach ($prices as $p) {
                $asset->holdings()->whereKey($p['id'])->first()?->update(['current_price' => $p['current_price']]);
            }
            $this->sync($asset, $date, 'Cập nhật giá cổ phiếu');
        });
    }

    /** Điều chỉnh số dư tiền mặt cho khớp với công ty chứng khoán (không qua tài khoản thanh toán). */
    public function setCash(Asset $asset, float $amount, string $date): void
    {
        $this->assertPortfolio($asset);
        DB::transaction(function () use ($asset, $amount, $date) {
            $asset->update(['cash_balance' => round($amount, 2)]);
            $this->sync($asset, $date, 'Điều chỉnh tiền mặt');
        });
    }

    private function symbol(string $s): string
    {
        $s = mb_strtoupper(trim($s));
        if ($s === '') {
            throw ValidationException::withMessages(['symbol' => 'Nhập mã cổ phiếu.']);
        }

        return $s;
    }

    private function day(?string $d): string
    {
        return $d ? CarbonImmutable::parse($d)->toDateString() : now()->toDateString();
    }

    private function typeLabel(string $type): string
    {
        return ['buy' => 'mua', 'sell' => 'bán', 'withdraw' => 'rút tiền', 'dividend' => 'cổ tức'][$type] ?? $type;
    }

    private function vnd(float $v): string
    {
        return number_format($v, 0, ',', '.');
    }

    private function qty(float $v): string
    {
        return rtrim(rtrim(number_format($v, 6, '.', ''), '0'), '.');
    }
}
