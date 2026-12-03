<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // Bán tài sản (bán một phần hoặc toàn bộ), có ngày bán và giá bán.
        Schema::create('asset_sales', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->foreignId('asset_id')->constrained();
            $table->date('sale_date');
            $table->decimal('quantity', 20, 6);
            $table->money('unit_price');
            $table->money('total_amount'); // số tiền thu về
            $table->money('cost_basis'); // giá vốn = số lượng × đơn giá gốc
            $table->money('profit'); // lãi/lỗ đã thực hiện
            $table->foreignId('financial_account_id')->nullable()->constrained(); // tài khoản nhận tiền (nếu ghi nhận)
            $table->string('status', 20)->default('confirmed'); // confirmed | cancelled
            $table->timestamp('cancelled_at')->nullable();
            $table->text('note')->nullable();
            $table->timestamps();
            $table->index(['asset_id', 'sale_date']);
        });

        // Ngày bán hết (tài sản không còn nắm giữ từ ngày này).
        Schema::table('assets', function (Blueprint $table) {
            $table->date('sold_at')->nullable()->after('status');
        });
        // Tài sản đã đánh dấu bán trước đây (không có ngày bán) → lấy ngày cập nhật cuối.
        DB::table('assets')->where('status', 'sold')->update(['sold_at' => DB::raw('DATE(updated_at)')]);
    }

    public function down(): void
    {
        Schema::table('assets', fn (Blueprint $t) => $t->dropColumn('sold_at'));
        Schema::dropIfExists('asset_sales');
    }
};
