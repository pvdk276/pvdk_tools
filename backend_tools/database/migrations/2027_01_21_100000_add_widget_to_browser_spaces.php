<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Widget ở trang bắt đầu của từng space, xem BrowserSpace::WIDGET; null = theo space Chung (lưu trong browser_settings). */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('browser_spaces', fn (Blueprint $t) => $t->string('widget', 2048)->nullable()->after('color'));
    }

    public function down(): void
    {
        Schema::table('browser_spaces', fn (Blueprint $t) => $t->dropColumn('widget'));
    }
};
