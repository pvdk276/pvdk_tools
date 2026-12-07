<?php

use App\Models\Finance\AssetSale;
use App\Models\Finance\AssetTrade;
use App\Models\Finance\Transaction;
use App\Services\Finance\TransactionService;
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Bán tài sản / rút tiền từ tích lũy về tài khoản: ghi một khoản thu trong lịch sử giao dịch,
 * gắn với lần bán (asset_sale_id) hoặc lần rút (asset_trade_id).
 * Bổ sung khoản thu cho các lần bán/rút đã có: bút toán tài khoản cũ chuyển sang thuộc khoản thu mới.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('transactions', function (Blueprint $table) {
            $table->foreignId('asset_sale_id')->nullable()->after('plan_item_id')->constrained('asset_sales');
            $table->foreignId('asset_trade_id')->nullable()->after('asset_sale_id')->constrained('asset_trades');
        });

        $categories = [];
        $category = function (object $row) use (&$categories): int {
            return $categories[$row->family_id] ??= (DB::table('categories')->where('family_id', $row->family_id)
                ->where('type', 'income')->where('name', TransactionService::ASSET_INCOME_CATEGORY)->value('id')
                ?? DB::table('categories')->insertGetId([
                    'app_id' => $row->app_id, 'user_id' => $row->user_id, 'family_id' => $row->family_id,
                    'type' => 'income', 'name' => TransactionService::ASSET_INCOME_CATEGORY,
                    'icon' => 'savings', 'sort_order' => 910, 'created_at' => now(), 'updated_at' => now(),
                ]));
        };

        $backfill = function (string $sourceClass, string $column, $rows, callable $date, callable $label) use ($category) {
            $morph = (new $sourceClass)->getMorphClass();
            foreach ($rows as $row) {
                $entry = DB::table('account_entries')->where('source_type', $morph)->where('source_id', $row->id)
                    ->whereNull('voided_at')->first();
                if (! $entry) {
                    continue;
                }
                $day = $date($row);
                $txId = DB::table('transactions')->insertGetId([
                    'app_id' => $row->app_id, 'user_id' => $row->user_id, 'family_id' => $row->family_id,
                    'kind' => 'income', 'category_id' => $category($row), 'transaction_date' => $day, 'report_date' => $day,
                    'description' => $label($row), 'amount' => $entry->amount, 'currency' => 'VND', 'payment_method' => 'bank',
                    'financial_account_id' => $entry->financial_account_id, 'performed_by' => $row->user_id,
                    'status' => 'confirmed', 'confirmed_at' => $row->created_at, $column => $row->id,
                    'created_at' => $row->created_at, 'updated_at' => now(),
                ]);
                DB::table('account_entries')->where('id', $entry->id)->update([
                    'source_type' => (new Transaction)->getMorphClass(), 'source_id' => $txId, 'flow_type' => 'income',
                ]);
            }
        };

        $names = fn ($assetId) => DB::table('assets')->where('id', $assetId)->value('name');
        $backfill(AssetSale::class, 'asset_sale_id',
            DB::table('asset_sales')->where('status', 'confirmed')->whereNotNull('financial_account_id')->orderBy('id')->get(),
            fn ($r) => substr((string) $r->sale_date, 0, 10), fn ($r) => 'Bán '.$names($r->asset_id));
        $backfill(AssetTrade::class, 'asset_trade_id',
            DB::table('asset_trades')->where('status', 'confirmed')->where('type', 'withdraw')->orderBy('id')->get(),
            fn ($r) => substr((string) $r->trade_date, 0, 10), fn ($r) => 'Rút tiền từ '.$names($r->asset_id));
    }

    public function down(): void
    {
        Schema::table('transactions', function (Blueprint $table) {
            $table->dropConstrainedForeignId('asset_trade_id');
            $table->dropConstrainedForeignId('asset_sale_id');
        });
    }
};
