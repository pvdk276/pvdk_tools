<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    // Đơn giá tài sản nhập số bất kỳ (ngoại tệ, cổ phiếu, crypto...): cho phép 6 chữ số thập phân.
    public function up(): void
    {
        Schema::table('assets', function (Blueprint $t) {
            $t->decimal('original_unit_price', 24, 6)->change();
            $t->decimal('current_unit_price', 24, 6)->change();
        });
        Schema::table('asset_valuations', fn (Blueprint $t) => $t->decimal('unit_price', 24, 6)->change());
        Schema::table('asset_sales', fn (Blueprint $t) => $t->decimal('unit_price', 24, 6)->change());
    }

    public function down(): void
    {
        Schema::table('assets', function (Blueprint $t) {
            $t->decimal('original_unit_price', 18, 2)->change();
            $t->decimal('current_unit_price', 18, 2)->change();
        });
        Schema::table('asset_valuations', fn (Blueprint $t) => $t->decimal('unit_price', 18, 2)->change());
        Schema::table('asset_sales', fn (Blueprint $t) => $t->decimal('unit_price', 18, 2)->change());
    }
};
