<?php

namespace App\Services\Navigation;

use App\Models\Navigation\NavRoadTile;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Symfony\Component\HttpKernel\Exception\HttpException;

/**
 * Thông tin đoạn đường tại vị trí xe: tên đường, tốc độ tối đa / tối thiểu, có được dừng / đỗ không.
 *
 * API Vietmap không trả các thông tin này nên lấy từ OpenStreetMap (Overpass API). Ở Việt Nam dữ liệu
 * tốc độ / dừng đỗ còn thiếu nhiều: chỉ trả giá trị có gắn thẻ thật, KHÔNG tự suy ra (hiển thị sai biển
 * cho tài xế nguy hiểm hơn là để trống). Tên đường thiếu thì dùng Vietmap reverse.
 */
class RoadInfoService
{
    private const HIGHWAYS = 'motorway|trunk|primary|secondary|tertiary|unclassified|residential|living_street|service|road'
        .'|motorway_link|trunk_link|primary_link|secondary_link|tertiary_link';

    /** Đường tải trước theo ô: chỉ đường chính (hầm, cầu, cao tốc nằm trên các đường này) để dữ liệu gọn. */
    private const AREA_HIGHWAYS = 'motorway|trunk|primary|secondary|tertiary|unclassified'
        .'|motorway_link|trunk_link|primary_link|secondary_link|tertiary_link';

    /** Kích thước ô tải trước (độ) ≈ 2,2 km. */
    public const TILE = 0.02;

    /** Ô đã lưu quá số ngày này thì tải lại khi có người dùng tới (Overpass lỗi thì vẫn dùng bản cũ). */
    public const FRESH_DAYS = 30;

    /** Lề ~200 m quanh ô: xe ở mép ô vẫn khớp được đường bên kia ranh giới. */
    private const MARGIN = 0.002;

    public function __construct(private VietmapService $maps) {}

    /**
     * Dữ liệu đường chính của cả ô chứa (lat, lng) để app lưu sẵn và tự tra khi mất mạng (hầm, đèo...).
     * Mỗi đường đã tính sẵn thông tin cho từng chiều đi (fwd = cùng chiều vẽ, bwd = ngược chiều; null nếu một chiều).
     *
     * Lưu lâu dài trong bảng navigation_road_tiles: Overpass lỗi / quá tải thì vẫn trả bản đã lưu.
     *
     * @return array{tile:string,south:float,west:float,north:float,east:float,ways:list<array>,cameras:list<array>,source:string,fetched_at:?string}
     */
    public function area(float $lat, float $lng): array
    {
        $ty = (int) floor($lat / self::TILE);
        $tx = (int) floor($lng / self::TILE);
        $row = NavRoadTile::where('ty', $ty)->where('tx', $tx)->first();
        $data = $row?->data;
        $fetchedAt = $row?->fetched_at;
        // Bản cũ đang chờ tải lại mà Overpass lỗi: thử lại sau 10 phút, không gọi Overpass ở mỗi request.
        $retryKey = "nav:area:retry:$ty:$tx";
        if ((! $row || $fetchedAt->lt(now()->subDays(self::FRESH_DAYS))) && ! Cache::has($retryKey)) {
            $fresh = $this->fetchTiles($ty, $tx, $ty, $tx);
            if ($fresh !== null) {
                $this->saveTiles($fresh);
                $data = $fresh["$ty:$tx"];
                $fetchedAt = now();
            } elseif ($row) {
                Cache::put($retryKey, true, 600);
            }
        }

        return self::tilePayload($ty, $tx, $data, $fetchedAt);
    }

    /** Dạng trả về của một ô (GET road/area, road/regions/{id}/tiles). */
    public static function tilePayload(int $ty, int $tx, ?array $data, ?\DateTimeInterface $fetchedAt): array
    {
        return [
            'tile' => "$ty:$tx",
            'south' => $ty * self::TILE, 'west' => $tx * self::TILE,
            'north' => ($ty + 1) * self::TILE, 'east' => ($tx + 1) * self::TILE,
            'ways' => $data['ways'] ?? [],
            'cameras' => $data['cameras'] ?? [],
            'source' => $data === null ? 'unavailable' : 'osm',
            'fetched_at' => $fetchedAt ? Carbon::instance($fetchedAt)->toIso8601ZuluString() : null,
        ];
    }

