<?php

namespace App\Services\Navigation;

use Illuminate\Http\Client\ConnectionException;
use Illuminate\Http\Client\Pool;
use Illuminate\Http\Client\Response;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;

/**
 * Proxy tới Vietmap Maps API: app không giữ khóa "services", máy chủ gọi thay và chuẩn hóa kết quả.
 * Search/Autocomplete v4 không trả tọa độ nên phải gọi thêm Place v4 theo ref_id (có cache).
 */
class VietmapService
{
    /** Nhóm địa điểm cố định của app → từ khóa tìm kiếm tiếng Việt. */
    public const CATEGORIES = [
        'fuel' => ['label' => 'Cây xăng', 'query' => 'cây xăng'],
        'parking' => ['label' => 'Bãi đỗ xe', 'query' => 'bãi đỗ xe'],
        'restaurant' => ['label' => 'Nhà hàng', 'query' => 'nhà hàng'],
        'store' => ['label' => 'Cửa hàng', 'query' => 'cửa hàng tiện lợi'],
        'rest_stop' => ['label' => 'Trạm dừng nghỉ', 'query' => 'trạm dừng nghỉ'],
    ];

    /**
     * Địa điểm quanh (lat, lng): theo nhóm có sẵn hoặc từ khóa tự do. Kết quả có tọa độ, sắp theo khoảng cách.
     *
     * @return list<array{id:string,name:string,address:string,lat:float,lng:float,distance_m:int,categories:array}>
     */
    public function nearby(string $text, float $lat, float $lng, int $radius = 3000): array
    {
        // Làm tròn vị trí ~100 m: xe chạy chậm / bấm lại vẫn dùng cache, đỡ tốn quota.
        $key = sprintf('nav:nearby:%s:%.3f:%.3f:%d', md5(mb_strtolower($text)), $lat, $lng, $radius);

        return Cache::remember($key, now()->addMinutes(10), function () use ($text, $lat, $lng, $radius) {
            $items = $this->get('search/v4', [
                'text' => $text,
                'focus' => "$lat,$lng",
                'circle_center' => "$lat,$lng",
                'circle_radius' => $radius,
                'layers' => 'POI',
                'display_type' => 5,
            ]);
            $places = $this->withCoordinates(is_array($items) ? $items : []);
            foreach ($places as &$p) {
                $p['distance_m'] = (int) round(self::distance($lat, $lng, $p['lat'], $p['lng']));
            }
            unset($p);
            // Vietmap xếp theo độ khớp chữ; người lái cần chỗ gần nhất. Bỏ kết quả quá xa vùng tìm.
            $places = array_values(array_filter($places, fn ($p) => $p['distance_m'] <= $radius * 2));
            usort($places, fn ($a, $b) => $a['distance_m'] <=> $b['distance_m']);

            return $places;
        });
    }

    /** Gợi ý khi gõ (chưa có tọa độ — app gọi place() khi người dùng chọn). */
    public function autocomplete(string $text, ?float $lat, ?float $lng): array
    {
        $items = $this->get('autocomplete/v4', array_filter([
            'text' => $text,
            'focus' => $lat !== null && $lng !== null ? "$lat,$lng" : null,
            'display_type' => 5,
        ], fn ($v) => $v !== null));

        return collect(is_array($items) ? $items : [])
            ->filter(fn ($i) => ! empty($i['ref_id']))
            ->map(fn ($i) => [
                'id' => (string) $i['ref_id'],
                'name' => (string) ($i['name'] ?? $i['display'] ?? ''),
                'address' => (string) ($i['address'] ?? ''),
                'distance_m' => isset($i['distance']) ? (int) round(((float) $i['distance']) * 1000) : null,
                'categories' => $i['categories'] ?? [],
            ])->values()->all();
    }

    /** Chi tiết một địa điểm (tọa độ) theo ref_id. */
    public function place(string $refId): ?array
    {
        return $this->withCoordinates([['ref_id' => $refId]])[0] ?? null;
    }

    /** Địa chỉ tại tọa độ. */
    public function reverse(float $lat, float $lng): ?array
    {
        $items = $this->get('reverse/v4', ['lat' => $lat, 'lng' => $lng, 'display_type' => 5]);
        $i = is_array($items) ? ($items[0] ?? null) : null;

        return $i ? [
            'id' => (string) ($i['ref_id'] ?? ''),
            'name' => (string) ($i['name'] ?? ''),
            'address' => (string) ($i['address'] ?? $i['display'] ?? ''),
            'lat' => (float) ($i['lat'] ?? $lat),
            'lng' => (float) ($i['lng'] ?? $lng),
        ] : null;
    }

