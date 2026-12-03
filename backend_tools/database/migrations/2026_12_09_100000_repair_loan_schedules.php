<?php

use App\Models\Finance\Liability;
use App\Models\User;
use App\Services\Finance\LoanService;
use Carbon\CarbonImmutable;
use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\Auth;

return new class extends Migration
{
    /**
     * Sửa dữ liệu khoản vay: ngày trả hàng tháng phải theo ngày trả kỳ đầu (trước đây có thể bị lưu theo ngày tạo),
     * lịch đánh số kỳ từ kỳ đầu của hợp đồng. Chỉ tạo lại lịch cho khoản vay chưa ghi nhận thanh toán nào trên app.
     */
    public function up(): void
    {
        foreach (Liability::where('repayment_method', '!=', 'custom')->get() as $loan) {
            if (! $loan->first_payment_date || $loan->payments()->where('status', 'confirmed')->exists()) {
                continue;
            }
            $first = CarbonImmutable::parse($loan->first_payment_date);
            $oldDay = (int) $loan->payment_day;
            $loan->payment_day = $first->day;
            // Ngày đáo hạn bị điền tự động theo lịch sai (rơi vào ngày trả cũ) → đặt lại theo ngày trả đúng.
            if ($loan->maturity_date && $oldDay !== $first->day && $loan->maturity_date->day === $oldDay) {
                $m = $first->startOfMonth()->addMonths($loan->term_periods - 1);
                $loan->maturity_date = $m->day(min($first->day, $m->daysInMonth))->toDateString();
            }
            $loan->saveQuietly();
            if ($user = User::find($loan->user_id)) {
                Auth::setUser($user);
            }
            app(LoanService::class)->rebuild($loan->fresh(), 'Sửa dữ liệu: đánh số kỳ theo ngày trả kỳ đầu');
        }
    }

    public function down(): void
    {
        // Không hoàn tác: các phiên bản lịch cũ vẫn được lưu (superseded).
    }
};