    /**
     * Tải một khối ô [ty0..ty1] × [tx0..tx1] bằng MỘT truy vấn Overpass rồi chia đường / camera vào từng ô
     * (đường nằm vắt qua nhiều ô thì có ở mọi ô nó đi qua, tính cả lề). Ô không có đường vẫn có mặt (rỗng).
     *
     * @return array<string, array{ways:list<array>,cameras:list<array>}>|null null = Overpass lỗi
     */
    public function fetchTiles(int $ty0, int $tx0, int $ty1, int $tx1): ?array
    {
        $t = self::TILE;
        $m = self::MARGIN;
        $big = ($ty1 - $ty0 + 1) * ($tx1 - $tx0 + 1) > 1;
        $bbox = sprintf('%F,%F,%F,%F', $ty0 * $t - $m, $tx0 * $t - $m, ($ty1 + 1) * $t + $m, ($tx1 + 1) * $t + $m);
        $query = sprintf(
            '[out:json][timeout:%3$d];(way(%1$s)[highway~"^(%2$s)$"];node(%1$s)[highway=speed_camera];);out tags geom;',
            $bbox, self::AREA_HIGHWAYS, $big ? 120 : 25,
        );
        $elements = $this->overpass($query, $big ? 130 : 30);
        if ($elements === null) {
            return null;
        }

        $out = [];
        for ($y = $ty0; $y <= $ty1; $y++) {
            for ($x = $tx0; $x <= $tx1; $x++) {
                $out["$y:$x"] = ['ways' => [], 'cameras' => []];
            }
        }
        // Các ô (trong khối) mà hình chữ nhật [lat0..lat1] × [lng0..lng1] (cộng lề) chạm vào.
        $touch = function (float $lat0, float $lng0, float $lat1, float $lng1) use ($t, $m, $ty0, $tx0, $ty1, $tx1): array {
            $keys = [];
            $ya = max($ty0, (int) floor((min($lat0, $lat1) - $m) / $t));
            $yb = min($ty1, (int) floor((max($lat0, $lat1) + $m) / $t));
            $xa = max($tx0, (int) floor((min($lng0, $lng1) - $m) / $t));
            $xb = min($tx1, (int) floor((max($lng0, $lng1) + $m) / $t));
            for ($y = $ya; $y <= $yb; $y++) {
                for ($x = $xa; $x <= $xb; $x++) {
                    $keys["$y:$x"] = true;
                }
            }

            return $keys;
        };

        foreach ($elements as $e) {
            if (($e['type'] ?? '') === 'way' && count($e['geometry'] ?? []) >= 2) {
                $way = self::areaWay($e);
                $keys = [];
                $g = $way['g'];
                for ($i = 0; $i < count($g) - 1; $i++) {
                    $keys += $touch($g[$i][0], $g[$i][1], $g[$i + 1][0], $g[$i + 1][1]);
                }
                foreach (array_keys($keys) as $k) {
                    $out[$k]['ways'][] = $way;
                }
            } elseif (($e['type'] ?? '') === 'node' && isset($e['lat'], $e['lon'])) {
                $cam = [round((float) $e['lat'], 5), round((float) $e['lon'], 5), self::speed($e['tags']['maxspeed'] ?? null)];
                foreach (array_keys($touch($cam[0], $cam[1], $cam[0], $cam[1])) as $k) {
                    $out[$k]['cameras'][] = $cam;
                }
            }
        }

        return $out;
    }

    /** Ghi (ghi đè) các ô vừa tải vào bảng navigation_road_tiles. */
    public function saveTiles(array $tiles): void
    {
        $now = now();
        $rows = [];
        foreach ($tiles as $key => $data) {
            [$ty, $tx] = array_map('intval', explode(':', $key));
            $rows[] = [
                'ty' => $ty, 'tx' => $tx, 'ways' => count($data['ways']),
                'data' => json_encode($data, JSON_UNESCAPED_UNICODE), 'fetched_at' => $now,
                'created_at' => $now, 'updated_at' => $now,
            ];
        }
        // Mỗi ô có thể vài trăm KB (nội thành): ghi từng nhóm nhỏ.
        foreach (array_chunk($rows, 10) as $chunk) {
            NavRoadTile::upsert($chunk, ['ty', 'tx'], ['ways', 'data', 'fetched_at', 'updated_at']);
        }
    }

