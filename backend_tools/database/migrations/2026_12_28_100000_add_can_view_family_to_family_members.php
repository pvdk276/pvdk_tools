<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Chủ hộ cho phép thành viên (role = member) xem toàn bộ gia đình hay chỉ dữ liệu của mình.
 * Mặc định true (giữ hành vi cũ). Chủ hộ / quản trị luôn xem được toàn bộ.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('family_members', function (Blueprint $t) {
            $t->boolean('can_view_family')->default(true);
        });
    }

    public function down(): void
    {
        Schema::table('family_members', fn (Blueprint $t) => $t->dropColumn('can_view_family'));
    }
};
