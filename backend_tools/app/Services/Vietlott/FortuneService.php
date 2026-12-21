<?php

namespace App\Services\Vietlott;

use App\Models\Vietlott\VietlottProfile;
use App\Services\OllamaClient;
use Illuminate\Support\Carbon;

/**
 * Xem bói vui + lập lịch mua vé Vietlott bằng Ollama.
 * Can chi (năm sinh, các ngày tới) được tính sẵn bằng LunarCalendar rồi đưa vào prompt.
 * Lịch AI trả về được kiểm tra lại theo lịch quay thật trước khi lưu.
 */
class FortuneService
{
    public const TZ = 'Asia/Ho_Chi_Minh';

    /**
     * Lịch quay (ISO weekday 1 = Thứ 2 … 7 = CN) và giờ dừng bán vé của từng kỳ.
     * Giờ dừng bán để sớm hơn giờ quay 30 phút cho an toàn.
     */
    public const GAMES = [
        'mega645' => ['name' => 'Mega 6/45', 'days' => [3, 5, 7], 'draws' => [['18:00', '17:30']]],
        'power655' => ['name' => 'Power 6/55', 'days' => [2, 4, 6], 'draws' => [['18:00', '17:30']]],
        'lotto535' => ['name' => 'Lotto 5/35', 'days' => [1, 2, 3, 4, 5, 6, 7], 'draws' => [['13:00', '12:30'], ['21:00', '20:30']]],
    ];

    /** Mua sớm nhất từ giờ này. */
    private const EARLIEST = '06:00';

    public function __construct(private OllamaClient $ollama, private JackpotService $jackpots) {}

    /** Viết một đoạn lời bói về vận may và ngày/giờ hợp mua vé trong 7 ngày tới. */
    public function fortune(VietlottProfile $p, string $name): string
    {
        $system = <<<'TXT'
        Bạn là một thầy xem tử vi vui tính, nói chuyện thân mật bằng tiếng Việt.
        Viết MỘT đoạn lời bói (khoảng 150–250 từ) về vận may tài lộc trong 7 ngày tới của người hỏi,
        dựa vào tuổi can chi, mệnh nạp âm, giới tính, giờ sinh (nếu có) và thông tin âm lịch của các ngày sắp tới
        được cung cấp (can chi, hoàng đạo / hắc đạo, hợp / xung tuổi, Tam nương / Nguyệt kỵ, giờ hoàng đạo).
        Ưu tiên ngày hoàng đạo, hợp tuổi; tránh ngày xung tuổi, Tam nương, Nguyệt kỵ; giờ mua nên là giờ hoàng đạo. Trong đoạn văn, gợi ý vài ngày và khung giờ hợp để mua vé Vietlott — chỉ chọn trong
        các ngày có quay thưởng được liệt kê, nhắc đúng tên loại vé quay ngày đó.
        Yêu cầu: văn phong như lời thầy bói, giàu hình ảnh; dùng đúng can chi đã cho, không tự bịa can chi khác;
        không hứa hẹn chắc chắn trúng; nhắc nhẹ rằng đây là để vui và nên chơi vừa phải.
        Chỉ viết văn xuôi, không markdown, không tiêu đề, không gạch đầu dòng.
        TXT;

        $user = $this->facts($p, $name)."\n\nCác ngày có quay thưởng trong 7 ngày tới:\n"
            .$this->candidateText($this->candidates(7, null, $this->ageChi($p)));

        $text = trim($this->ollama->chat([
            ['role' => 'system', 'content' => $system],
            ['role' => 'user', 'content' => $user],
        ], null, 0.8));
        abort_if($text === '', 502, 'AI không trả lời, hãy thử lại.');

        return $text;
    }