    /** Mọi ô trong khối đều đã lưu sau mốc $after. */
    public function tilesFresh(int $ty0, int $tx0, int $ty1, int $tx1, \DateTimeInterface $after): bool
    {
        $count = NavRoadTile::whereBetween('ty', [$ty0, $ty1])->whereBetween('tx', [$tx0, $tx1])
            ->where('fetched_at', '>=', $after)->count();

        return $count >= ($ty1 - $ty0 + 1) * ($tx1 - $tx0 + 1);
    }

    /** Một đường của ô: tọa độ 5 chữ số (~1 m) cho gọn, thông tin tính sẵn theo từng chiều đi. */
    private static function areaWay(array $e): array
    {
        $tags = $e['tags'] ?? [];
        $oneway = self::oneway($tags);
        // oneway=-1: chỉ đi ngược chiều vẽ đường.
        $reverse = ($tags['oneway'] ?? null) === '-1';

        return [
            'g' => array_map(fn ($p) => [round((float) $p['lat'], 5), round((float) $p['lon'], 5)], $e['geometry']),
            'street' => $tags['name:vi'] ?? $tags['name'] ?? null,
            'ref' => $tags['ref'] ?? null,
            'highway' => $tags['highway'] ?? null,
            'oneway' => $oneway,
            'fwd' => $oneway && $reverse ? null : self::directional($tags, true),
            'bwd' => $oneway && ! $reverse ? null : self::directional($tags, false),
        ];
    }

    /**
     * Gửi truy vấn tới lần lượt các máy chủ Overpass (OVERPASS_URL, cách nhau dấu phẩy) tới khi có máy trả đúng.
     * Máy lỗi (không kết nối, 5xx, quá tải, trả trang HTML, "runtime error") tạm bỏ qua 5 phút. Mọi máy đều lỗi
     * thì nghỉ 30 giây (nav:overpass:down) để request khác không phải chờ timeout.
     *
     * @param  float|null  $budget  tổng thời gian tối đa (giây) cho cả các lần thử — dùng cho tra trực tiếp khi lái
     * @return list<array>|null
     */
    private function overpass(string $query, int $timeout, ?float $budget = null): ?array
    {
        if (Cache::has('nav:overpass:down')) {
            return null;
        }
        $start = microtime(true);
        foreach (self::overpassUrls() as $url) {
            $bad = 'nav:overpass:bad:'.md5($url);
            if (Cache::has($bad)) {
                continue;
            }
            $left = $budget === null ? $timeout : (int) floor($budget - (microtime(true) - $start));
            if ($left < 2) {
                return null; // Hết thời gian cho lần này, chưa phải lỗi của máy chủ.
            }
            try {
                $res = Http::timeout(min($timeout, $left))->connectTimeout(min(5, $left))->asForm()
                    ->withHeaders(['User-Agent' => 'pvdk-tools-navigation/1.0'])
                    ->post($url, ['data' => $query]);
            } catch (ConnectionException $e) {
                Log::warning('Overpass không kết nối được', ['url' => $url, 'error' => $e->getMessage()]);
                Cache::put($bad, true, 300);

                continue;
            }
            $json = $res->successful() ? $res->json() : null;
            $remark = is_array($json) ? (string) ($json['remark'] ?? '') : '';
            if (! is_array($json) || ! is_array($json['elements'] ?? null) || str_contains($remark, 'error')) {
                Log::warning('Overpass lỗi', ['url' => $url, 'status' => $res->status(), 'remark' => mb_substr($remark, 0, 200)]);
                Cache::put($bad, true, $res->status() === 429 ? 60 : 300);

                continue;
            }

            return $json['elements'];
        }
        Cache::put('nav:overpass:down', true, 30);

        return null;
    }

    /** @return list<string> */
    public static function overpassUrls(): array
    {
        return array_values(array_filter(array_map('trim', explode(',', (string) config('services.overpass.url')))));
    }

