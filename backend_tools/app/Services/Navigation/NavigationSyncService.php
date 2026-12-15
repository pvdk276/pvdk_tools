<?php

namespace App\Services\Navigation;

use App\Models\Navigation\NavFavorite;
use App\Models\Navigation\NavNote;
use App\Models\Navigation\NavSign;
use App\Models\User;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

/**
 * Đồng bộ yêu thích + ghi chú + biển báo tự thêm giữa app (lưu trên máy trước, dùng được khi mất mạng) và máy chủ.
 *
 * App gửi các mục đã đổi kể từ lần đồng bộ trước (kể cả mục đã xóa), máy chủ ghi theo quy tắc
 * "bản sửa mới hơn thắng" (client_updated_at), rồi trả mọi mục đổi trên máy chủ kể từ mốc `since`.
 */
class NavigationSyncService
{
    /**
     * @param  array{favorites?:list<array>,notes?:list<array>,signs?:list<array>}  $changes
     * @return array{favorites:list<array>,notes:list<array>,signs:list<array>,server_time:string}
     */
    public function sync(User $user, array $changes, ?Carbon $since): array
    {
        // Lấy mốc trước khi ghi: lần sau nhận cả những gì máy khác ghi trong lúc này.
        $serverTime = now();

        DB::transaction(function () use ($user, $changes) {
            foreach ($changes['favorites'] ?? [] as $c) {
                $this->apply(NavFavorite::class, $user, $c, fn () => [
                    'place_id' => (string) ($c['id'] ?? ''),
                    'name' => mb_substr((string) $c['name'], 0, 255),
                    'address' => mb_substr((string) ($c['address'] ?? ''), 0, 500),
                    'lat' => (float) $c['lat'],
                    'lng' => (float) $c['lng'],
                ]);
            }
            foreach ($changes['notes'] ?? [] as $c) {
                $this->apply(NavNote::class, $user, $c, fn () => [
                    'text' => mb_substr((string) $c['text'], 0, 500),
                    'lat' => (float) $c['lat'],
                    'lng' => (float) $c['lng'],
                    'street' => isset($c['street']) ? mb_substr((string) $c['street'], 0, 255) : null,
                    'heading' => isset($c['heading']) ? (float) $c['heading'] : null,
                    'noted_at' => self::time($c['created_at'] ?? $c['updated_at']),
                ]);
            }
            foreach ($changes['signs'] ?? [] as $c) {
                $this->apply(NavSign::class, $user, $c, fn () => [
                    'code' => (string) $c['code'],
                    'value' => isset($c['value']) && $c['value'] !== '' ? mb_substr((string) $c['value'], 0, 50) : null,
                    'action' => ($c['action'] ?? 'set') === 'hide' ? 'hide' : 'set',
                    'lat' => (float) $c['lat'],
                    'lng' => (float) $c['lng'],
                    'heading' => isset($c['heading']) ? (float) $c['heading'] : null,
                    'street' => isset($c['street']) ? mb_substr((string) $c['street'], 0, 255) : null,
                    'scope' => ($c['scope'] ?? 'point') === 'street' ? 'street' : 'point',
                    'radius' => (int) ($c['radius'] ?? 300),
                    'hours' => isset($c['hours']) && $c['hours'] !== '' ? (string) $c['hours'] : null,
                    'signed_at' => self::time($c['created_at'] ?? $c['updated_at']),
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
            'favorites' => $changed(NavFavorite::class),
            'notes' => $changed(NavNote::class),
            'signs' => $changed(NavSign::class),
            'server_time' => $serverTime->toIso8601ZuluString('millisecond'),
        ];
    }

    /** Thời điểm ISO từ app (thường là UTC "…Z") → múi giờ của ứng dụng để lưu / so sánh đúng. */
    private static function time(string $iso): Carbon
    {
        return Carbon::parse($iso)->setTimezone(config('app.timezone'));
    }

    /** @param class-string<Model> $model */
    private function apply(string $model, User $user, array $c, callable $fields): void
    {
        $at = self::time($c['updated_at']);
        /** @var NavFavorite|NavNote|NavSign|null $row */
        $row = $model::withTrashed()->where('user_id', $user->id)->where('uid', $c['uid'])->first();
        if ($row && $row->client_updated_at->gte($at)) {
            return; // Máy chủ có bản mới hơn (máy khác vừa sửa): giữ, app sẽ nhận lại bản này.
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
