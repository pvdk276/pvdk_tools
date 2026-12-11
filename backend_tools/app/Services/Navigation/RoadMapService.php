<?php

namespace App\Services\Navigation;

use App\Models\Navigation\NavRoadTile;

/**
 * Đọc dữ liệu đường đã lưu (navigation_road_tiles, lấy từ OpenStreetMap) để:
 *  - vẽ biển báo lên bản đồ trong app (markers): mỗi đoạn đường có biển → một điểm đặt ở giữa đoạn;
 *  - thống kê những gì đã tải về máy chủ cho một vùng (stats).
 * Không gọi Overpass: chỉ dùng dữ liệu đã có.
 */
class RoadMapService
{
    /** Cạnh tối đa (độ) của khung bản đồ khi lấy biển ≈ 33 km. */
    public const MAX_SPAN = 0.3;

    public const MAX_MARKERS = 2000;

    /**
     * @return array{markers:list<array>,cameras:list<array>,tiles_total:int,tiles_saved:int,truncated:bool}
     */
    public function markers(float $south, float $west, float $north, float $east): array
    {
        [$ty0, $tx0, $ty1, $tx1] = self::range($south, $west, $north, $east);
        $seen = [];
        $markers = [];
        $cameras = [];
        $saved = 0;
        $truncated = false;

        $rows = NavRoadTile::whereBetween('ty', [$ty0, $ty1])->whereBetween('tx', [$tx0, $tx1])->get(['ty', 'tx', 'data']);
        foreach ($rows as $row) {
            $saved++;
            foreach ($row->data['ways'] ?? [] as $w) {
                $key = self::wayKey($w);
                if (isset($seen[$key])) {
                    continue; // Đường cắt qua nhiều ô được lưu lặp lại ở mỗi ô.
                }
                $seen[$key] = true;
                foreach (self::wayMarkers($w) as $m) {
                    if ($m['lat'] < $south || $m['lat'] > $north || $m['lng'] < $west || $m['lng'] > $east) {
                        continue;
                    }
                    if (count($markers) >= self::MAX_MARKERS) {
                        $truncated = true;
                        break 3;
                    }
                    $markers[] = $m;
                }
            }
            foreach ($row->data['cameras'] ?? [] as $c) {
                $k = "$c[0]:$c[1]";
                if (! isset($seen[$k]) && $c[0] >= $south && $c[0] <= $north && $c[1] >= $west && $c[1] <= $east) {
                    $seen[$k] = true;
                    $cameras[] = ['lat' => $c[0], 'lng' => $c[1], 'max_speed' => $c[2] ?? null];
                }
            }
        }

        return [
            'markers' => $markers,
            'cameras' => $cameras,
            'tiles_total' => ($ty1 - $ty0 + 1) * ($tx1 - $tx0 + 1),
            'tiles_saved' => $saved,
            'truncated' => $truncated,
        ];
    }