    /** Thông tin theo một chiều đi của đường (dùng cho cả tra trực tiếp và tải trước). */
    private static function directional(array $tags, bool $forward): array
    {
        $dir = $forward ? 'forward' : 'backward';

        return [
            'max_speed' => self::speed($tags["maxspeed:$dir"] ?? $tags['maxspeed'] ?? null),
            'min_speed' => self::speed($tags["minspeed:$dir"] ?? $tags['minspeed'] ?? null),
            'stopping' => self::stopping($tags, $forward),
            'signs' => self::wayRestrictions($tags, $forward),
        ];
    }

    /**
     * @param  float|null  $heading  hướng đi (độ, 0 = Bắc) — chọn đúng đường ở ngã tư và đúng chiều / bên đường.
     * @return array{street:?string,ref:?string,highway:?string,max_speed:?int,min_speed:?int,stopping:?string,oneway:bool,signs:list<array{code:string,value:?string,label:string}>,source:string}
     */
    public function at(float $lat, float $lng, ?float $heading): array
    {
        // Ô ~11 m: xe đứng yên / chạy chậm không gọi lại Overpass.
        $cell = sprintf('%.4f:%.4f', $lat, $lng);
        $data = Cache::remember("nav:road:v2:$cell", now()->addDay(), fn () => $this->fetch($lat, $lng));
        $ways = $data['ways'] ?? null;

        if ($data === null && ($saved = $this->fromSaved($lat, $lng, $heading)) !== null) {
            // Overpass lỗi: tra từ dữ liệu đường đã lưu (chỉ có đường chính).
            $saved['street'] ??= $this->street($cell, $lat, $lng);

            return $saved;
        }

        $way = $this->nearest($ways ?? [], $lat, $lng, $heading);
        $tags = $way['tags'] ?? [];
        $forward = $way['forward'] ?? true;

        // unavailable: Overpass lỗi và chưa lưu ô này (app ghi "không lấy được"), none: không có đường OSM gần đây.
        $source = $data === null ? 'unavailable' : ($way ? 'osm' : 'none');
        $street = ($tags['name:vi'] ?? $tags['name'] ?? null) ?? $this->street($cell, $lat, $lng);

        $dir = $way ? self::directional($tags, $forward) : ['max_speed' => null, 'min_speed' => null, 'stopping' => null, 'signs' => []];

        return [
            'street' => $street,
            'ref' => $tags['ref'] ?? null,
            'highway' => $tags['highway'] ?? null,
            'max_speed' => $dir['max_speed'],
            'min_speed' => $dir['min_speed'],
            'stopping' => $dir['stopping'],
            'oneway' => self::oneway($tags),
            // Biển khác ngoài tốc độ / dừng đỗ (chỉ khi OSM có thẻ), xếp theo mức quan trọng.
            'signs' => [
                ...$dir['signs'],
                ...self::camerasAhead($data['cameras'] ?? [], $lat, $lng, $heading),
            ],
            'source' => $source,
        ];
    }

    /** Tên đường từ Vietmap khi OSM không có (lưu '' khi không có tên: Cache::remember không lưu null). */
    private function street(string $cell, float $lat, float $lng): ?string
    {
        return Cache::remember("nav:road:street:$cell", now()->addDay(), fn () => $this->streetFromVietmap($lat, $lng) ?? '') ?: null;
    }

    /** Tra từ ô đã lưu (navigation_road_tiles). null = chưa lưu ô này. */
    private function fromSaved(float $lat, float $lng, ?float $heading): ?array
    {
        $row = NavRoadTile::where('ty', (int) floor($lat / self::TILE))->where('tx', (int) floor($lng / self::TILE))->first();
        if (! $row) {
            return null;
        }
        $ways = array_map(fn ($w) => ['geometry' => $w['g'], 'way' => $w], $row->data['ways'] ?? []);
        $best = $this->nearest($ways, $lat, $lng, $heading);
        $w = $best['way'] ?? null;
        $dir = $w ? ($best['forward'] ? $w['fwd'] : $w['bwd']) ?? $w['fwd'] ?? $w['bwd'] : null;

        return [
            'street' => $w['street'] ?? null,
            'ref' => $w['ref'] ?? null,
            'highway' => $w['highway'] ?? null,
            'max_speed' => $dir['max_speed'] ?? null,
            'min_speed' => $dir['min_speed'] ?? null,
            'stopping' => $dir['stopping'] ?? null,
            'oneway' => (bool) ($w['oneway'] ?? false),
            'signs' => [
                ...($dir['signs'] ?? []),
                ...self::camerasAhead($row->data['cameras'] ?? [], $lat, $lng, $heading),
            ],
            'source' => 'saved',
        ];
    }

