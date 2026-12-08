<?php

use Illuminate\Foundation\Inspiring;
use App\Services\Finance\ReceiptImageService;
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
