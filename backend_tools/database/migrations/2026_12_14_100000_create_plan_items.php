<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    // Khoản kế hoạch lẻ của một tháng (không lặp lại). Hiện dùng cho tích lũy: số dương = gửi thêm, số âm = rút/giảm.
    public function up(): void
    {
        Schema::create('plan_items', function (Blueprint $table) {
            $table->id();
            $table->ownership();
            $table->foreignId('family_id')->constrained();
            $table->string('kind', 20)->default('saving');
            $table->date('period'); // ngày 1 của tháng tài chính
            $table->string('name');
            $table->money('amount'); // có dấu: + tăng, − giảm
            $table->foreignId('asset_id')->nullable()->constrained();
            $table->string('note', 500)->nullable();
            $table->timestamps();
            $table->index(['family_id', 'kind', 'period']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('plan_items');
    }
};
