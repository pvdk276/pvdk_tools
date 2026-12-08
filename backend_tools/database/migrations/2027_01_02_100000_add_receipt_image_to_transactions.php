<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Ảnh hóa đơn / ảnh chụp màn hình chuyển khoản đính kèm giao dịch (lưu trên đĩa riêng tư).
 * Ảnh chỉ giữ tạm: lệnh finance:prune-receipts xóa ảnh đã lưu quá 30 ngày.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('transactions', function (Blueprint $t) {
            $t->string('receipt_path')->nullable()->after('details');
            $t->timestamp('receipt_uploaded_at')->nullable()->index()->after('receipt_path');
        });
    }

    public function down(): void
    {
        Schema::table('transactions', function (Blueprint $t) {
            $t->dropIndex(['receipt_uploaded_at']);
            $t->dropColumn(['receipt_path', 'receipt_uploaded_at']);
        });
    }
};