    /** Gắn tọa độ (Place v4) cho danh sách kết quả search; gọi song song, nhớ theo ref_id 7 ngày. */
    private function withCoordinates(array $items): array
    {
        $cfg = $this->config();
        $items = array_values(array_filter($items, fn ($i) => ! empty($i['ref_id'])));
        $details = [];
        $missing = [];
        foreach ($items as $i) {
            $cached = Cache::get(self::placeKey($i['ref_id']));
            $cached ? $details[$i['ref_id']] = $cached : $missing[] = $i['ref_id'];
        }

        // Khóa bị từ chối giữa chừng (hết quota): thử lại phần còn thiếu bằng khóa kế tiếp.
        foreach ($this->keys() as $key) {
            if (! $missing) {
                break;
            }
            try {
                $responses = Http::pool(fn (Pool $pool) => array_map(
                    fn ($id) => $pool->as($id)->timeout($cfg['timeout'])->acceptJson()
                        ->get($cfg['url'].'/place/v4', ['apikey' => $key, 'refid' => $id]),
                    $missing,
                ));
            } catch (ConnectionException) {
                break;
            }
            $rejected = null;
            $used = 0;
            foreach ($missing as $n => $id) {
                $r = $responses[$id] ?? null;
                if ($r instanceof Response && ! self::rejected($r)) {
                    $used++;
                }
                if ($r instanceof Response && self::rejected($r)) {
                    $rejected = $r;
                } elseif ($r instanceof Response && $r->successful() && is_numeric($r->json('lat'))) {
                    $details[$id] = $r->json();
                    Cache::put(self::placeKey($id), $details[$id], now()->addDays(7));
                    unset($missing[$n]);
                }
            }
            $this->count($key, $used);
            if (! $rejected) {
                break;
            }
            $this->markRejected($key, $rejected);
        }

        $out = [];
        foreach ($items as $i) {
            $d = $details[$i['ref_id']] ?? null;
            if (! $d) {
                continue;
            }
            $out[] = [
                'id' => (string) $i['ref_id'],
                'name' => (string) ($i['name'] ?? $d['name'] ?? $d['display'] ?? ''),
                'address' => (string) ($i['address'] ?? $d['address'] ?? ''),
                'lat' => (float) $d['lat'],
                'lng' => (float) $d['lng'],
                'distance_m' => isset($i['distance']) ? (int) round(((float) $i['distance']) * 1000) : null,
                'categories' => $i['categories'] ?? [],
            ];
        }

        return $out;
    }

    /** ref_id của Vietmap có thể dài hơn cột `key` của bảng cache nên phải băm. */
    private static function placeKey(string $refId): string
    {
        return 'nav:place:'.hash('sha256', $refId);
    }

    private function get(string $path, array $query): mixed
    {
        $cfg = $this->config();
        $last = null;
        foreach ($this->keys() as $key) {
            $res = $this->send(fn () => Http::timeout($cfg['timeout'])->acceptJson()
                ->get($cfg['url'].'/'.$path, ['apikey' => $key] + $query));
            if (! self::rejected($res)) {
                $this->count($key);

                return $res->json();
            }
            $this->markRejected($key, $res);
            $last = $res;
        }

        // Mọi khóa đều bị từ chối.
        abort($last?->status() === 429 ? 429 : 503, $last?->status() === 429
            ? 'Dịch vụ bản đồ đang quá tải, thử lại sau ít giây.'
            : 'Dịch vụ bản đồ tạm thời không dùng được.');
    }

    /** 401 sai khóa, 423 hết quota / API chưa bật cho khóa, 429 vượt giới hạn tốc độ. */
    private static function rejected(Response $res): bool
    {
        return in_array($res->status(), [401, 423, 429], true);
    }

    /**
     * Các khóa còn dùng được, khóa chính trước. Khóa bị từ chối tạm gác (429: 1 phút, hết quota / sai khóa: 1 giờ);
     * nếu mọi khóa đều đang bị gác thì vẫn thử lại tất cả (có thể quota đã được nạp lại).
     *
     * @return list<string>
     */
    private function keys(): array
    {
        $keys = $this->config()['keys'];
        $ok = array_values(array_filter($keys, fn ($k) => ! Cache::has('nav:vietmap:rejected:'.md5($k))));

        return $ok ?: $keys;
    }

