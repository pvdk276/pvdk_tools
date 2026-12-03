<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Tài sản cổ phiếu = tài khoản chứng khoán gồm 2 phần: tiền mặt + nhiều mã cổ phiếu.
 * Giá trị tài sản (quantity = 1, đơn giá = tổng) luôn = tiền mặt + Σ số lượng × giá hiện tại.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('assets', function (Blueprint $t) {
            $t->money('cash_balance')->default(0)->after('current_unit_price');
        });

        Schema::create('asset_holdings', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->foreignId('asset_id')->constrained();
            $table->string('symbol', 20);
            $table->decimal('quantity', 20, 6)->default(0);
            $table->decimal('avg_price', 24, 6)->default(0); // giá vốn bình quân (gồm phí mua)
            $table->decimal('current_price', 24, 6)->default(0);
            $table->text('note')->nullable();
            $table->timestamps();
            $table->unique(['asset_id', 'symbol']);
        });

        // Lịch sử giao dịch trong tài khoản chứng khoán (nạp tiền ghi ở asset_contributions).
        Schema::create('asset_trades', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->foreignId('asset_id')->constrained();
            $table->foreignId('asset_holding_id')->nullable()->constrained();
            $table->string('type', 20); // buy | sell | withdraw | dividend
            $table->date('trade_date');
            $table->decimal('quantity', 20, 6)->nullable();
            $table->decimal('price', 24, 6)->nullable();
            $table->money('fee')->default(0);
            $table->money('cash_change'); // tiền mặt tăng (+) / giảm (−)
            $table->money('profit')->nullable(); // lãi/lỗ đã chốt (bán, cổ tức)
            $table->decimal('avg_price_before', 24, 6)->nullable(); // để hoàn tác lần mua
            $table->foreignId('financial_account_id')->nullable()->constrained();
            $table->string('status', 20)->default('confirmed'); // confirmed | cancelled
            $table->timestamp('cancelled_at')->nullable();
            $table->text('note')->nullable();
            $table->timestamps();
            $table->index(['asset_id', 'trade_date']);
        });

        // Tài sản cổ phiếu cũ: chuyển số lượng × giá thành một mã cổ phiếu; tiền mặt = 0.
        foreach (DB::table('assets')->where('asset_type', 'stock')->whereNull('deleted_at')->get() as $a) {
            $qty = (float) $a->quantity;
            if ($qty > 0) {
                $symbol = mb_strtoupper(mb_substr(trim((string) ($a->unit && ! in_array(mb_strtolower($a->unit), ['cp', 'cổ phiếu', 'co phieu']) ? $a->unit : $a->name)), 0, 20));
                DB::table('asset_holdings')->insert([
                    'app_id' => $a->app_id, 'user_id' => $a->user_id,
                    'family_id' => $a->family_id, 'asset_id' => $a->id,
                    'symbol' => $symbol ?: 'CP',
                    'quantity' => $qty,
                    'avg_price' => $a->original_unit_price,
                    'current_price' => $a->current_unit_price,
                    'created_at' => now(), 'updated_at' => now(),
                ]);
            }
            DB::table('assets')->where('id', $a->id)->update([
                'quantity' => 1,
                'unit' => null,
                'original_unit_price' => round($qty * (float) $a->original_unit_price, 2),
                'current_unit_price' => round($qty * (float) $a->current_unit_price, 2),
            ]);
        }
    }

    public function down(): void
    {
        Schema::dropIfExists('asset_trades');
        Schema::dropIfExists('asset_holdings');
        Schema::table('assets', fn (Blueprint $t) => $t->dropColumn('cash_balance'));
    }
};
