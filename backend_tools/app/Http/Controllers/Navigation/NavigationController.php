<?php

namespace App\Http\Controllers\Navigation;

use App\Http\Controllers\Controller;
use App\Services\Navigation\NavigationAiService;
use App\Services\Navigation\NavigationSyncService;
use App\Services\Navigation\RoadInfoService;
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
