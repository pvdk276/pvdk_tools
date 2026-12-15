<?php

namespace App\Http\Controllers\Navigation;

use App\Http\Controllers\Controller;
use App\Models\Navigation\NavRoadRegion;
use App\Models\Navigation\NavRoadTile;
use App\Services\Navigation\NavigationAiService;
use App\Services\Navigation\NavigationSyncService;
use App\Services\Navigation\RoadInfoService;
use App\Services\Navigation\RoadMapService;
use App\Services\Navigation\RoadRegionService;
use App\Services\Navigation\VietmapService;
use App\Services\OllamaClient;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\Cache;
use Illuminate\Validation\Rule;

/**
 * API cho app_navigation (điện thoại và Android Auto). Không cần đăng nhập để tài xế dùng ngay;
 * chặn lạm dụng bằng throttle theo IP (xem routes/api.php).
 */
class NavigationController extends Controller
{
    public function __construct(private VietmapService $maps) {}

    public function categories()
    {
        return ['items' => collect(VietmapService::CATEGORIES)
            ->map(fn ($c, $code) => ['code' => $code, 'label' => $c['label']])->values()];
    }

    /** Địa điểm gần đây: category (nhóm có sẵn) hoặc q (từ khóa tự do). */
    public function nearby(Request $request)
    {
        $data = $request->validate($this->latLng() + [
            'category' => ['required_without:q', 'nullable', Rule::in(array_keys(VietmapService::CATEGORIES))],
            'q' => 'required_without:category|nullable|string|min:2|max:100',
            // Trạm dừng nghỉ trên cao tốc cách nhau hàng chục km.
            'radius' => 'nullable|integer|min:500|max:50000',
        ]);
        $text = $data['q'] ?? VietmapService::CATEGORIES[$data['category']]['query'];
        set_time_limit(60);

        return ['items' => $this->maps->nearby($text, (float) $data['lat'], (float) $data['lng'], (int) ($data['radius'] ?? 3000))];
    }

    public function search(Request $request)
    {
        $data = $request->validate([
            'q' => 'required|string|min:2|max:200',
            'lat' => 'nullable|numeric|between:-90,90',
            'lng' => 'nullable|numeric|between:-180,180',
        ]);

        return ['items' => $this->maps->autocomplete(
            $data['q'], isset($data['lat']) ? (float) $data['lat'] : null, isset($data['lng']) ? (float) $data['lng'] : null,
        )];
    }

    public function place(Request $request)
    {
        $data = $request->validate(['id' => 'required|string|max:300']);
        $place = $this->maps->place($data['id']);
        abort_unless($place, 404, 'Không tìm thấy địa điểm.');

        return $place;
    }

    public function reverse(Request $request)
    {
        $data = $request->validate($this->latLng());

        return $this->maps->reverse((float) $data['lat'], (float) $data['lng']) ?? (object) [];
    }

    /** Thông tin đoạn đường đang đi: tên đường, biển tốc độ, dừng/đỗ (app gọi định kỳ khi di chuyển). */
    public function road(Request $request, RoadInfoService $roads)
    {
        $data = $request->validate($this->latLng() + ['heading' => 'nullable|numeric|between:0,360']);

        return $roads->at(
            (float) $data['lat'], (float) $data['lng'], isset($data['heading']) ? (float) $data['heading'] : null,
        );
    }

    /** Trợ lý AI: gửi lịch sử hội thoại + vị trí; trả lời kèm danh sách địa điểm (nếu có). */
    public function chat(Request $request, NavigationAiService $ai)
    {
        $data = $request->validate([
            'messages' => 'required|array|min:1|max:20',
            'messages.*.role' => 'required|in:user,assistant',
            'messages.*.content' => 'required|string|max:1000',
            'lat' => 'nullable|numeric|between:-90,90',
            'lng' => 'nullable|numeric|between:-180,180',
        ]);
        set_time_limit(180);

        return $ai->reply(
            $data['messages'], isset($data['lat']) ? (float) $data['lat'] : null, isset($data['lng']) ? (float) $data['lng'] : null,
        );
    }