    /**
     * Viết tiếp đoạn lời bói ($fortune — có thể do người dùng tự viết) và lập lịch mua vé.
     *
     * @param  string[]  $games
     * @return array{text: string, schedule: array<int, array<string, string>>}
     */
    public function schedule(VietlottProfile $p, string $name, string $fortune, int $days, array $games, int $max): array
    {
        $candidates = $this->candidates($days, $games, $this->ageChi($p));
        abort_if($candidates === [], 422, 'Không có kỳ quay nào trong khoảng đã chọn.');

        $system = <<<TXT
        Bạn là thầy xem tử vi vui tính, nói tiếng Việt. Người dùng đưa cho bạn một đoạn lời bói (có thể do họ tự viết).
        Nhiệm vụ:
        1. "continuation": viết TIẾP đoạn lời bói đó (khoảng 80–150 từ), giữ nguyên giọng văn và ý của đoạn gốc,
           dẫn dắt sang việc chọn ngày giờ mua vé. Không lặp lại đoạn gốc. Văn xuôi, không markdown.
        2. "schedule": lập lịch mua vé gồm TỐI ĐA {$max} lần mua, bám theo ý của đoạn lời bói.
           Ưu tiên ngày hoàng đạo / hợp tuổi, tránh ngày xung tuổi, Tam nương, Nguyệt kỵ; giờ mua chọn trong giờ hoàng đạo.
           Mỗi lần mua: "date" (YYYY-MM-DD, chỉ chọn trong danh sách ngày được cung cấp), "game" (mã loại vé có
           quay ngày đó), "time" (HH:MM, giờ mua, phải trước giờ dừng bán của kỳ đó), "reason" (một câu ngắn
           giải thích theo can chi / lời bói).
        Không hứa hẹn trúng thưởng. Khuyến khích chơi vừa phải: ít lần mua mà chọn lọc tốt hơn mua dày đặc.
        TXT;

        $user = $this->facts($p, $name)
            ."\n\nĐoạn lời bói:\n\"\"\"\n".$fortune."\n\"\"\"\n\n"
            ."Các ngày có thể mua (mã loại vé: giờ quay, dừng bán trước giờ):\n".$this->candidateText($candidates, true);

        $schema = [
            'type' => 'object',
            'properties' => [
                'continuation' => ['type' => 'string'],
                'schedule' => [
                    'type' => 'array',
                    'items' => [
                        'type' => 'object',
                        'properties' => [
                            'date' => ['type' => 'string'],
                            'game' => ['type' => 'string', 'enum' => array_keys(self::GAMES)],
                            'time' => ['type' => 'string'],
                            'reason' => ['type' => 'string'],
                        ],
                        'required' => ['date', 'game', 'time', 'reason'],
                    ],
                ],
            ],
            'required' => ['continuation', 'schedule'],
        ];

        $raw = $this->ollama->chat([
            ['role' => 'system', 'content' => $system],
            ['role' => 'user', 'content' => $user],
        ], $schema, 0.7);
        $data = json_decode($raw, true);
        abort_unless(is_array($data) && is_string($data['continuation'] ?? null), 502, 'AI trả về dữ liệu không hợp lệ, hãy thử lại.');

        return [
            'text' => trim($data['continuation']),
            'schedule' => $this->validate(is_array($data['schedule'] ?? null) ? $data['schedule'] : [], $candidates, $max),
        ];
    }

    /** Năm âm lịch của ngày sinh (sinh trước Tết thuộc năm âm trước). */
    private function lunarYear(VietlottProfile $p): int
    {
        $b = $p->birth_date;

        return LunarCalendar::solarToLunar((int) $b->year, (int) $b->month, (int) $b->day)[2];
    }

    private function ageChi(VietlottProfile $p): int
    {
        return ($this->lunarYear($p) + 8) % 12;
    }

    /** Thông tin người hỏi đưa vào prompt. */
    private function facts(VietlottProfile $p, string $name): string
    {
        $year = $this->lunarYear($p);
        [$ld, $lm] = LunarCalendar::solarToLunar((int) $p->birth_date->year, (int) $p->birth_date->month, (int) $p->birth_date->day);
        $gender = ['male' => 'Nam', 'female' => 'Nữ'][$p->gender] ?? 'Không nêu';
        $today = Carbon::now(self::TZ);
        $lines = [
            "Người hỏi: {$name}",
            'Ngày sinh: '.$p->birth_date->format('d/m/Y')." dương lịch (âm lịch {$ld}/{$lm}/{$year})",
            'Tuổi: '.LunarCalendar::yearCanChi($year).', mệnh '.LunarCalendar::napAm($year),
            "Giới tính: {$gender}",
        ];
        if ($time = $p->birthTime()) {
            $lines[] = "Giờ sinh: {$time} (".LunarCalendar::hourChi((int) substr($time, 0, 2)).')';
        }
        [$td, $tm, $ty] = LunarCalendar::solarToLunar((int) $today->year, (int) $today->month, (int) $today->day);
        $lines[] = 'Hôm nay: '.LunarCalendar::WEEKDAYS[$today->dayOfWeekIso].', '.$today->format('d/m/Y')
            ." (âm lịch {$td}/{$tm}, ngày ".LunarCalendar::dayCanChi($today).'), năm '.LunarCalendar::yearCanChi($ty);

        return implode("\n", $lines);
    }

    /**
     * Các ngày có quay thưởng từ hôm nay trong $days ngày, bỏ các kỳ hôm nay đã dừng bán.
     *
     * @return array<string, array{date: string, label: string, games: array<string, array<int, array{0: string, 1: string}>>}>
     */
    public function candidates(int $days, ?array $games = null, ?int $ageChi = null): array
    {
        $now = Carbon::now(self::TZ);
        $out = [];
        for ($i = 0; $i < $days; $i++) {
            $d = $now->copy()->startOfDay()->addDays($i);
            $avail = [];
            foreach (self::GAMES as $code => $g) {
                if ($games !== null && ! in_array($code, $games, true)) {
                    continue;
                }
                if (! in_array($d->dayOfWeekIso, $g['days'], true)) {
                    continue;
                }
                $draws = array_values(array_filter(
                    $g['draws'],
                    fn ($dr) => $i > 0 || $now->format('H:i') < $dr[1],
                ));
                if ($draws) {
                    $avail[$code] = $draws;
                }
            }
            if ($avail) {
                $out[$d->toDateString()] = [
                    'date' => $d->toDateString(),
                    'label' => $this->dayLabel($d, $ageChi),
                    'games' => $avail,
                ];
            }
        }

        return $out;
    }

