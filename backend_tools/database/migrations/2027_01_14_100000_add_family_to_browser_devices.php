<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Chủ TV cho cả gia đình (hộ dùng chung với app Finance) điều khiển TV. */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('browser_devices', function (Blueprint $t) {
            $t->foreignId('family_id')->nullable()->constrained()->nullOnDelete();
            // Người khác chủ TV đã nhận khóa hiện tại: ai trong số này mất quyền thì TV phải đổi khóa.
            $t->json('shared_with')->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('browser_devices', function (Blueprint $t) {
            $t->dropConstrainedForeignId('family_id');
            $t->dropColumn('shared_with');
        });
    }
};
