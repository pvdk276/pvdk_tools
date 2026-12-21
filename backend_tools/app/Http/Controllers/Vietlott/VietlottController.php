<?php

namespace App\Http\Controllers\Vietlott;

use App\Http\Controllers\Controller;
use App\Models\Vietlott\VietlottProfile;
use App\Services\OllamaClient;
use App\Services\Vietlott\FortuneService;
use App\Services\Vietlott\JackpotService;
use App\Services\Vietlott\VietlottSyncService;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Validation\Rule;

/**
 * API cho app_vietlot: hồ sơ tử vi, lời bói (AI viết hoặc người dùng tự sửa) và lịch mua vé.
 * Nội dung mang tính giải trí.
 */
class VietlottController extends Controller
{
    public function profile(Request $request, OllamaClient $ollama)
    {
        return [
            'profile' => $this->find($request)?->toApi(),
            'ai_online' => $ollama->online(),
        ];
    }

    public function updateProfile(Request $request)
    {
        $data = $request->validate([
            'birth_date' => 'required|date|before:today|after:1900-01-01',
            'birth_time' => 'nullable|date_format:H:i',
            'gender' => ['required', Rule::in(['male', 'female', 'other'])],
        ]);
        $p = VietlottProfile::firstOrNew(['user_id' => $request->user()->id]);
        $p->fill($data);
        $p->user_id = $request->user()->id;
        $p->save();

        return ['profile' => $p->toApi()];
    }

    /** AI viết lời bói mới. */
    public function generateFortune(Request $request, FortuneService $fortune)
    {
        $p = $this->require($request);
        set_time_limit(180);
        $p->fortune_text = $fortune->fortune($p, $request->user()->name);
        $p->fortune_custom = false;
        $p->fortune_at = now();
        $p->save();

        return ['profile' => $p->toApi()];
    }

    /** Người dùng sửa hoặc thay đoạn lời bói bằng đoạn của mình. */
    public function saveFortune(Request $request)
    {
        $data = $request->validate(['text' => 'required|string|min:10|max:4000']);
        $p = $this->require($request);
        $p->fortune_text = trim($data['text']);
        $p->fortune_custom = true;
        $p->fortune_at = now();
        $p->save();

        return ['profile' => $p->toApi()];
    }

    /** AI viết tiếp đoạn lời bói hiện tại rồi lập lịch mua vé. */
    public function generateSchedule(Request $request, FortuneService $fortune)
    {
        $data = $request->validate([
            'days' => 'required|integer|in:7,14,30',
            'games' => 'required|array|min:1',
            'games.*' => ['string', Rule::in(array_keys(FortuneService::GAMES))],
            'max' => 'nullable|integer|between:1,15',
        ]);
        $p = $this->require($request);
        abort_if(blank($p->fortune_text), 422, 'Hãy xem bói hoặc nhập đoạn lời bói trước.');
        set_time_limit(180);

        $res = $fortune->schedule(
            $p,
            $request->user()->name,
            $p->fortune_text,
            (int) $data['days'],
            array_values(array_unique($data['games'])),
            (int) ($data['max'] ?? max(2, intdiv((int) $data['days'], 3))),
        );
        $p->schedule_text = $res['text'];
        $p->schedule = $res['schedule'];
        $p->schedule_at = now();
        $p->save();

        return ['profile' => $p->toApi()];
    }

    /** Đồng bộ Ví vé + sự kiện lịch giữa các máy (xem VietlottSyncService). */
    public function sync(Request $request, VietlottSyncService $sync)
    {
        $data = $request->validate([
            'since' => 'nullable|date',
            'tickets' => 'array|max:1000',
            'tickets.*.uid' => 'required|string|max:64',
            'tickets.*.updated_at' => 'required|date',
            'tickets.*.deleted' => 'boolean',
            'tickets.*.game' => ['required_unless:tickets.*.deleted,true', 'nullable', Rule::in(array_keys(FortuneService::GAMES))],
            'tickets.*.draw' => 'required_unless:tickets.*.deleted,true|nullable|integer|min:1',
            'tickets.*.numbers' => 'required_unless:tickets.*.deleted,true|nullable|array|min:5|max:6',
            'tickets.*.numbers.*' => 'integer|between:1,55',
            'tickets.*.special' => 'nullable|integer|between:1,55',
            'tickets.*.seen' => 'boolean',
            'tickets.*.created_at' => 'nullable|date',
            'events' => 'array|max:1000',
            'events.*.uid' => 'required|string|max:64',
            'events.*.updated_at' => 'required|date',
            'events.*.deleted' => 'boolean',
            'events.*.date' => 'required_unless:events.*.deleted,true|nullable|date_format:Y-m-d',
            'events.*.title' => 'required_unless:events.*.deleted,true|nullable|string|max:255',
            'events.*.time' => 'nullable|integer|between:0,1439',
            'events.*.note' => 'nullable|string|max:1000',
            'events.*.remind' => 'boolean',
        ]);

        return $sync->sync(
            $request->user(),
            ['tickets' => $data['tickets'] ?? [], 'events' => $data['events'] ?? []],
            isset($data['since']) ? Carbon::parse($data['since']) : null,
        );
    }

    /** Giá trị Jackpot kỳ gần nhất + lịch sử (dữ liệu công khai, không cần đăng nhập). */
    public function jackpots(JackpotService $jackpots)
    {
        $jackpots->refreshIfStale();

        return ['games' => $jackpots->summary()];
    }

    private function find(Request $request): ?VietlottProfile
    {
        return VietlottProfile::where('user_id', $request->user()->id)->first();
    }

    private function require(Request $request): VietlottProfile
    {
        $p = $this->find($request);
        abort_unless($p, 422, 'Hãy nhập ngày sinh và giới tính trước.');

        return $p;
    }
}