    /**
     * Thống kê dữ liệu đã lưu trong các ô [ty0..ty1] × [tx0..tx1].
     *
     * @param  array{0:int,1:int,2:int,3:int}  $range
     */
    public function stats(array $range): array
    {
        [$ty0, $tx0, $ty1, $tx1] = $range;
        $seen = [];
        $cams = [];
        $tiles = ['total' => ($ty1 - $ty0 + 1) * ($tx1 - $tx0 + 1), 'saved' => 0, 'with_roads' => 0, 'oldest' => null, 'newest' => null];
        $roads = ['count' => 0, 'km' => 0.0, 'named' => 0, 'oneway' => 0];
        $byHighway = [];
        $speed = ['ways' => 0, 'km' => 0.0, 'by_value' => []];
        $minSpeed = 0;
        $stopping = ['no_stopping' => 0, 'no_parking' => 0, 'allowed' => 0];
        $signs = [];

        NavRoadTile::whereBetween('ty', [$ty0, $ty1])->whereBetween('tx', [$tx0, $tx1])
            ->select(['id', 'data', 'fetched_at'])->lazyById(50)
            ->each(function (NavRoadTile $row) use (&$seen, &$cams, &$tiles, &$roads, &$byHighway, &$speed, &$minSpeed, &$stopping, &$signs) {
                $tiles['saved']++;
                $at = $row->fetched_at;
                if ($at && (! $tiles['oldest'] || $at->lt($tiles['oldest']))) {
                    $tiles['oldest'] = $at;
                }
                if ($at && (! $tiles['newest'] || $at->gt($tiles['newest']))) {
                    $tiles['newest'] = $at;
                }
                $ways = $row->data['ways'] ?? [];
                if ($ways) {
                    $tiles['with_roads']++;
                }
                foreach ($ways as $w) {
                    $key = self::wayKey($w);
                    if (isset($seen[$key])) {
                        continue;
                    }
                    $seen[$key] = true;
                    $km = self::length($w['g'] ?? []) / 1000;
                    $roads['count']++;
                    $roads['km'] += $km;
                    $roads['named'] += empty($w['street']) ? 0 : 1;
                    $roads['oneway'] += empty($w['oneway']) ? 0 : 1;
                    $hw = $w['highway'] ?? 'other';
                    $byHighway[$hw] ??= ['count' => 0, 'km' => 0.0];
                    $byHighway[$hw]['count']++;
                    $byHighway[$hw]['km'] += $km;

                    $dirs = array_values(array_filter([$w['fwd'] ?? null, $w['bwd'] ?? null]));
                    $max = null;
                    $codes = [];
                    $stop = null;
                    $min = false;
                    foreach ($dirs as $d) {
                        $max ??= $d['max_speed'] ?? null;
                        $min = $min || ! empty($d['min_speed']);
                        $stop ??= $d['stopping'] ?? null;
                        foreach ($d['signs'] ?? [] as $s) {
                            $codes[$s['code']] = $s['label'] ?? $s['code'];
                        }
                    }
                    if ($max) {
                        $speed['ways']++;
                        $speed['km'] += $km;
                        $speed['by_value'][(string) $max] = ($speed['by_value'][(string) $max] ?? 0) + 1;
                    }
                    $minSpeed += $min ? 1 : 0;
                    if ($stop && isset($stopping[$stop])) {
                        $stopping[$stop]++;
                    }
                    foreach ($codes as $code => $label) {
                        // Nhãn có thể kèm giá trị ("Cấm ô tô 06:00–21:00") → bỏ phần sau để gộp theo loại.
                        $signs[$code] ??= ['label' => preg_replace('/\s+\d.*$/u', '', $label), 'count' => 0];
                        $signs[$code]['count']++;
                    }
                }
                foreach ($row->data['cameras'] ?? [] as $c) {
                    $cams["$c[0]:$c[1]"] = true;
                }
            });

        $round = fn (float $v) => round($v, 1);
        ksort($speed['by_value'], SORT_NUMERIC);
        uasort($byHighway, fn ($a, $b) => $b['km'] <=> $a['km']);
        uasort($signs, fn ($a, $b) => $b['count'] <=> $a['count']);

        return [
            'tiles' => [
                ...$tiles,
                'oldest' => $tiles['oldest']?->toIso8601ZuluString(),
                'newest' => $tiles['newest']?->toIso8601ZuluString(),
            ],
            'roads' => [...$roads, 'km' => $round($roads['km'])],
            'by_highway' => array_map(fn ($h) => ['count' => $h['count'], 'km' => $round($h['km'])], $byHighway),
            'max_speed' => [...$speed, 'km' => $round($speed['km'])],
            'min_speed' => $minSpeed,
            'stopping' => $stopping,
            'signs' => $signs,
            'cameras' => count($cams),
        ];
    }

    /** @return array{0:int,1:int,2:int,3:int} */
    public static function range(float $south, float $west, float $north, float $east): array
    {
        $t = RoadInfoService::TILE;

        return [(int) floor($south / $t), (int) floor($west / $t), (int) floor($north / $t), (int) floor($east / $t)];
    }

    private static function wayKey(array $w): string
    {
        $g = $w['g'] ?? [];

        return md5(json_encode([$g[0] ?? null, $g[count($g) - 1] ?? null, count($g), $w['street'] ?? null]));
    }

