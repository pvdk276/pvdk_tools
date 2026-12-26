<?php

namespace App\Models\Browser;

use App\Models\User;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Support\Facades\File;

/** Tin nhắn trong gia đình. Nội dung chữ lưu dạng mã hóa bằng APP_KEY. */
class BrowserMessage extends Model
{
    protected $table = 'browser_chat_messages';

    protected $guarded = ['id'];

    protected function casts(): array
    {
        return ['body' => 'encrypted', 'has_thumb' => 'boolean', 'location' => 'encrypted:array', 'live_until' => 'datetime'];
    }

    protected static function booted(): void
    {
        static::deleted(function (self $m) {
            if ($m->file) {
                File::delete([$m->path(), $m->path().'.thumb']);
            }
        });
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public static function root(): string
    {
        return storage_path('app/private/browser-chat');
    }

    public function path(): string
    {
        return self::root().'/'.$this->file;
    }

    /** Khóa cuộc trò chuyện nhìn từ phía $viewerId: `f{gia đình}` hoặc `u{người kia}`. */
    public function threadFor(int $viewerId): string
    {
        return $this->family_id ? "f{$this->family_id}" : 'u'.($this->user_id === $viewerId ? $this->recipient_id : $this->user_id);
    }

    public function summary(): string
    {
        return match (true) {
            filled($this->body) => $this->body,
            $this->live_until !== null => '📍 Đang chia sẻ vị trí trực tiếp',
            $this->location !== null => '📍 Vị trí',
            $this->file_kind === 'image' => '📷 Hình ảnh',
            $this->file_kind === 'video' => '🎬 Video',
            default => '📎 '.$this->file_name,
        };
    }

    /** Dạng app dùng (lib/chat/chat_models.dart). */
    public function toApi(int $viewerId): array
    {
        return [
            'id' => $this->id,
            'thread' => $this->threadFor($viewerId),
            'client_id' => $this->client_id,
            'user_id' => $this->user_id,
            'user_name' => $this->user?->name,
            'mine' => $this->user_id === $viewerId,
            'body' => $this->body,
            'at' => $this->created_at->getTimestampMs(),
            'file' => $this->file ? [
                'kind' => $this->file_kind, 'name' => $this->file_name, 'size' => $this->file_size,
                'thumb' => $this->has_thumb, 'width' => $this->width, 'height' => $this->height,
            ] : null,
            'location' => $this->location ? $this->location + [
                'live_until' => $this->live_until?->getTimestampMs(),
                'live' => $this->live_until?->isFuture() ?? false,
            ] : null,
        ];
    }
}
