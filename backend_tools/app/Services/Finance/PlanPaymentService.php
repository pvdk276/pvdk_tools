<?php

namespace App\Services\Finance;

use App\Models\Finance\Budget;
use App\Models\Finance\Family;
use App\Models\Finance\RemainingItem;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

/**
 * Mục 18.1 – checkbox "Đã thanh toán" trên dòng kế hoạch theo danh mục.
 *
 * Thực tế của dòng kế hoạch không tự phản ánh vào Còn lại. Khi người dùng tích "Đã thanh toán"
 * và xác nhận: số tiền còn phải trả của dòng về 0 và số tiền được trừ vào "Còn lại – Thực tế"
 * (mục còn lại chính) từ tháng đó; Còn lại lũy kế sang các tháng sau (xem RemainingService).
 * Bỏ tích → không trừ nữa. Không tạo giao dịch, không đụng số dư tài khoản.
 */
class PlanPaymentService
{
    public function pay(Family $family, int $year, int $month, int $categoryId, ?float $amount = null): Budget
    {
        $this->assertCategory($family, $categoryId);
        $period = $family->period($year, $month);

        return DB::transaction(function () use ($family, $period, $categoryId, $amount) {
            $budget = $family->budgets()->firstOrCreate(
                ['finance_period_id' => $period->id, 'category_id' => $categoryId],
                ['planned_amount' => 0],
            );
            if ($budget->paid_at) {
                throw ValidationException::withMessages(['category_id' => 'Khoản này đã được đánh dấu thanh toán.']);
            }
            $amount = round($amount ?? (float) $budget->planned_amount, 2);
            if ($amount < 0) {
                throw ValidationException::withMessages(['amount' => 'Số tiền không hợp lệ.']);
            }

            $item = $this->mainRemainingItem($family);
            $budget->update(['paid_at' => now(), 'paid_amount' => $amount, 'paid_remaining_item_id' => $item->id]);

            return $budget->fresh();
        });
    }

    public function unpay(Family $family, int $year, int $month, int $categoryId): void
    {
        $period = $family->period($year, $month);
        $budget = $family->budgets()->where('finance_period_id', $period->id)->where('category_id', $categoryId)->first();
        if (! $budget?->paid_at) {
            return;
        }

        $budget->update(['paid_at' => null, 'paid_amount' => null, 'paid_remaining_item_id' => null]);
    }

    /** Mục còn lại chính: mục hiển thị đầu tiên; tạo "Tiền còn lại" nếu gia đình chưa có mục nào. */
    public function mainRemainingItem(Family $family): RemainingItem
    {
        return $family->remainingItems()->where('is_hidden', false)->orderBy('sort_order')->orderBy('id')->first()
            ?? $family->remainingItems()->create(['name' => 'Tiền còn lại', 'sort_order' => 0]);
    }

    private function assertCategory(Family $family, int $categoryId): void
    {
        if (! $family->categories()->whereKey($categoryId)->exists()) {
            throw ValidationException::withMessages(['category_id' => 'Danh mục không hợp lệ.']);
        }
    }
}
