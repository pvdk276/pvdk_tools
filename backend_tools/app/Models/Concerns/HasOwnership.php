<?php

namespace App\Models\Concerns;

use App\Models\App;
use App\Models\User;
use App\Support\CurrentApp;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/**
 * Tự điền app_id, user_id (người tạo) và updated_by (người sửa).
 */
trait HasOwnership
{
    public static function bootHasOwnership(): void
    {
        static::creating(function ($model) {
            $model->app_id ??= app(CurrentApp::class)->id();
            $model->user_id ??= auth()->id();
        });

        static::updating(function ($model) {
            if (auth()->check()) {
                $model->updated_by = auth()->id();
            }
        });
    }

    public function app(): BelongsTo
    {
        return $this->belongsTo(App::class);
    }

    public function creator(): BelongsTo
    {
        return $this->belongsTo(User::class, 'user_id');
    }
}
