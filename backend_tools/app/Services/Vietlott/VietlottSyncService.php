<?php

namespace App\Services\Vietlott;

use App\Models\User;
use App\Models\Vietlott\VietlottEvent;
use App\Models\Vietlott\VietlottTicket;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

/**
 * Đồng bộ Ví vé + sự kiện lịch giữa app (lưu trên máy trước) và máy chủ — cùng cách với
 * NavigationSyncService: app gửi mục đã đổi (kể cả đã xóa), bản sửa mới hơn (client_updated_at) thắng,
 * máy chủ trả mọi mục đổi kể từ mốc `since`.
 */
class VietlottSyncService
{
    /**
     * @param  array{tickets?:list<array>,events?:list<array>}  $changes
     * @return array{tickets:list<array>,events:list<array>,server_time:string}
     */
    public function sync(User $user, array $changes, ?Carbon $since): array
    {
        // Lấy mốc trước khi ghi: lần sau nhận cả những gì máy khác ghi trong lúc này.
        $serverTime = now();

        DB::transaction(function () use ($user, $changes) {
            foreach ($changes['tickets'] ?? [] as $c) {
                $this->apply(VietlottTicket::class, $user, $c, fn () => [
                    'game' => (string) $c['game'],
                    'draw_id' => (int) $c['draw'],
                    'numbers' => array_values(array_map('intval', $c['numbers'])),
                    'special' => isset($c['special']) ? (int) $c['special'] : null,
                    'seen' => (bool) ($c['seen'] ?? false),
                    'client_created_at' => isset($c['created_at']) ? self::time($c['created_at']) : null,
                ]);
            }
            foreach ($changes['events'] ?? [] as $c) {
                $this->apply(VietlottEvent::class, $user, $c, fn () => [
                    'date' => (string) $c['date'],
                    'title' => mb_substr((string) $c['title'], 0, 255),
                    'time' => isset($c['time']) ? (int) $c['time'] : null,
                    'note' => mb_substr((string) ($c['note'] ?? ''), 0, 1000),
                    'remind' => (bool) ($c['remind'] ?? true),
                ]);
            }
        });

        $changed = fn (string $model) => $model::withTrashed()
            ->where('user_id', $user->id)
            ->when($since, fn ($q) => $q->where('updated_at', '>=', $since->copy()->setTimezone(config('app.timezone'))->subSecond()))
            ->when(! $since, fn ($q) => $q->whereNull('deleted_at')) // Lần đầu: không cần mục đã xóa.
            ->orderBy('id')
            ->get()
            ->map->toSync()
            ->all();

        return [
            'tickets' => $changed(VietlottTicket::class),
            'events' => $changed(VietlottEvent::class),
            'server_time' => $serverTime->toIso8601ZuluString('millisecond'),
        ];
    }

    /** Thời điểm ISO từ app (thường UTC "…Z") → múi giờ của ứng dụng. */
    private static function time(string $iso): Carbon
    {
        return Carbon::parse($iso)->setTimezone(config('app.timezone'));
    }

    /** @param class-string<Model> $model */
    private function apply(string $model, User $user, array $c, callable $fields): void
    {
        $at = self::time($c['updated_at']);
        /** @var VietlottTicket|VietlottEvent|null $row */
        $row = $model::withTrashed()->where('user_id', $user->id)->where('uid', $c['uid'])->first();
        if ($row && $row->client_updated_at->gte($at)) {
            return; // Máy chủ có bản mới hơn: giữ, app sẽ nhận lại bản này.
        }
        if (! empty($c['deleted'])) {
            if ($row) {
                $row->client_updated_at = $at;
                $row->save();
                $row->trashed() || $row->delete();
            }

            return;
        }
        $row ??= new $model(['uid' => $c['uid']]);
        $row->user_id = $user->id;
        $row->fill($fields() + ['client_updated_at' => $at]);
        $row->deleted_at = null;
        $row->save();
    }
}