    /** Mô tả ngày: âm lịch, can chi, hoàng đạo / hắc đạo, giờ hoàng đạo, hợp / xung tuổi, Tam nương / Nguyệt kỵ. */
    private function dayLabel(Carbon $d, ?int $ageChi): string
    {
        [$ld, $lm, , $leap] = LunarCalendar::solarToLunar((int) $d->year, (int) $d->month, (int) $d->day);
        $chi = LunarCalendar::dayChiIndex($d);
        [$star, $good] = LunarCalendar::dayStar($lm, $chi);
        $parts = [
            'âm '.$ld.'/'.$lm.($leap ? ' nhuận' : ''),
            'ngày '.LunarCalendar::dayCanChi($d),
            ($good ? 'hoàng đạo' : 'hắc đạo').' ('.$star.')',
        ];
        if ($bad = LunarCalendar::badLunarDay($ld)) {
            $parts[] = 'ngày '.$bad.' (kỵ)';
        }
        if ($ageChi !== null && ($rel = LunarCalendar::ageRelation($chi, $ageChi))) {
            $parts[] = $rel;
        }
        $parts[] = 'giờ hoàng đạo: '.implode(', ', LunarCalendar::goodHours($chi));

        return LunarCalendar::WEEKDAYS[$d->dayOfWeekIso].' '.$d->format('d/m').' ('.implode('; ', $parts).')';
    }

    private function candidateText(array $candidates, bool $withCodes = false): string
    {
        $jp = collect(array_keys(self::GAMES))->mapWithKeys(fn ($g) => [$g => $this->jackpots->describe($g)]);
        $lines = collect($candidates)->map(function ($c) use ($withCodes) {
            $games = collect($c['games'])->map(function ($draws, $code) use ($withCodes) {
                $times = collect($draws)->map(fn ($d) => $withCodes ? "{$d[0]} (dừng bán {$d[1]})" : $d[0])->implode(', ');

                return ($withCodes ? "{$code} = " : '').self::GAMES[$code]['name']." quay {$times}";
            })->implode('; ');

            return "- {$c['date']}: {$c['label']} — {$games}";
        })->implode("\n");
        $jpText = $jp->filter()->map(fn ($d, $g) => '- '.self::GAMES[$g]['name'].": {$d}")->implode("\n");

        return $lines.($jpText !== '' ? "\n\nGiá trị Jackpot (Jackpot càng lớn càng đáng mua, ưu tiên loại vé đang tích lũy cao):\n".$jpText : '');
    }

    /** Giữ các lần mua hợp lệ theo lịch quay thật; chỉnh giờ về trước giờ dừng bán. */
    private function validate(array $items, array $candidates, int $max): array
    {
        $now = Carbon::now(self::TZ);
        $out = [];
        foreach ($items as $it) {
            if (! is_array($it)) {
                continue;
            }
            $date = (string) ($it['date'] ?? '');
            $game = (string) ($it['game'] ?? '');
            $draws = $candidates[$date]['games'][$game] ?? null;
            if (! $draws) {
                continue;
            }
            $time = (string) ($it['time'] ?? '');
            if (! preg_match('/^([01]\d|2[0-3]):[0-5]\d$/', $time)) {
                $time = '09:00';
            }
            $time = max($time, self::EARLIEST);
            // Kỳ quay ứng với giờ mua: kỳ đầu tiên còn bán tại giờ đó; quá giờ thì dời về hạn chót của kỳ cuối.
            $draw = collect($draws)->first(fn ($d) => $time <= $d[1]);
            if (! $draw) {
                $draw = end($draws);
                $time = $draw[1];
            }
            if ($date === $now->toDateString() && $time <= $now->format('H:i')) {
                continue;
            }
            $key = "{$date}|{$game}|{$draw[0]}";
            $out[$key] ??= [
                'date' => $date,
                'time' => $time,
                'game' => $game,
                'draw_time' => $draw[0],
                'reason' => mb_substr(trim((string) ($it['reason'] ?? '')), 0, 300),
            ];
        }
        $out = array_values($out);
        usort($out, fn ($a, $b) => [$a['date'], $a['time']] <=> [$b['date'], $b['time']]);

        return array_slice($out, 0, $max);
    }
}
