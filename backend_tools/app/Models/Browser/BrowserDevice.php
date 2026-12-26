<?php

namespace App\Models\Browser;

use App\Models\Finance\Family;
use App\Models\User;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/** TV đang đăng nhập app_browser. Chủ TV có thể cho cả gia đình điều khiển. */
class BrowserDevice extends Model
{
    protected $table = 'browser_devices';

    protected $guarded = ['id', 'user_id', 'family_id', 'shared_with'];

    protected function casts(): array
    {
        return [
            'secret' => 'encrypted',
            'shared_with' => 'array',
            'last_seen_at' => 'datetime',
        ];
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public function family(): BelongsTo
    {
        return $this->belongsTo(Family::class);
    }

    /** TV của chính người này, hoặc TV được chia sẻ cho gia đình mà cả người này và chủ TV đang là thành viên. */
    public function scopeControllableBy(Builder $q, int $userId): void
    {
        $q->where(fn ($q) => $q->where('user_id', $userId)->orWhereHas('family', fn ($f) => $f
            ->whereHas('memberships', fn ($m) => $m->where('member_id', $userId))
            ->whereHas('memberships', fn ($m) => $m->whereColumn('member_id', 'browser_devices.user_id'))));
    }

    /** Có người đã nhận khóa nhưng nay không còn quyền. */
    public function needsNewSecret(): bool
    {
        foreach ($this->shared_with ?? [] as $id) {
            if (! self::whereKey($this->id)->controllableBy($id)->exists()) {
                return true;
            }
        }

        return false;
    }

    /** Dạng app dùng (lib/remote/tv_device.dart). */
    public function toApi(int $viewerId): array
    {
        return [
            'uid' => $this->uid,
            'name' => $this->name,
            'secret' => $this->secret,
            'last_seen_at' => $this->last_seen_at?->toIso8601String(),
            'owner' => $this->user_id === $viewerId,
            'owner_name' => $this->user?->name,
            'family_id' => $this->family?->id,
            'family_name' => $this->family?->name,
        ];
    }
}