    /** Các đường trong 30 m + camera tốc độ trong 600 m (null = Overpass lỗi, không cache lâu). */
    private function fetch(float $lat, float $lng): ?array
    {
        $query = sprintf(
            '[out:json][timeout:8];(way(around:30,%1$F,%2$F)[highway~"^(%3$s)$"];node(around:600,%1$F,%2$F)[highway=speed_camera];);out tags geom;',
            $lat, $lng, self::HIGHWAYS,
        );
        // Khi lái cần trả lời ngay: thử các máy chủ trong ~3 giây, quá thì dùng dữ liệu đã lưu (app chờ tối đa 4 giây
        // và vẫn hiện thông tin tra trên máy trong lúc chờ).
        $elements = $this->overpass($query, 3, 3.0);
        if ($elements === null) {
            return null;
        }
        $elements = collect($elements);

        return [
            'ways' => $elements
                ->filter(fn ($e) => ($e['type'] ?? '') === 'way' && ! empty($e['geometry']))
                ->map(fn ($e) => [
                    'tags' => $e['tags'] ?? [],
                    'geometry' => array_map(fn ($p) => [(float) $p['lat'], (float) $p['lon']], $e['geometry']),
                ])->values()->all(),
            'cameras' => $elements
                ->filter(fn ($e) => ($e['type'] ?? '') === 'node' && isset($e['lat'], $e['lon']))
                ->map(fn ($e) => [(float) $e['lat'], (float) $e['lon'], self::speed($e['tags']['maxspeed'] ?? null)])
                ->values()->all(),
        ];
    }

    /** Đường gần nhất, ưu tiên đường cùng phương với hướng xe; kèm chiều đi so với chiều vẽ đường. */
    private function nearest(array $ways, float $lat, float $lng, ?float $heading): ?array
    {
        $best = null;
        $bestScore = INF;
        foreach ($ways as $w) {
            $g = $w['geometry'];
            for ($i = 0; $i < count($g) - 1; $i++) {
                [$d, $bearing] = self::segment($lat, $lng, $g[$i], $g[$i + 1]);
                $score = $d;
                $forward = true;
                if ($heading !== null) {
                    $diff = abs(fmod($heading - $bearing + 540, 360) - 180); // 0..180
                    $forward = $diff <= 90;
                    // Lệch phương (vd đường cắt ngang ở ngã tư) bị phạt như xa thêm tới 25 m.
                    $score += min($diff, 180 - $diff) / 90 * 25;
                }
                if ($score < $bestScore) {
                    $bestScore = $score;
                    $best = $w + ['forward' => $forward, 'distance' => $d];
                }
            }
        }

        return $best && $best['distance'] <= 35 ? $best : null;
    }

    /** [khoảng cách (m) từ điểm tới đoạn AB, hướng AB (độ)] — chiếu phẳng cục bộ, đủ chính xác ở vài chục mét. */
    private static function segment(float $lat, float $lng, array $a, array $b): array
    {
        $k = cos(deg2rad($lat));
        $ax = ($a[1] - $lng) * 111320 * $k;
        $ay = ($a[0] - $lat) * 110540;
        $bx = ($b[1] - $lng) * 111320 * $k;
        $by = ($b[0] - $lat) * 110540;
        $dx = $bx - $ax;
        $dy = $by - $ay;
        $len2 = $dx * $dx + $dy * $dy;
        $t = $len2 > 0 ? max(0, min(1, -($ax * $dx + $ay * $dy) / $len2)) : 0;
        $px = $ax + $t * $dx;
        $py = $ay + $t * $dy;
        $bearing = fmod(rad2deg(atan2($dx, $dy)) + 360, 360);

        return [sqrt($px * $px + $py * $py), $bearing];
    }

