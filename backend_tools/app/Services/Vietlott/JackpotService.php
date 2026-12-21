<?php

namespace App\Services\Vietlott;

use App\Models\Vietlott\VietlottJackpot;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;

/**
 * Theo dõi giá trị Jackpot: đọc trang kết quả vietlott.vn (giá trị giải lớn nhất + số người trúng của kỳ),
 * lưu vào vietlott_jackpots. Không ai trúng → kỳ sau tích lũy tiếp từ giá trị này; có người trúng → về khởi điểm.
 */
class JackpotService
{
    /** Mã loại hình của app → mã trang kết quả trên vietlott.vn. */
    public const PAGES = ['mega645' => '645', 'power655' => '655', 'lotto535' => '535'];

    private const URL = 'https://vietlott.vn/vi/trung-thuong/ket-qua-trung-thuong/';

    /** Làm mới kỳ mới nhất của mọi loại hình, tối đa 20 phút / lần (gọi được từ request). */
    public function refreshIfStale(): void
    {
        foreach (array_keys(self::PAGES) as $game) {
            Cache::remember("vietlott_jackpot_fetch_{$game}", now()->addMinutes(20), function () use ($game) {
                $this->fetchAndStore($game);

                return true;
            });
        }
    }

    /** Tải một kỳ ($drawId null = kỳ mới nhất) rồi lưu. Trả về bản ghi, null nếu lỗi. */
    public function fetchAndStore(string $game, ?int $drawId = null): ?VietlottJackpot
    {
        $data = $this->fetch($game, $drawId);
        if (! $data) {
            return null;
        }

        return VietlottJackpot::updateOrCreate(
            ['game' => $game, 'draw_id' => $data['draw_id']],
            collect($data)->except('draw_id')->all(),
        );
    }

    /**
     * Nạp lịch sử: lùi từ kỳ mới nhất $count kỳ, bỏ qua kỳ đã có. Nghỉ giữa các lần tải để không làm phiền trang.
     *
     * @return int số kỳ đã lưu thêm
     */
    public function backfill(string $game, int $count, ?callable $log = null): int
    {
        $latest = $this->fetchAndStore($game);
        if (! $latest) {
            return 0;
        }
        $have = VietlottJackpot::where('game', $game)->pluck('draw_id')->flip();
        $saved = 0;
        for ($id = $latest->draw_id - 1; $id > max(0, $latest->draw_id - $count); $id--) {
            if ($have->has($id)) {
                continue;
            }
            usleep(400_000);
            if ($this->fetchAndStore($game, $id)) {
                $saved++;
                $log && $log("{$game} #{$id}");
            }
        }

        return $saved;
    }

    /**
     * Lịch sử + kỳ mới nhất của từng loại hình (cho app).
     *
     * @return array<string, array{latest: ?array, history: list<array>}>
     */
    public function summary(int $history = 60): array
    {
        $out = [];
        foreach (array_keys(self::PAGES) as $game) {
            $rows = VietlottJackpot::where('game', $game)->orderByDesc('draw_id')->limit($history)->get()->reverse()->values();
            $out[$game] = [
                'latest' => $rows->last()?->toApi(),
                'history' => $rows->map->toApi()->all(),
            ];
        }

        return $out;
    }

    /** Một dòng mô tả Jackpot hiện tại cho prompt AI (null nếu chưa có dữ liệu). */
    public function describe(string $game): ?string
    {
        $j = VietlottJackpot::where('game', $game)->orderByDesc('draw_id')->first();
        if (! $j) {
            return null;
        }
        $v = number_format($j->jackpot / 1e9, 1, ',', '.').' tỷ';

        return $j->winners === 0
            ? "Jackpot kỳ trước {$v}, không ai trúng → kỳ tới tích lũy cao hơn"
            : "Jackpot kỳ trước {$v} đã có người trúng → kỳ tới về mức khởi điểm";
    }

    /** @return array{draw_id: int, draw_date: string, jackpot: int, jackpot2: ?int, winners: ?int, winners2: ?int}|null */
    private function fetch(string $game, ?int $drawId): ?array
    {
        $url = self::URL.self::PAGES[$game].($drawId ? '?id='.sprintf('%05d', $drawId).'&nocatche=1' : '');
        try {
            $res = Http::timeout(20)->withUserAgent('Mozilla/5.0 (compatible; pvdk-tools)')->get($url);
        } catch (ConnectionException $e) {
            Log::warning('Vietlott: không tải được trang kết quả', ['url' => $url, 'error' => $e->getMessage()]);

            return null;
        }
        if (! $res->successful()) {
            Log::warning('Vietlott: trang kết quả lỗi', ['url' => $url, 'status' => $res->status()]);

            return null;
        }

        return self::parse($res->body());
    }

    /** Đọc mã kỳ, ngày quay và bảng giải từ HTML trang kết quả. */
    public static function parse(string $html): ?array
    {
        if (! preg_match('~Kỳ quay thưởng\s*<b>#(\d+)</b>\s*ngày\s*<b>(\d{2})/(\d{2})/(\d{4})</b>~u', $html, $m)) {
            return null;
        }
        $text = preg_replace('~<(script|style)\b.*?</\1>~is', ' ', $html);
        $text = html_entity_decode(strip_tags($text), ENT_QUOTES | ENT_HTML5, 'UTF-8');
        $text = preg_replace('~\s+~u', ' ', $text);
        $table = mb_substr($text, (int) mb_strpos($text, 'Giải thưởng Kết quả'));

        // Dòng giải: tên, các ô "O" (có thể kèm "|" hoặc "+"), số lượng giải, giá trị giải.
        $prizes = [];
        preg_match_all('~(Jackpot 1|Jackpot 2|Jackpot|Giải Độc Đắc)\s+[O|+\s]+?\s(\d[\d.]*)\s+(\d{1,3}(?:\.\d{3})+)~u', $table, $rows, PREG_SET_ORDER);
        foreach ($rows as $r) {
            $prizes[$r[1]] ??= ['winners' => (int) str_replace('.', '', $r[2]), 'value' => (int) str_replace('.', '', $r[3])];
        }
        $main = $prizes['Jackpot 1'] ?? $prizes['Jackpot'] ?? $prizes['Giải Độc Đắc'] ?? null;
        if (! $main || $main['value'] <= 0) {
            return null;
        }
        $second = $prizes['Jackpot 2'] ?? null;

        return [
            'draw_id' => (int) $m[1],
            'draw_date' => "{$m[4]}-{$m[3]}-{$m[2]}",
            'jackpot' => $main['value'],
            'jackpot2' => $second['value'] ?? null,
            'winners' => $main['winners'],
            'winners2' => $second['winners'] ?? null,
        ];
    }
}
