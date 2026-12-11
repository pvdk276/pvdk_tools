<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Dữ liệu đường (tên, biển tốc độ, dừng đỗ, biển khác, camera) của app_navigation lưu lâu dài theo ô ~2,2 km,
 * để vẫn trả được thông tin khi không gọi được Overpass (OpenStreetMap). Vùng bản đồ người dùng chọn để máy chủ
 * tải sẵn trước (lệnh nav:road-regions chạy qua scheduler). Biển báo người dùng tự thêm / sửa / ẩn (đồng bộ như
 * ghi chú: uid do app sinh, client_updated_at để bản mới hơn thắng, xóa mềm).
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('navigation_road_tiles', function (Blueprint $t) {
            $t->id();
            // Chỉ số ô: floor(lat / 0.02), floor(lng / 0.02) — RoadInfoService::TILE.
            $t->integer('ty');
            $t->integer('tx');
            $t->unsignedInteger('ways')->default(0);
            $t->longText('data'); // JSON {ways, cameras} như GET road/area.
            $t->timestamp('fetched_at');
            $t->timestamps();
            $t->unique(['ty', 'tx']);
        });

        Schema::create('navigation_road_regions', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->string('name', 100);
            $t->decimal('south', 8, 5);
            $t->decimal('west', 8, 5);
            $t->decimal('north', 8, 5);
            $t->decimal('east', 8, 5);
            $t->unsignedInteger('tiles_total');
            $t->unsignedInteger('tiles_done')->default(0);
            $t->unsignedInteger('next_block')->default(0);
            // pending | running | done
            $t->string('status', 16)->default('pending');
            $t->string('error', 255)->nullable();
            // Ô đã tải sau mốc này thì bỏ qua (tạo mới: 7 ngày trước; "Cập nhật lại": lúc bấm).
            $t->timestamp('fresh_after')->nullable();
            $t->timestamp('finished_at')->nullable();
            $t->timestamps();
            $t->index(['status', 'id']);
        });

        Schema::create('navigation_signs', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->string('uid', 64);
            $t->string('code', 32);
            $t->string('value', 50)->nullable();
            $t->string('action', 8)->default('set'); // set | hide
            $t->decimal('lat', 10, 7);
            $t->decimal('lng', 10, 7);
            $t->float('heading')->nullable();
            $t->string('street', 255)->nullable();
            $t->string('scope', 8)->default('point'); // point | street
            $t->unsignedInteger('radius')->default(300);
            $t->timestamp('signed_at', 3)->nullable();
            $t->timestamp('client_updated_at', 3);
            $t->timestamps(3);
            $t->softDeletes();
            $t->unique(['user_id', 'uid']);
            $t->index(['user_id', 'updated_at']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('navigation_signs');
        Schema::dropIfExists('navigation_road_regions');
        Schema::dropIfExists('navigation_road_tiles');
    }
};