    private function markRejected(string $key, Response $res): void
    {
        $index = array_search($key, $this->config()['keys'], true);
        Log::error('Vietmap từ chối khóa, chuyển khóa khác', [
            'key' => $index === false ? '?' : 'VIETMAP_API_KEY'.($index ? '_'.($index + 1) : ''),
            'status' => $res->status(),
            'body' => mb_substr($res->body(), 0, 300),
        ]);
        Cache::put('nav:vietmap:rejected:'.md5($key), true, $res->status() === 429 ? 60 : 3600);
        Cache::forever('nav:vietmap:last_rejected:'.md5($key), ['status' => $res->status(), 'at' => now()->toIso8601String()]);
    }

    /**
     * Đếm lượt gọi theo khóa (tổng + tháng này). Vietmap không có API xem quota còn lại nên máy chủ tự đếm;
     * số chính xác vẫn là trên console Vietmap (đếm cả lượt gọi từ nơi khác, và mất khi xóa cache).
     */
    private function count(string $key, int $n = 1): void
    {
        if ($n <= 0) {
            return;
        }
        $id = md5($key);
        foreach (["nav:vietmap:used:$id:total", "nav:vietmap:used:$id:".now()->format('Y-m')] as $k) {
            Cache::add($k, 0, now()->addYears(5));
            Cache::increment($k, $n);
        }
    }

    /**
     * Tình trạng từng khóa cho màn Cài đặt (không lộ khóa).
     *
     * @return list<array{name:string,active:bool,used_total:int,used_month:int,quota:?int,remaining:?int,rejected:bool,last_rejected:?array}>
     */
    public function usage(): array
    {
        $accounts = config('services.vietmap.accounts');
        $active = $accounts ? ($this->keys()[0] ?? null) : null;

        return array_map(function ($a) use ($active) {
            $id = md5($a['key']);
            $total = (int) Cache::get("nav:vietmap:used:$id:total", 0);
            $month = (int) Cache::get("nav:vietmap:used:$id:".now()->format('Y-m'), 0);
            // Hạn mức theo tháng (giống cột Max Txn/Month trên console Vietmap).
            $quota = $a['quota'] > 0 ? $a['quota'] : null;

            return [
                'name' => $a['name'],
                'active' => $a['key'] === $active,
                'used_total' => $total,
                'used_month' => $month,
                'quota' => $quota,
                'remaining' => $quota !== null ? max(0, $quota - $month) : null,
                'rejected' => Cache::has("nav:vietmap:rejected:$id"),
                'last_rejected' => Cache::get("nav:vietmap:last_rejected:$id"),
            ];
        }, $accounts);
    }

    private function send(callable $call): Response
    {
        try {
            $res = $call();
        } catch (ConnectionException $e) {
            Log::warning('Vietmap không kết nối được', ['error' => $e->getMessage()]);
            abort(503, 'Không kết nối được dịch vụ bản đồ. Thử lại sau.');
        }
        // 401 / 423 / 429 (khóa bị từ chối) do get() xử lý: chuyển sang khóa kế tiếp.
        if ($res->serverError()) {
            Log::warning('Vietmap lỗi', ['status' => $res->status(), 'body' => mb_substr($res->body(), 0, 300)]);
            abort(502, 'Dịch vụ bản đồ trả lỗi.');
        }

        return $res;
    }

    private function config(): array
    {
        $cfg = config('services.vietmap');
        $cfg['keys'] = array_column($cfg['accounts'] ?? [], 'key');
        abort_if(empty($cfg['keys']), 503, 'Máy chủ chưa cấu hình VIETMAP_API_KEY.');
        $cfg['url'] = rtrim($cfg['url'], '/');

        return $cfg;
    }

    /** Khoảng cách (m) theo công thức haversine. */
    public static function distance(float $lat1, float $lng1, float $lat2, float $lng2): float
    {
        $r = 6371000;
        $dLat = deg2rad($lat2 - $lat1);
        $dLng = deg2rad($lng2 - $lng1);
        $a = sin($dLat / 2) ** 2 + cos(deg2rad($lat1)) * cos(deg2rad($lat2)) * sin($dLng / 2) ** 2;

        return 2 * $r * asin(min(1, sqrt($a)));
    }
}