    /**
     * Điểm biển của một đoạn đường: đặt ở giữa đoạn. Hai chiều giống nhau → một điểm; khác nhau → mỗi chiều một
     * điểm (kèm hướng đi, lệch sang bên phải chiều đó vài mét để không chồng lên nhau).
     *
     * @return list<array>
     */
    private static function wayMarkers(array $w): array
    {
        $g = $w['g'] ?? [];
        if (count($g) < 2) {
            return [];
        }
        $fwd = self::dirSigns($w['fwd'] ?? null);
        $bwd = self::dirSigns($w['bwd'] ?? null);
        if (! $fwd && ! $bwd) {
            return [];
        }
        [$lat, $lng, $bearing] = self::midpoint($g);
        $base = ['street' => $w['street'] ?? null, 'highway' => $w['highway'] ?? null];

        if ($fwd == $bwd) {
            return [['lat' => $lat, 'lng' => $lng, 'bearing' => null, ...$base, ...$fwd]];
        }
        $out = [];
        foreach ([[$fwd, $bearing], [$bwd, fmod($bearing + 180, 360)]] as [$d, $b]) {
            if ($d) {
                [$plat, $plng] = self::offset($lat, $lng, $b + 90, $w['oneway'] ?? false ? 0 : 8);
                $out[] = ['lat' => $plat, 'lng' => $plng, 'bearing' => round($b), ...$base, ...$d];
            }
        }

        return $out;
    }

    /** Biển của một chiều; null nếu không có gì để vẽ. */
    private static function dirSigns(?array $d): ?array
    {
        if (! $d) {
            return null;
        }
        // Một chiều đã thể hiện bằng mũi tên trên bản đồ nền — không vẽ thêm biển.
        $signs = array_values(array_filter($d['signs'] ?? [], fn ($s) => ($s['code'] ?? '') !== 'one_way'));
        if (! ($d['max_speed'] ?? null) && ! ($d['min_speed'] ?? null) && ! ($d['stopping'] ?? null) && ! $signs) {
            return null;
        }

        return [
            'max_speed' => $d['max_speed'] ?? null,
            'min_speed' => $d['min_speed'] ?? null,
            'stopping' => $d['stopping'] ?? null,
            'signs' => $signs,
        ];
    }

    /** @return array{0:float,1:float,2:float} điểm giữa đoạn (theo chiều dài) và hướng đoạn tại đó */
    private static function midpoint(array $g): array
    {
        $half = self::length($g) / 2;
        $acc = 0.0;
        for ($i = 0; $i < count($g) - 1; $i++) {
            $seg = self::dist($g[$i], $g[$i + 1]);
            if ($acc + $seg >= $half || $i === count($g) - 2) {
                $f = $seg > 0 ? min(1, max(0, ($half - $acc) / $seg)) : 0;

                return [
                    round($g[$i][0] + ($g[$i + 1][0] - $g[$i][0]) * $f, 6),
                    round($g[$i][1] + ($g[$i + 1][1] - $g[$i][1]) * $f, 6),
                    self::bearing($g[$i], $g[$i + 1]),
                ];
            }
            $acc += $seg;
        }

        return [$g[0][0], $g[0][1], 0.0];
    }

    private static function length(array $g): float
    {
        $sum = 0.0;
        for ($i = 0; $i < count($g) - 1; $i++) {
            $sum += self::dist($g[$i], $g[$i + 1]);
        }

        return $sum;
    }

    /** Khoảng cách (m), xấp xỉ phẳng — đủ chính xác cho đoạn ngắn. */
    private static function dist(array $a, array $b): float
    {
        $dy = ($b[0] - $a[0]) * 111320;
        $dx = ($b[1] - $a[1]) * 111320 * cos(deg2rad(($a[0] + $b[0]) / 2));

        return sqrt($dx * $dx + $dy * $dy);
    }

    private static function bearing(array $a, array $b): float
    {
        $dy = $b[0] - $a[0];
        $dx = ($b[1] - $a[1]) * cos(deg2rad($a[0]));

        return fmod(rad2deg(atan2($dx, $dy)) + 360, 360);
    }

    /** @return array{0:float,1:float} */
    private static function offset(float $lat, float $lng, float $bearing, float $meters): array
    {
        $r = deg2rad($bearing);

        return [
            round($lat + cos($r) * $meters / 111320, 6),
            round($lng + sin($r) * $meters / (111320 * cos(deg2rad($lat))), 6),
        ];
    }
}
