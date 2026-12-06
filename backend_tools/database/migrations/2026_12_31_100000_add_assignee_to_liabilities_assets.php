<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Thành viên phụ trách khoản vay / tài sản tích lũy (dùng để lọc theo thành viên).
 * null = của chung gia đình. Dữ liệu cũ: gán cho người tạo.
 */
return new class extends Migration
{
    public function up(): void
    {
        foreach (['liabilities', 'assets'] as $table) {
            Schema::table($table, function (Blueprint $t) {
                $t->foreignId('assignee_id')->nullable()->constrained('users')->nullOnDelete();
            });
            DB::table($table)->whereNull('assignee_id')->update(['assignee_id' => DB::raw('user_id')]);
        }
    }

    public function down(): void
    {
        foreach (['liabilities', 'assets'] as $table) {
            Schema::table($table, fn (Blueprint $t) => $t->dropConstrainedForeignId('assignee_id'));
        }
    }
};
