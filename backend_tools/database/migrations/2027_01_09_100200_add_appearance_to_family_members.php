<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Giao diện của từng người trong từng hộ (đồng bộ giữa các máy):
 *  - appearance: {theme_color, theme_mode, hero_style, hero_overlay, hero_align_x, hero_align_y, hero_zoom};
 *  - hero_image: ảnh nền thẻ "Còn lại" (JPG base64, đã thu nhỏ trên máy) — tách cột để danh sách hộ không phải tải ảnh.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('family_members', function (Blueprint $t) {
            $t->json('appearance')->nullable();
            $t->longText('hero_image')->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('family_members', fn (Blueprint $t) => $t->dropColumn(['appearance', 'hero_image']));
    }
};
