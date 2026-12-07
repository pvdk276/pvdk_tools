<?php

namespace App\Http\Controllers\Finance;

use App\Http\Controllers\Controller;
use App\Models\Finance\Asset;
use App\Models\Finance\AssetContribution;
use App\Models\Finance\AssetHolding;
use App\Models\Finance\AssetTrade;
use App\Models\Finance\Family;
use App\Services\Finance\RecurringExpenseService;
use App\Services\Finance\StockPortfolioService;
use Illuminate\Http\Request;
use Illuminate\Validation\ValidationException;

/** Tài khoản chứng khoán: tiền mặt + nhiều mã cổ phiếu. Mọi thao tác trả về chi tiết tài sản. */
class StockPortfolioController extends Controller
{
    public function __construct(private StockPortfolioService $service) {}

    /** Nạp tiền từ tài khoản thanh toán → tiền mặt (tính là gửi thêm tích lũy). */
    public function deposit(Request $request, Family $family, Asset $asset, RecurringExpenseService $recurring)
    {
        $this->service->assertPortfolio($asset);
        $data = $request->validate([
            'financial_account_id' => 'required|integer',
            'amount' => 'required|numeric|gt:0',
            'trade_date' => 'required|date',
            'note' => 'nullable|string|max:500',
        ]);
        $recurring->contribute($asset, (int) $data['financial_account_id'], (float) $data['amount'], $data['trade_date'], [], $data['note'] ?? 'Nạp tiền');

        return $this->detail($asset) + ['warnings' => app(\App\Services\Finance\DuplicateGuard::class)->savingVsExpense(
            $family, $data['trade_date'], (float) $data['amount'], (int) $data['financial_account_id'])];
    }

    public function cancelDeposit(Family $family, Asset $asset, AssetContribution $contribution, RecurringExpenseService $recurring)
    {
        abort_unless($contribution->asset_id === $asset->id, 404);
        if ($contribution->recurring_expense_id) {
            throw ValidationException::withMessages(['contribution' => 'Khoản nạp này từ mục tích lũy cố định: bỏ tick ở Kế hoạch để hoàn tác.']);
        }
        if ($contribution->plan_item_id) {
            throw ValidationException::withMessages(['contribution' => 'Khoản này từ kế hoạch tích lũy thêm: bỏ tick ở Kế hoạch để hoàn tác.']);
        }
        $recurring->cancelContribution($contribution);

        return $this->detail($asset);
    }

    public function buy(Request $request, Family $family, Asset $asset)
    {
        $this->service->buy($asset, $request->validate([
            'symbol' => 'required|string|max:20',
            'quantity' => 'required|numeric|gt:0',
            'price' => 'required|numeric|min:0',
            'fee' => 'nullable|numeric|min:0',
            'use_cash' => 'nullable|boolean',
            'trade_date' => 'required|date',
            'note' => 'nullable|string|max:500',
        ]));

        return $this->detail($asset);
    }

    public function sell(Request $request, Family $family, Asset $asset, AssetHolding $holding)
    {
        abort_unless($holding->asset_id === $asset->id, 404);
        $this->service->sell($asset, $holding, $request->validate([
            'quantity' => 'required|numeric|gt:0',
            'price' => 'required|numeric|min:0',
            'fee' => 'nullable|numeric|min:0',
            'trade_date' => 'required|date',
            'note' => 'nullable|string|max:500',
        ]));

        return $this->detail($asset);
    }

    public function withdraw(Request $request, Family $family, Asset $asset)
    {
        $this->service->withdraw($asset, $request->validate([
            'financial_account_id' => 'required|integer',
            'amount' => 'required|numeric|gt:0',
            'trade_date' => 'required|date',
            'note' => 'nullable|string|max:500',
        ]));

        return $this->detail($asset);
    }

    public function dividend(Request $request, Family $family, Asset $asset)
    {
        $this->service->dividend($asset, $request->validate([
            'asset_holding_id' => 'nullable|integer',
            'amount' => 'required|numeric|gt:0',
            'trade_date' => 'required|date',
            'note' => 'nullable|string|max:500',
        ]));

        return $this->detail($asset);
    }

    public function cancelTrade(Family $family, Asset $asset, AssetTrade $trade)
    {
        abort_unless($trade->asset_id === $asset->id, 404);
        $this->service->cancel($trade);

        return $this->detail($asset);
    }

    public function updateHolding(Request $request, Family $family, Asset $asset, AssetHolding $holding)
    {
        abort_unless($holding->asset_id === $asset->id, 404);
        $this->service->updateHolding($holding, $request->validate([
            'symbol' => 'sometimes|string|max:20',
            'quantity' => 'sometimes|numeric|min:0',
            'avg_price' => 'sometimes|numeric|min:0',
            'current_price' => 'sometimes|numeric|min:0',
            'note' => 'nullable|string|max:500',
        ]));

        return $this->detail($asset);
    }

    public function destroyHolding(Family $family, Asset $asset, AssetHolding $holding)
    {
        abort_unless($holding->asset_id === $asset->id, 404);
        $this->service->deleteHolding($holding);

        return $this->detail($asset);
    }

    public function prices(Request $request, Family $family, Asset $asset)
    {
        $data = $request->validate([
            'valuation_date' => 'required|date',
            'prices' => 'required|array|min:1',
            'prices.*.id' => 'required|integer',
            'prices.*.current_price' => 'required|numeric|min:0',
        ]);
        $this->service->updatePrices($asset, $data['prices'], $data['valuation_date']);

        return $this->detail($asset);
    }

    public function setCash(Request $request, Family $family, Asset $asset)
    {
        $data = $request->validate(['cash_balance' => 'required|numeric|min:0', 'valuation_date' => 'required|date']);
        $this->service->setCash($asset, (float) $data['cash_balance'], $data['valuation_date']);

        return $this->detail($asset);
    }

    private function detail(Asset $asset): array
    {
        return app(AssetController::class)->detail($asset->fresh());
    }
}
