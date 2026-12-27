<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/** Space của KP Browser: mỗi space một bộ yêu thích riêng. Yêu thích có `space` rỗng thuộc space Chung. */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('browser_spaces', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->uuid('uid');
            $t->string('name', 40);
            $t->string('icon', 30);
            $t->unsignedInteger('color');
            $t->timestamps();
            $t->unique(['user_id', 'uid']);
        });
        Schema::table('browser_bookmarks', function (Blueprint $t) {
            $t->char('space', 36)->default('')->after('user_id');
        });
        // Tạo chỉ mục mới trước: khóa ngoại user_id luôn cần một chỉ mục bắt đầu bằng cột đó.
        Schema::table('browser_bookmarks', fn (Blueprint $t) => $t->unique(['user_id', 'space', 'url_hash']));
        Schema::table('browser_bookmarks', fn (Blueprint $t) => $t->dropUnique(['user_id', 'url_hash']));
    }

    public function down(): void
    {
        DB::table('browser_bookmarks')->where('space', '!=', '')->delete();
        Schema::table('browser_bookmarks', fn (Blueprint $t) => $t->unique(['user_id', 'url_hash']));
        Schema::table('browser_bookmarks', fn (Blueprint $t) => $t->dropUnique(['user_id', 'space', 'url_hash']));
        Schema::table('browser_bookmarks', fn (Blueprint $t) => $t->dropColumn('space'));
        Schema::dropIfExists('browser_spaces');
    }
};
