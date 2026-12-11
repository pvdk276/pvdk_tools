<?php

namespace App\Services\Navigation;

use App\Services\OllamaClient;

/**
 * Trợ lý dẫn đường: hiểu câu hỏi tiếng Việt (gõ hoặc nói) → ý định + từ khóa,
 * rồi máy chủ tự tìm địa điểm qua Vietmap để app hiện danh sách / mở chỉ đường ngay.
 */
class NavigationAiService
{
    public function __construct(private OllamaClient $ollama, private VietmapService $maps) {}

    /**
     * @param  list<array{role:string,content:string}>  $messages
     * @return array{reply:string,intent:string,category:?string,query:?string,places:array}
     */
    public function reply(array $messages, ?float $lat, ?float $lng): array
    {
        $categories = collect(VietmapService::CATEGORIES)
            ->map(fn ($c, $k) => "- $k: {$c['label']}")->implode("\n");
        $hasLocation = $lat !== null && $lng !== null;

        $system = <<<TXT
Bạn là trợ lý dẫn đường trong ô tô, nói tiếng Việt, trả lời NGẮN (tối đa 2 câu) vì người dùng đang lái xe.
Người dùng có thể gõ hoặc nói, câu có thể thiếu dấu, viết tắt hoặc sai chính tả (vd "cay xang gan nhat", "cho do xe", "quan pho").
Hãy xác định ý định và trả về JSON:
- intent:
  - "nearby": tìm loại địa điểm quanh vị trí hiện tại (cây xăng, chỗ đỗ xe, quán ăn, cà phê, ATM, cửa hàng, nhà thuốc...).
  - "destination": muốn đi tới một địa điểm/địa chỉ cụ thể có tên (vd "đưa tôi đến Hồ Gươm", "chỉ đường tới 120 Trần Duy Hưng").
  - "chat": câu hỏi khác (chào hỏi, hỏi cách dùng app...). Chỉ trả lời, không tìm kiếm.
- category: với "nearby", nếu khớp một nhóm có sẵn thì ghi mã nhóm, ngược lại để null:
{$categories}
- query: từ khóa tìm kiếm tiếng Việt CÓ DẤU, ngắn gọn (vd "cây xăng", "bãi đỗ xe", "quán phở", "cà phê", "Hồ Gươm", "120 Trần Duy Hưng Hà Nội"). Với "chat" để null.
- reply: câu trả lời ngắn, thân thiện, vd "Đây là các cây xăng gần bạn nhất." Không bịa tên địa điểm hay khoảng cách.
TXT;
        if (! $hasLocation) {
            $system .= "\nApp CHƯA có vị trí hiện tại: nếu người dùng tìm quanh đây, nhắc họ bật định vị.";
        }

        $schema = [
            'type' => 'object',
            'properties' => [
                'intent' => ['type' => 'string', 'enum' => ['nearby', 'destination', 'chat']],
                'category' => ['type' => ['string', 'null'], 'enum' => [...array_keys(VietmapService::CATEGORIES), null]],
                'query' => ['type' => ['string', 'null']],
                'reply' => ['type' => 'string'],
            ],
            'required' => ['intent', 'category', 'query', 'reply'],
        ];

        $history = collect($messages)->take(-10)
            ->map(fn ($m) => ['role' => $m['role'] === 'assistant' ? 'assistant' : 'user', 'content' => (string) $m['content']])
            ->values()->all();

        $raw = $this->ollama->chat([['role' => 'system', 'content' => $system], ...$history], $schema, 0.2);
        $data = json_decode($raw, true);
        if (! is_array($data)) {
            return ['reply' => 'Xin lỗi, tôi chưa hiểu. Bạn nói lại giúp tôi nhé?', 'intent' => 'chat', 'category' => null, 'query' => null, 'places' => []];
        }

        $intent = in_array($data['intent'] ?? null, ['nearby', 'destination', 'chat'], true) ? $data['intent'] : 'chat';
        $category = isset(VietmapService::CATEGORIES[$data['category'] ?? '']) ? $data['category'] : null;
        $query = trim((string) ($data['query'] ?? '')) ?: ($category ? VietmapService::CATEGORIES[$category]['query'] : null);
        $reply = trim((string) ($data['reply'] ?? ''));

        $places = [];
        if ($intent === 'nearby' && $query && $hasLocation) {
            $places = array_slice($this->maps->nearby($query, $lat, $lng, 5000), 0, 8);
        } elseif ($intent === 'destination' && $query) {
            $places = $this->destination($query, $lat, $lng);
        }

        if ($intent !== 'chat' && ! $places) {
            $reply = $intent === 'nearby' && ! $hasLocation
                ? 'Bạn bật định vị để tôi tìm quanh vị trí hiện tại nhé.'
                : "Tôi không tìm thấy kết quả cho \"$query\". Bạn thử nói rõ hơn nhé.";
        }

        return compact('reply', 'intent', 'category', 'query', 'places');
    }

    /** Địa điểm cụ thể: lấy 3 gợi ý đầu và tra tọa độ. */
    private function destination(string $query, ?float $lat, ?float $lng): array
    {
        $out = [];
        foreach (array_slice($this->maps->autocomplete($query, $lat, $lng), 0, 3) as $s) {
            $p = $this->maps->place($s['id']);
            if (! $p) {
                continue;
            }
            $p['name'] = $s['name'] ?: $p['name'];
            $p['address'] = $s['address'] ?: $p['address'];
            if ($lat !== null && $lng !== null) {
                $p['distance_m'] = (int) round(VietmapService::distance($lat, $lng, $p['lat'], $p['lng']));
            }
            $out[] = $p;
        }

        return $out;
    }
}
