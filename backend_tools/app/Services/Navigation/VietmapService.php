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
            $cached = Cache::get('nav:place:'.$i['ref_id']);
            $cached ? $details[$i['ref_id']] = $cached : $missing[] = $i['ref_id'];
        }

        if ($missing) {
            try {
                $responses = Http::pool(fn (Pool $pool) => array_map(
                    fn ($id) => $pool->as($id)->timeout($cfg['timeout'])->acceptJson()
                        ->get($cfg['url'].'/place/v4', ['apikey' => $cfg['key'], 'refid' => $id]),
                    $missing,
                ));
            } catch (ConnectionException) {
                $responses = [];
            }
            foreach ($missing as $id) {
                $r = $responses[$id] ?? null;
                if ($r instanceof Response && $r->successful() && is_numeric($r->json('lat'))) {
                    $details[$id] = $r->json();
                    Cache::put('nav:place:'.$id, $details[$id], now()->addDays(7));
                }
            }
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

    private function get(string $path, array $query): mixed
    {
        $cfg = $this->config();

        return $this->send(fn () => Http::timeout($cfg['timeout'])->acceptJson()
            ->get($cfg['url'].'/'.$path, ['apikey' => $cfg['key']] + $query))->json();
    }

    private function send(callable $call): Response
    {
        try {
            $res = $call();
        } catch (ConnectionException $e) {
            Log::warning('Vietmap không kết nối được', ['error' => $e->getMessage()]);
            abort(503, 'Không kết nối được dịch vụ bản đồ. Thử lại sau.');
        }
        if (in_array($res->status(), [401, 423], true)) {
            // 401: sai khóa; 423: hết quota / API chưa bật cho khóa này.
            Log::error('Vietmap từ chối khóa', ['status' => $res->status(), 'body' => mb_substr($res->body(), 0, 300)]);
            abort(503, 'Dịch vụ bản đồ tạm thời không dùng được.');
        }
        if ($res->status() === 429) {
            abort(429, 'Dịch vụ bản đồ đang quá tải, thử lại sau ít giây.');
        }
        if ($res->serverError()) {
            Log::warning('Vietmap lỗi', ['status' => $res->status(), 'body' => mb_substr($res->body(), 0, 300)]);
            abort(502, 'Dịch vụ bản đồ trả lỗi.');
        }

        return $res;
    }

    private function config(): array
    {
        $cfg = config('services.vietmap');
        abort_if(empty($cfg['key']), 503, 'Máy chủ chưa cấu hình VIETMAP_API_KEY.');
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
