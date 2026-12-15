<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /** Khung giờ biển tự thêm có hiệu lực, vd "06:00-21:00" (null = cả ngày). */
    public function up(): void
    {
        Schema::table('navigation_signs', function (Blueprint $t) {
            $t->string('hours', 32)->nullable()->after('radius');
        });
    }

    public function down(): void
    {
        Schema::table('navigation_signs', function (Blueprint $t) {
            $t->dropColumn('hours');
        });
    }
};