    /** Dữ liệu đường chính của cả ô ~2 km (tải trước để dùng khi mất mạng, vd trong hầm). */
    public function roadArea(Request $request, RoadInfoService $roads)
    {
        $data = $request->validate($this->latLng());
        set_time_limit(60);

        return $roads->area((float) $data['lat'], (float) $data['lng']);
    }

    /** Vùng bản đồ đã chọn lưu của tài khoản, kèm tiến độ máy chủ tải dữ liệu đường. */
    public function regions(Request $request)
    {
        return ['items' => NavRoadRegion::where('user_id', $request->user()->id)->orderByDesc('id')->get()
            ->map->toApi()->values()];
    }

    public function storeRegion(Request $request, RoadRegionService $regions)
    {
        $data = $request->validate([
            'name' => 'required|string|max:100',
            'south' => 'required|numeric|between:-90,90',
            'west' => 'required|numeric|between:-180,180',
            'north' => 'required|numeric|between:-90,90|gt:south',
            'east' => 'required|numeric|between:-180,180|gt:west',
        ]);

        return $regions->create($request->user(), $data['name'],
            (float) $data['south'], (float) $data['west'], (float) $data['north'], (float) $data['east'])->toApi();
    }

    public function refreshRegion(Request $request, int $id, RoadRegionService $regions)
    {
        return $regions->refresh($this->region($request, $id))->toApi();
    }

    public function destroyRegion(Request $request, int $id)
    {
        // Chỉ xóa vùng; dữ liệu đường đã tải vẫn giữ (dùng chung cho mọi người).
        $this->region($request, $id)->delete();

        return response()->noContent();
    }

    /** Dữ liệu đường đã lưu của vùng (từng trang 20 ô) để app tải về máy. */
    public function regionTiles(Request $request, int $id)
    {
        $offset = max(0, (int) $request->query('offset', 0));
        [$ty0, $tx0, $ty1, $tx1] = RoadRegionService::range($this->region($request, $id));
        $query = NavRoadTile::whereBetween('ty', [$ty0, $ty1])->whereBetween('tx', [$tx0, $tx1]);
        $total = (clone $query)->count();
        $tiles = $query->orderBy('ty')->orderBy('tx')->offset($offset)->limit(20)->get()
            ->map(fn (NavRoadTile $t) => RoadInfoService::tilePayload($t->ty, $t->tx, $t->data, $t->fetched_at));

        return [
            'tiles' => $tiles,
            'total' => $total,
            'next' => $offset + $tiles->count() < $total ? $offset + $tiles->count() : null,
        ];
    }

    /** Thống kê dữ liệu đường máy chủ đã lưu trong vùng (đường, biển, tốc độ, camera…). */
    public function regionStats(Request $request, int $id, RoadMapService $map)
    {
        $region = $this->region($request, $id);
        set_time_limit(120);
        $key = 'nav:region-stats:'.$region->id.':'.$region->updated_at?->timestamp.':'.$region->tiles_done;

        return ['region' => $region->toApi(), ...Cache::remember($key, now()->addHour(), fn () => $map->stats(RoadRegionService::range($region)))];
    }

    /** Biển báo trong khung bản đồ, từ dữ liệu đường đã lưu (không gọi OpenStreetMap). */
    public function roadMap(Request $request, RoadMapService $map)
    {
        $data = $request->validate([
            'south' => 'required|numeric|between:-90,90',
            'west' => 'required|numeric|between:-180,180',
            'north' => 'required|numeric|between:-90,90|gt:south',
            'east' => 'required|numeric|between:-180,180|gt:west',
        ]);
        if ($data['north'] - $data['south'] > RoadMapService::MAX_SPAN || $data['east'] - $data['west'] > RoadMapService::MAX_SPAN) {
            return response()->json(['message' => 'Khung bản đồ quá lớn — hãy phóng to.'], 422);
        }

        return $map->markers((float) $data['south'], (float) $data['west'], (float) $data['north'], (float) $data['east']);
    }