    private static function oneway(array $tags): bool
    {
        return in_array($tags['oneway'] ?? null, ['yes', '1', '-1'], true)
            || (! isset($tags['oneway']) && in_array($tags['highway'] ?? null, ['motorway', 'motorway_link'], true))
            || ($tags['junction'] ?? null) === 'roundabout';
    }

    /**
     * Biển cấm / hạn chế khác của đoạn đường theo thẻ OSM (theo chiều xe nếu thẻ có :forward / :backward).
     *
     * @return list<array{code:string,value:?string,label:string}>
     */
    private static function wayRestrictions(array $tags, bool $forward): array
    {
        $dir = $forward ? 'forward' : 'backward';
        $tag = fn (string $k) => $tags["$k:$dir"] ?? $tags[$k] ?? null;
        $out = [];

        if ($tag('overtaking') === 'no') {
            $out[] = ['code' => 'no_overtaking', 'value' => null, 'label' => 'Cấm vượt'];
        }
        if (self::oneway($tags)) {
            $out[] = ['code' => 'one_way', 'value' => null, 'label' => 'Đường một chiều'];
        }

        // Cấm theo loại xe (kể cả theo giờ: "no @ (06:00-21:00)").
        foreach ([
            'motor_vehicle' => ['no_motor_vehicles', 'Cấm xe cơ giới'],
            'motorcar' => ['no_cars', 'Cấm ô tô'],
            'hgv' => ['no_trucks', 'Cấm xe tải'],
            'motorcycle' => ['no_motorcycles', 'Cấm mô tô, xe máy'],
        ] as $key => [$code, $label]) {
            if (in_array($tag($key), ['no', 'private'], true)) {
                $out[] = ['code' => $code, 'value' => null, 'label' => $label];
            } elseif ($when = self::conditionalNo($tag("$key:conditional"))) {
                $out[] = ['code' => $code, 'value' => $when, 'label' => "$label $when"];
            }
        }

        foreach ([
            'maxweight' => ['max_weight', 't', 'Hạn chế tải trọng'],
            'maxheight' => ['max_height', 'm', 'Hạn chế chiều cao'],
            'maxwidth' => ['max_width', 'm', 'Hạn chế chiều rộng'],
        ] as $key => [$code, $unit, $label]) {
            $v = $tag($key);
            if ($v !== null && preg_match('/^\s*(\d+(?:[.,]\d+)?)\s*(t|m)?\s*$/i', $v, $m)) {
                // "4.50" → "4,5"; "10" giữ nguyên (chỉ cắt số 0 sau dấu thập phân).
                $num = (string) (float) str_replace(',', '.', $m[1]);
                $num = str_replace('.', ',', $num);
                $value = $num.' '.$unit;
                $out[] = ['code' => $code, 'value' => $value, 'label' => "$label $value"];
            }
        }

        if ($lanes = self::lanes($tags, $forward)) {
            $out[] = $lanes;
        }

        if (($tags['toll'] ?? null) === 'yes') {
            $out[] = ['code' => 'toll', 'value' => null, 'label' => 'Đường thu phí'];
        }

        return $out;
    }

    private const LANE_TURNS = [
        'left' => 'L', 'sharp_left' => 'L', 'slight_left' => 'SL', 'through' => 'S',
        'slight_right' => 'SR', 'right' => 'R', 'sharp_right' => 'R', 'reverse' => 'U',
    ];

    private const LANE_TURN_LABELS = ['L' => 'rẽ trái', 'SL' => 'chếch trái', 'S' => 'đi thẳng', 'SR' => 'chếch phải', 'R' => 'rẽ phải', 'U' => 'quay đầu'];

    /** Thẻ OSM → chữ loại xe trong value (c ô tô, m xe máy, t xe tải, b xe buýt). */
    private const LANE_VEHICLES = ['motorcar' => 'c', 'motorcycle' => 'm', 'hgv' => 't', 'bus' => 'b', 'psv' => 'b'];

    private const LANE_VEHICLE_LABELS = ['c' => 'ô tô', 'm' => 'xe máy', 't' => 'xe tải', 'b' => 'xe buýt'];

