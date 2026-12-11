<?php

namespace App\Services\Navigation;

use Illuminate\Support\Str;

/**
 * Hiểu câu tiếng Việt theo từ khóa khi Ollama không dùng được (máy AI tắt, quá tải, lỗi).
 * Không thông minh bằng AI nhưng đủ cho các lệnh hay dùng: tìm quanh đây, đi tới, ghi chú.
 */
class NavigationRuleParser
{
    /** Từ khóa (không dấu) → nhóm; xét theo thứ tự. */
    private const KEYWORDS = [
        'rest_stop' => ['tram dung nghi', 'dung nghi', 'tram dung chan'],
        'fuel' => ['cay xang', 'tram xang', 'do xang', 'bom xang', 'xang', 'dau diesel', 'nhien lieu'],
        'parking' => ['bai do', 'do xe', 'bai xe', 'gui xe', 'cho do', 'parking'],
        'restaurant' => ['nha hang', 'quan an', 'an com', 'an trua', 'an toi', 'an sang', 'an uong', 'do an'],
        'store' => ['cua hang', 'tap hoa', 'sieu thi', 'tien loi', 'circle k', 'winmart', 'mart'],
    ];

    /** @return array{intent:string,category:?string,query:?string,note:?string,reply:string} */
    public function parse(string $text): array
    {
        $text = trim($text);
        $plain = mb_strtolower(Str::ascii($text));

        if (($note = self::note($text)) !== null) {
            return $note === ''
                ? self::result('chat', reply: 'Bạn muốn ghi chú gì? Ví dụ: "ghi chú đoạn này có ổ gà".')
                : self::result('note', note: $note, reply: "Đã ghi chú: $note.");
        }

        // "đưa tôi đến Hồ Gươm", "chỉ đường tới 120 Trần Duy Hưng", "đi Nội Bài".
        if (preg_match('/^(?:(?:hãy\s+)?(?:đưa|chở|dẫn)\s+(?:tôi|mình|em|anh|chị)\s+|chỉ\s+đường\s+|dẫn\s+đường\s+|tôi\s+muốn\s+)?(?:đi\s+)?(?:đến|tới|về|đi)\s+(.{2,})$/iu', $text, $m)) {
            $dest = trim($m[1], ' .,!?');
            if (! self::category(mb_strtolower(Str::ascii($dest)))) {
                return self::result('destination', query: $dest, reply: "Đây là các kết quả cho \"$dest\".");
            }
        }

        if ($category = self::category($plain)) {
            $label = mb_strtolower(VietmapService::CATEGORIES[$category]['label']);

            return self::result('nearby', category: $category, query: VietmapService::CATEGORIES[$category]['query'], reply: "Đây là các $label gần bạn nhất.");
        }

        // "tìm quán phở gần đây", "nhà thuốc ở đâu" → tìm tự do quanh đây.
        if (preg_match('/\b(tim|gan day|gan nhat|quanh day|o dau|gan toi|xung quanh)\b/', $plain)) {
            $q = preg_replace('/\b(tìm|kiếm|giúp|cho|tôi|mình|giùm|gần\s+đây|gần\s+nhất|gần\s+tôi|quanh\s+đây|xung\s+quanh|ở\s+đâu|nào|có|không|với|hãy)\b/iu', ' ', $text);
            $q = trim(preg_replace('/\s+/u', ' ', $q), ' .,!?');
            if (mb_strlen($q) >= 2) {
                return self::result('nearby', query: $q, reply: "Đây là kết quả \"$q\" gần bạn.");
            }
        }

        return self::result('chat', reply: 'Trợ lý AI đang tạm nghỉ nên tôi chỉ hiểu lệnh ngắn: "cây xăng gần nhất", '
            .'"đi tới Hồ Gươm" hoặc "ghi chú đoạn này có ổ gà".');
    }

    private static function category(string $plain): ?string
    {
        foreach (self::KEYWORDS as $code => $words) {
            foreach ($words as $w) {
                if (preg_match('/\b'.preg_quote($w, '/').'\b/', $plain)) {
                    return $code;
                }
            }
        }

        return null;
    }

    /** Giống Notes.parseCommand bên app: "note / ghi chú giúp tôi đoạn đường này hẹp" → "Hẹp"; không phải lệnh → null. */
    public static function note(string $text): ?string
    {
        $cmd = '/^\s*(?:note|ghi\s*chú|ghi\s*chu|ghi\s*lại|ghi\s*lai|đánh\s*dấu|danh\s*dau|lưu\s*ý|luu\s*y|nhớ\s*giúp|nho\s*giup)'
            .'(?:\s+(?:giúp|giùm|hộ|cho|lại|giup|gium|ho)(?:\s+(?:tôi|mình|em|anh|toi|minh))?)?\s*[:\/\-,]?\s*/iu';
        if (! preg_match($cmd, $text, $m)) {
            return null;
        }
        $rest = mb_substr($text, mb_strlen($m[0]));
        if (preg_match($cmd, $rest, $m2)) {
            $rest = mb_substr($rest, mb_strlen($m2[0]));
        }
        $rest = preg_replace('/^(?:(?:ở\s+|tại\s+)?(?:đoạn\s+đường|đoạn|con\s+đường|đường|chỗ|khúc|vị\s+trí|khu\s+vực)\s+(?:này|đây|nay)|ở\s+đây|tại\s+đây|chỗ\s+này)\s*[:,\-]?\s*/iu', '', trim($rest));
        $rest = preg_replace('/^(?:là|rằng)\s+/iu', '', trim($rest));
        $rest = trim($rest, " \t.,;!?");

        return $rest === '' ? '' : mb_strtoupper(mb_substr($rest, 0, 1)).mb_substr($rest, 1);
    }

    private static function result(string $intent, ?string $category = null, ?string $query = null, ?string $note = null, string $reply = ''): array
    {
        return compact('intent', 'category', 'query', 'note', 'reply');
    }
}
