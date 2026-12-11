<?php

use App\Models\Finance\Family;
use App\Services\Finance\AiHabitService;
use App\Services\Finance\ReceiptImageService;
use App\Services\Navigation\RoadRegionService;
use Illuminate\Foundation\Inspiring;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\Schedule;

Artisan::command('inspire', function () {
    $this->comment(Inspiring::quote());
})->purpose('Display an inspiring quote');

// Ảnh hóa đơn đính kèm giao dịch chỉ giữ 30 ngày. Cần cron: * * * * * php artisan schedule:run
Artisan::command('finance:prune-receipts', function (ReceiptImageService $receipts) {
    $this->info('Đã xóa '.$receipts->prune().' ảnh hóa đơn quá '.ReceiptImageService::KEEP_DAYS.' ngày.');
})->purpose('Xóa ảnh hóa đơn đã lưu quá 30 ngày');

Schedule::command('finance:prune-receipts')->dailyAt('03:30')->withoutOverlapping();

// Thói quen nhập liệu (ai_habits): cập nhật trực tiếp mỗi lần lưu; --rebuild dựng lại từ toàn bộ lịch sử
// (chạy một lần sau khi triển khai), --prune xóa thói quen đã phai (hằng tuần).
Artisan::command('finance:habits {--rebuild : Dựng lại từ lịch sử giao dịch / kế hoạch} {--prune : Xóa thói quen đã phai} {--family= : Chỉ một gia đình}',
    function (AiHabitService $habits) {
        if (! $this->option('rebuild') && ! $this->option('prune')) {
            $this->error('Chọn --rebuild và/hoặc --prune.');

            return 1;
        }
        if ($this->option('rebuild')) {
            Family::query()->when($this->option('family'), fn ($q, $id) => $q->whereKey($id))
                ->each(fn (Family $f) => $this->info("Gia đình {$f->id}: ".$habits->rebuild($f).' thói quen.'));
        }
        if ($this->option('prune')) {
            $this->info('Đã xóa '.$habits->prune().' thói quen đã phai.');
        }

        return 0;
    })->purpose('Dựng lại / dọn bảng thói quen nhập liệu (ai_habits)');

Schedule::command('finance:habits --prune')->weeklyOn(0, '03:45')->withoutOverlapping();

// Dẫn đường: tải dữ liệu đường cho các vùng bản đồ người dùng chọn lưu (chạy nền, làm tiếp lần sau nếu chưa xong).
Artisan::command('nav:road-regions {--budget=50 : Số giây tối đa cho một lượt}', function (RoadRegionService $regions) {
    $n = $regions->process((int) $this->option('budget'), fn (string $m) => $this->line($m));
    $this->info("Đã tải $n khối dữ liệu đường.");
})->purpose('Tải dữ liệu đường (OpenStreetMap) cho các vùng bản đồ đã chọn lưu');

Schedule::command('nav:road-regions')->everyMinute()->withoutOverlapping(15)->runInBackground();
