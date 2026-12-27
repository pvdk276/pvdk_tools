<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Ảnh nền riêng cho từng space, và thêm bản ngang bên cạnh bản dọc (giá trị là tên tệp, xem HasBackground).
 * Thư mục yêu thích: xóa space thì yêu thích của nó về space Chung, trong thư mục mang tên space.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('browser_settings', fn (Blueprint $t) => $t->string('background_wide', 32)->nullable()->after('background'));
        Schema::table('browser_spaces', function (Blueprint $t) {
            $t->string('background', 32)->nullable()->after('color');
            $t->string('background_wide', 32)->nullable()->after('background');
        });
        Schema::table('browser_bookmarks', fn (Blueprint $t) => $t->string('folder', 40)->default('')->after('space'));
    }

    public function down(): void
    {
        Schema::table('browser_bookmarks', fn (Blueprint $t) => $t->dropColumn('folder'));
        Schema::table('browser_spaces', fn (Blueprint $t) => $t->dropColumn(['background', 'background_wide']));
        Schema::table('browser_settings', fn (Blueprint $t) => $t->dropColumn('background_wide'));
    }
};