    /**
     * Biển chia làn (R.411 hướng đi từng làn, R.412 / R.415 làn theo loại xe, P.127 tốc độ từng làn) từ các thẻ
     * turn:lanes, maxspeed:lanes, <xe>:lanes=designated theo chiều xe. Chỉ trả khi có thông tin riêng từng làn thật
     * (không phải mọi làn đều chỉ đi thẳng / cùng tốc độ).
     *
     * value: các làn từ trái sang phải cách nhau "|", mỗi làn "<hướng,...>[@km/h][:<loại xe>]", vd "L|S@80|S,R@60:m".
     *
     * @return array{code:string,value:string,label:string}|null
     */
    private static function lanes(array $tags, bool $forward): ?array
    {
        $dir = $forward ? 'forward' : 'backward';
        $oneway = self::oneway($tags);
        // Đường hai chiều: thẻ không có :forward / :backward không rõ thuộc chiều nào → bỏ qua.
        $list = function (string $key) use ($tags, $dir, $oneway): ?array {
            $v = $tags["$key:$dir"] ?? ($oneway ? $tags[$key] ?? null : null);

            return $v === null ? null : array_map('trim', explode('|', $v));
        };

        $turns = $list('turn:lanes');
        $speeds = $list('maxspeed:lanes');
        $vehicles = [];
        foreach (self::LANE_VEHICLES as $key => $letter) {
            if ($v = $list("$key:lanes")) {
                $vehicles[] = [$letter, $v];
            }
        }
        $n = count($turns ?? $speeds ?? $vehicles[0][1] ?? []);
        if ($n < 2 || $n > 8) {
            return null;
        }
        // Số làn giữa các thẻ lệch nhau = dữ liệu sai: bỏ thẻ lệch, không đoán.
        if ($speeds !== null && count($speeds) !== $n) {
            $speeds = null;
        }
        $vehicles = array_filter($vehicles, fn ($x) => count($x[1]) === $n);

        $lanes = [];
        $meaningful = false;
        $speedSet = [];
        for ($i = 0; $i < $n; $i++) {
            $t = [];
            foreach (explode(';', $turns[$i] ?? '') as $raw) {
                if ($code = self::LANE_TURNS[trim($raw)] ?? null) {
                    $t[$code] = true;
                }
            }
            $t = array_keys($t);
            $speed = self::speed($speeds[$i] ?? null);
            $veh = [];
            foreach ($vehicles as [$letter, $values]) {
                if ($values[$i] === 'designated') {
                    $veh[$letter] = true;
                }
            }
            $veh = array_keys($veh);
            $meaningful = $meaningful || $veh || array_diff($t, ['S']);
            $speedSet[$speed ?? 'none'] = true;
            $lanes[] = [$t, $speed, $veh];
        }
        // Tốc độ khác nhau giữa các làn cũng là thông tin riêng từng làn.
        if (! $meaningful && ! (count($speedSet) > 1)) {
            return null;
        }

        $value = implode('|', array_map(
            fn ($l) => implode(',', $l[0]).($l[1] ? "@{$l[1]}" : '').($l[2] ? ':'.implode('', $l[2]) : ''),
            $lanes,
        ));
        $texts = array_map(function ($l) {
            $s = implode(', ', array_map(fn ($c) => self::LANE_TURN_LABELS[$c], $l[0]));
            if ($l[2]) {
                $s = trim("$s (".implode(', ', array_map(fn ($c) => self::LANE_VEHICLE_LABELS[$c], $l[2])).')');
            }
            if ($l[1]) {
                $s = trim("$s {$l[1]} km/h");
            }

            return $s !== '' ? $s : '–';
        }, $lanes);

        return ['code' => 'lanes', 'value' => $value, 'label' => "Chia làn $n làn: ".implode(' | ', $texts)];
    }

    /** "no @ (06:00-21:00)" → "06:00–21:00"; điều kiện khác (trọng lượng, ngày) → "có điều kiện". */
    private static function conditionalNo(?string $v): ?string
    {
        if ($v === null || ! preg_match('/^\s*no\s*@\s*\(?(.+?)\)?\s*$/i', explode(';', $v)[0], $m)) {
            return null;
        }
        if (preg_match_all('/(\d{1,2}:\d{2})\s*-\s*(\d{1,2}:\d{2})/', $m[1], $t, PREG_SET_ORDER)) {
            return implode(', ', array_map(fn ($x) => "{$x[1]}–{$x[2]}", $t));
        }

        return 'có điều kiện';
    }