    private function region(Request $request, int $id): NavRoadRegion
    {
        return NavRoadRegion::where('user_id', $request->user()->id)->findOrFail($id);
    }

    /** Đồng bộ yêu thích + ghi chú (cần đăng nhập). */
    public function sync(Request $request, NavigationSyncService $sync)
    {
        $data = $request->validate([
            'since' => 'nullable|date',
            'favorites' => 'array|max:500',
            'favorites.*.uid' => 'required|string|max:64',
            'favorites.*.updated_at' => 'required|date',
            'favorites.*.deleted' => 'boolean',
            'favorites.*.id' => 'nullable|string|max:300',
            'favorites.*.name' => 'required_unless:favorites.*.deleted,true|nullable|string|max:255',
            'favorites.*.address' => 'nullable|string|max:500',
            'favorites.*.lat' => 'required_unless:favorites.*.deleted,true|nullable|numeric|between:-90,90',
            'favorites.*.lng' => 'required_unless:favorites.*.deleted,true|nullable|numeric|between:-180,180',
            'notes' => 'array|max:500',
            'notes.*.uid' => 'required|string|max:64',
            'notes.*.updated_at' => 'required|date',
            'notes.*.deleted' => 'boolean',
            'notes.*.text' => 'required_unless:notes.*.deleted,true|nullable|string|max:500',
            'notes.*.lat' => 'required_unless:notes.*.deleted,true|nullable|numeric|between:-90,90',
            'notes.*.lng' => 'required_unless:notes.*.deleted,true|nullable|numeric|between:-180,180',
            'notes.*.street' => 'nullable|string|max:255',
            'notes.*.heading' => 'nullable|numeric|between:0,360',
            'notes.*.created_at' => 'nullable|date',
            'signs' => 'array|max:500',
            'signs.*.uid' => 'required|string|max:64',
            'signs.*.updated_at' => 'required|date',
            'signs.*.deleted' => 'boolean',
            'signs.*.code' => 'required_unless:signs.*.deleted,true|nullable|string|max:32|regex:/^[a-z_]+$/',
            'signs.*.value' => 'nullable|string|max:50',
            'signs.*.action' => 'nullable|in:set,hide',
            'signs.*.lat' => 'required_unless:signs.*.deleted,true|nullable|numeric|between:-90,90',
            'signs.*.lng' => 'required_unless:signs.*.deleted,true|nullable|numeric|between:-180,180',
            'signs.*.heading' => 'nullable|numeric|between:0,360',
            'signs.*.street' => 'nullable|string|max:255',
            'signs.*.scope' => 'nullable|in:point,street',
            'signs.*.radius' => 'nullable|integer|between:20,5000',
            'signs.*.hours' => ['nullable', 'string', 'regex:/^\d{2}:\d{2}-\d{2}:\d{2}$/'],
            'signs.*.created_at' => 'nullable|date',
        ]);

        return $sync->sync(
            $request->user(), $data, isset($data['since']) ? Carbon::parse($data['since']) : null,
        );
    }

    /** Tình trạng dịch vụ cho màn Cài đặt: lượt dùng / quota từng khóa Vietmap, AI, dữ liệu đường. */
    public function status(OllamaClient $ollama)
    {
        return [
            'vietmap' => $this->maps->usage(),
            'ai_online' => $ollama->online(),
            'overpass_down' => Cache::has('nav:overpass:down'),
            'saved_tiles' => NavRoadTile::count(),
        ];
    }

    public function aiHealth(OllamaClient $ollama)
    {
        return ['online' => $ollama->online()];
    }

    private function latLng(): array
    {
        return ['lat' => 'required|numeric|between:-90,90', 'lng' => 'required|numeric|between:-180,180'];
    }
}
