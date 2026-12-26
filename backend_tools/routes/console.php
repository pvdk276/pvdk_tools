<?php

use App\Http\Controllers\Browser\ChatController;
use App\Http\Controllers\Browser\ShareRelayController;
use App\Models\Finance\Family;
use App\Services\Finance\AiHabitService;
use App\Services\Finance\ReceiptImageService;
use App\Services\Navigation\RoadRegionService;
use App\Services\Vietlott\JackpotService;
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

// Vietlott: theo dõi giá trị Jackpot (đọc trang kết quả vietlott.vn). --backfill=N nạp N kỳ gần nhất (chạy một lần).
Artisan::command('vietlott:jackpots {--backfill=0 : Số kỳ cũ cần nạp cho mỗi loại hình}', function (JackpotService $jackpots) {
    foreach (array_keys(JackpotService::PAGES) as $game) {
        $n = (int) $this->option('backfill');
        if ($n > 0) {
            $this->info("$game: nạp thêm ".$jackpots->backfill($game, $n, fn (string $m) => $this->line($m)).' kỳ.');
        } else {
            $j = $jackpots->fetchAndStore($game);
            $this->info($j ? "$game #{$j->draw_id}: ".number_format($j->jackpot).'đ' : "$game: không tải được.");
        }
    }
})->purpose('Cập nhật giá trị Jackpot Vietlott từ trang kết quả');

// Sau các giờ quay (13h, 18h, 21h) kết quả mới lên trang; chạy mỗi giờ là đủ.
Schedule::command('vietlott:jackpots')->hourlyAt(40)->withoutOverlapping();

// KP Browser: xóa khúc tệp chuyển tiếp còn sót của lượt gửi dở dang.
Artisan::command('browser:prune-relay', function () {
    $this->info('Đã dọn '.ShareRelayController::prune().' lượt gửi tệp dở dang.');
})->purpose('Dọn tệp chuyển tiếp dở dang của KP Browser');

Schedule::command('browser:prune-relay')->everyTenMinutes()->withoutOverlapping();

// KP Browser: tin nhắn và tệp đính kèm chỉ giữ 6 tháng.
Artisan::command('browser:prune-chat', function () {
    $this->info('Đã xóa '.ChatController::prune().' tin nhắn quá '.ChatController::KEEP_MONTHS.' tháng.');
})->purpose('Xóa tin nhắn KP Browser quá 6 tháng');

Schedule::command('browser:prune-chat')->dailyAt('03:15')->withoutOverlapping();