    /**
     * Camera tốc độ phía trước (lệch hướng đi ≤ 40°) trong 600 m — gần nhất. Không có hướng (xe đứng yên) thì bỏ qua
     * để không báo camera ở phía sau / đường bên cạnh.
     *
     * @return list<array{code:string,value:?string,label:string}>
     */
    private static function camerasAhead(array $cameras, float $lat, float $lng, ?float $heading): array
    {
        if ($heading === null) {
            return [];
        }
        $best = null;
        foreach ($cameras as [$clat, $clng, $limit]) {
            $d = VietmapService::distance($lat, $lng, $clat, $clng);
            $bearing = fmod(rad2deg(atan2(
                sin(deg2rad($clng - $lng)) * cos(deg2rad($clat)),
                cos(deg2rad($lat)) * sin(deg2rad($clat)) - sin(deg2rad($lat)) * cos(deg2rad($clat)) * cos(deg2rad($clng - $lng)),
            )) + 360, 360);
            $diff = abs(fmod($heading - $bearing + 540, 360) - 180);
            if ($d >= 15 && $diff <= 40 && (! $best || $d < $best[0])) {
                $best = [$d, $limit];
            }
        }
        if (! $best) {
            return [];
        }
        $dist = (int) (round($best[0] / 50) * 50);
        $value = $dist.' m';

        return [['code' => 'speed_camera', 'value' => $value, 'label' => "Camera tốc độ phía trước $value".($best[1] ? " (giới hạn {$best[1]} km/h)" : '')]];
    }

    /** "50", "50 km/h" → 50; "30 mph" → 48; "VN:urban", "none", "signals"... → null (không đoán). */
    private static function speed(?string $v): ?int
    {
        if ($v === null || ! preg_match('/^\s*(\d+(?:\.\d+)?)\s*(km\/h|kmh|mph)?\s*$/i', explode(';', $v)[0], $m)) {
            return null;
        }
        $n = (float) $m[1];

        return (int) round(strtolower($m[2] ?? '') === 'mph' ? $n * 1.609 : $n);
    }

    /**
     * Dừng / đỗ bên phải theo chiều xe chạy (Việt Nam đi bên phải):
     * "no_stopping" cấm dừng và đỗ, "no_parking" cấm đỗ, "allowed" được đỗ, null = chưa có dữ liệu.
     */
    private static function stopping(array $tags, bool $forward): ?string
    {
        // Chiều xe ngược chiều vẽ đường thì "bên phải" của xe là bên trái của đường.
        $sides = ['both', $forward ? 'right' : 'left'];
        $values = [];
        foreach ($sides as $side) {
            foreach (["parking:$side:restriction", "parking:condition:$side", "parking:lane:$side", "parking:$side"] as $key) {
                if (isset($tags[$key])) {
                    $values[] = $tags[$key];
                }
            }
        }
        if (($tags['highway'] ?? null) === 'motorway') {
            $values[] = 'no_stopping'; // Cao tốc: cấm dừng đỗ ngoài làn dừng khẩn cấp.
        }
        if (! $values) {
            return null;
        }
        if (array_intersect($values, ['no_stopping'])) {
            return 'no_stopping';
        }
        if (array_intersect($values, ['no_parking', 'no', 'separate'])) {
            return in_array('separate', $values, true) && ! array_intersect($values, ['no_parking', 'no']) ? null : 'no_parking';
        }
        if (array_intersect($values, ['lane', 'street_side', 'on_kerb', 'half_on_kerb', 'shoulder', 'yes', 'parallel', 'diagonal', 'perpendicular', 'free', 'ticket', 'customers'])) {
            return 'allowed';
        }

        return null;
    }

    /** "197 Trần Phú" → "Trần Phú". */
    private function streetFromVietmap(float $lat, float $lng): ?string
    {
        try {
            $r = $this->maps->reverse($lat, $lng);
        } catch (HttpException) {
            return null;
        }
        $name = trim((string) ($r['name'] ?? ''));
        $name = preg_replace('/^(số\s+)?[\d][\w\/\-]*\s+/iu', '', $name);

        return $name !== '' ? $name : null;
    }
}
