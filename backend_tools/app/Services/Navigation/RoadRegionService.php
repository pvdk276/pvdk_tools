<?php

namespace App\Services\Navigation;

use App\Models\Navigation\NavRoadRegion;
use App\Models\User;
use Symfony\Component\HttpKernel\Exception\HttpException;

/**
 * Vùng bản đồ người dùng chọn trong app để máy chủ tải sẵn dữ liệu đường (lưu vào navigation_road_tiles).
 * Việc tải chạy nền qua scheduler (lệnh nav:road-regions mỗi phút), từng khối 5×5 ô (~11 km) một truy vấn
 * Overpass, nghỉ giữa các lần để không bị máy chủ OSM chặn. Bị gián đoạn thì lần sau làm tiếp từ next_block.
 */
class RoadRegionService
{
    /** Cạnh tối đa của một vùng (độ) ≈ 110 km. */
    public const MAX_SPAN = 1.0;

    public const MAX_REGIONS = 30;

    /** Số ô mỗi cạnh của một khối tải chung một truy vấn. */
    public const BLOCK = 5;

    public function __construct(private RoadInfoService $roads) {}

    public function create(User $user, string $name, float $south, float $west, float $north, float $east): NavRoadRegion
    {
        if ($north - $south > self::MAX_SPAN + 1e-9 || $east - $west > self::MAX_SPAN + 1e-9) {
            throw new HttpException(422, 'Vùng quá lớn: mỗi cạnh tối đa khoảng 110 km. Hãy phóng to bản đồ hơn.');
        }
        if (NavRoadRegion::where('user_id', $user->id)->count() >= self::MAX_REGIONS) {
            throw new HttpException(422, 'Đã lưu tối đa '.self::MAX_REGIONS.' vùng. Hãy xóa bớt vùng cũ.');
        }
        $region = new NavRoadRegion([
            'name' => $name,
            'south' => $south, 'west' => $west, 'north' => $north, 'east' => $east,
            'status' => 'pending',
            'tiles_done' => 0,
            'next_block' => 0,
            // Ô người khác / chính mình đã tải trong 7 ngày thì không tải lại.
            'fresh_after' => now()->subDays(7),
        ]);
        $region->user_id = $user->id;
        $region->tiles_total = self::countTiles(self::range($region));
        $region->save();

        return $region;
    }

    /** Tải lại toàn bộ vùng (kể cả ô vừa lưu). */
    public function refresh(NavRoadRegion $region): NavRoadRegion
    {
        $region->fill(['status' => 'pending', 'next_block' => 0, 'tiles_done' => 0, 'error' => null,
            'fresh_after' => now(), 'finished_at' => null])->save();

        return $region;
    }

    /** @return array{0:int,1:int,2:int,3:int} [ty0, tx0, ty1, tx1] các ô vùng phủ lên */
    public static function range(NavRoadRegion $r): array
    {
        $t = RoadInfoService::TILE;

        // Trừ 1e-9: cạnh bắc / đông nằm đúng ranh giới ô thì không lấy thêm một hàng ô.
        return [(int) floor($r->south / $t), (int) floor($r->west / $t),
            (int) floor(($r->north - 1e-9) / $t), (int) floor(($r->east - 1e-9) / $t)];
    }

    public static function countTiles(array $range): int
    {
        return ($range[2] - $range[0] + 1) * ($range[3] - $range[1] + 1);
    }

    /**
     * Khối ≤ BLOCK×BLOCK ô, thứ tự cố định (theo hàng) để next_block làm tiếp được.
     *
     * @return list<array{0:int,1:int,2:int,3:int}>
     */
    public static function blocks(array $range): array
    {
        [$ty0, $tx0, $ty1, $tx1] = $range;
        $out = [];
        for ($y = $ty0; $y <= $ty1; $y += self::BLOCK) {
            for ($x = $tx0; $x <= $tx1; $x += self::BLOCK) {
                $out[] = [$y, $x, min($y + self::BLOCK - 1, $ty1), min($x + self::BLOCK - 1, $tx1)];
            }
        }

        return $out;
    }

    /**
     * Tải các vùng đang chờ trong khoảng $budget giây. Trả số khối đã tải từ Overpass.
     *
     * @param  callable(string):void|null  $log
     */
    public function process(int $budget, ?callable $log = null, int $pause = 2): int
    {
        $deadline = time() + $budget;
        $fetched = 0;
        while (time() < $deadline) {
            $region = NavRoadRegion::whereIn('status', ['pending', 'running'])->orderBy('id')->first();
            if (! $region) {
                break;
            }
            $blocks = self::blocks(self::range($region));
            $after = $region->fresh_after ?? now()->subDays(RoadInfoService::FRESH_DAYS);
            $region->status = 'running';
            while ($region->next_block < count($blocks) && time() < $deadline) {
                $b = $blocks[$region->next_block];
                if (! $this->roads->tilesFresh($b[0], $b[1], $b[2], $b[3], $after)) {
                    $tiles = $this->roads->fetchTiles(...$b);
                    if ($tiles === null) {
                        $region->error = 'Máy chủ OpenStreetMap đang bận, sẽ tự thử lại.';
                        $region->save();
                        $log && $log("Vùng {$region->id}: Overpass lỗi, dừng lượt này.");

                        return $fetched;
                    }
                    $this->roads->saveTiles($tiles);
                    $fetched++;
                    $log && $log("Vùng {$region->id}: khối {$region->next_block}/".count($blocks).' — '.count($tiles).' ô');
                    if ($pause > 0) {
                        sleep($pause); // Lịch sự với máy chủ Overpass công cộng.
                    }
                }
                $region->next_block++;
                $region->tiles_done = min($region->tiles_total, $region->tiles_done + self::countTiles($b));
                $region->error = null;
                $region->save();
            }
            if ($region->next_block >= count($blocks)) {
                $region->fill(['status' => 'done', 'tiles_done' => $region->tiles_total, 'finished_at' => now()])->save();
                $log && $log("Vùng {$region->id}: xong.");
            }
        }

        return $fetched;
    }
}
