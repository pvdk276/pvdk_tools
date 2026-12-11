<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

/** Đăng ký tool app_navigation (route middleware `app:navigation`). */
return new class extends Migration
{
    public function up(): void
    {
        DB::table('apps')->updateOrInsert(['code' => 'navigation'], [
            'name' => 'Dẫn Đường',
            'description' => 'Tìm cây xăng, bãi đỗ xe, nhà hàng, cửa hàng quanh đây và chỉ đường',
            'is_active' => true,
            'created_at' => now(),
            'updated_at' => now(),
        ]);
    }

    public function down(): void
    {
        DB::table('apps')->where('code', 'navigation')->delete();
    }
};
