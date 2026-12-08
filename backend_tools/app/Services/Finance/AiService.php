<?php

namespace App\Services\Finance;

use App\Http\Middleware\EnsureFamilyMember;
use App\Models\Finance\Family;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;

/**
 * Trợ lý AI qua Ollama: tóm tắt tài chính làm ngữ cảnh, gợi ý theo màn hình, chat, đọc ảnh hóa đơn.
 * Ngữ cảnh / gợi ý cache theo phiên bản dữ liệu gia đình → tự làm mới khi có thao tác ghi.
 */
class AiService
{
    /** Màn hình app → trọng tâm khi gợi ý / trả lời. */
    public const SCREENS = [
        'dashboard' => 'Tổng quan tháng: thu, chi, còn lại, tích lũy, tài sản ròng, khoản sắp đến hạn',
        'transactions' => 'Danh sách giao dịch: thói quen chi tiêu, danh mục chi nhiều, khoản chưa thanh toán',
        'plan' => 'Kế hoạch / ngân sách tháng: danh mục vượt kế hoạch, khoản cố định, mục tiêu tiết kiệm',
        'wallets' => 'Ví, thẻ tín dụng, khoản vay: số dư, dư nợ thẻ, lịch trả nợ, lãi vay',
        'settings' => 'Thiết lập chung: thói quen quản lý tài chính, mục tiêu dài hạn',
        'transaction_form' => 'Đang nhập giao dịch: phân loại đúng danh mục, cân nhắc trước khi chi, ngân sách còn lại',
    ];

    private const SUGGESTION_COUNT = 6;

    public function __construct(private ReportService $reports) {}

    /** Tóm tắt tài chính dạng văn bản ngắn (tiền VND) cho tháng tài chính / thành viên. */
    public function context(Family $family, int $year, int $month, ?int $memberId): string
    {
        $key = sprintf('ai:ctx:%d:%s:%d-%d:%s', $family->id, $this->version($family), $year, $month, $memberId ?? 'all');

        return Cache::remember($key, now()->addMinutes(30), fn () => $this->buildContext($family, $year, $month, $memberId));
    }

    private function buildContext(Family $family, int $year, int $month, ?int $memberId): string
    {
        $d = $this->reports->dashboard($family, $year, $month, $memberId);
        $m = fn ($v) => $v === null ? 'chưa có' : number_format((float) $v, 0, ',', '.').'đ';
        $pair = fn ($node) => 'kế hoạch '.$m(data_get($node, 'planned')).', thực tế '.$m(data_get($node, 'actual'));

        $lines = [];
        $lines[] = sprintf('Tháng tài chính %02d/%d (%s → %s)%s.', $month, $year,
            data_get($d, 'period.start'), data_get($d, 'period.end'), $memberId ? ', dữ liệu của riêng người dùng' : ', dữ liệu cả gia đình');
        $lines[] = 'Hôm nay: '.now()->toDateString().'.';
        $lines[] = 'Thu: '.$pair($d['income'] ?? null).'.';
        $lines[] = 'Chi: '.$pair($d['expense'] ?? null).', chờ thanh toán '.$m(data_get($d, 'expense.pending')).'.';
        $lines[] = 'Còn lại (tiền mặt cuối tháng): '.$pair($d['remaining'] ?? null).'.';
        $lines[] = 'Tích lũy: '.$pair($d['accumulation'] ?? null).'.';
        $nw = $d['net_worth'] ?? [];
        $lines[] = sprintf('Tài sản ròng %s (tiền trong ví %s, tài sản %s, nợ thẻ %s, nợ vay %s).',
            $m($nw['net_worth'] ?? 0), $m($nw['cash_accounts'] ?? 0), $m($nw['assets'] ?? 0),
            $m($nw['card_debt'] ?? 0), $m($nw['loan_debt'] ?? 0));

        $cats = collect(data_get($d, 'by_category.expense.items', []))->take(6)
            ->map(fn ($c) => "{$c['name']} {$m($c['amount'])} ({$c['share']}%)")->implode('; ');
        if ($cats) {
            $lines[] = 'Chi theo danh mục: '.$cats.'.';
        }
        $over = collect($d['over_budget'] ?? [])->take(5)
            ->map(fn ($l) => "{$l['category_name']} vượt {$m($l['actual_amount'] - $l['planned_amount'])}")->implode('; ');
        if ($over) {
            $lines[] = 'Vượt kế hoạch: '.$over.'.';
        }
        $budget = collect($d['expense_lines'] ?? [])->filter(fn ($l) => $l['planned_amount'] > 0)->take(10)
            ->map(fn ($l) => "{$l['category_name']} {$m($l['actual_amount'])}/{$m($l['planned_amount'])}")->implode('; ');
        if ($budget) {
            $lines[] = 'Ngân sách theo danh mục (thực tế/kế hoạch): '.$budget.'.';
        }
        $due = collect(data_get($d, 'due_soon.items', []))->take(5)
            ->map(fn ($i) => ($i['type'] === 'loan' ? 'Vay ' : 'Thẻ ').$i['name'].' '.$m($i['amount']).' hạn '.$i['due_date'].($i['overdue'] ? ' (QUÁ HẠN)' : ''))
            ->implode('; ');
        if ($due) {
            $lines[] = 'Sắp đến hạn: '.$due.'.';
        }
        $unpaid = collect($d['unpaid_expenses'] ?? []);
        if ($unpaid->isNotEmpty()) {
            $lines[] = sprintf('Có %d khoản chi chưa thanh toán, tổng %s.', $unpaid->count(), $m($unpaid->sum('amount')));
        }
        $trend = collect($d['trend'] ?? [])->map(fn ($t) => sprintf('%02d/%d thu %s chi %s', $t['month'], $t['year'], $m($t['income'] ?? 0), $m($t['expense'] ?? 0)))->implode('; ');
        if ($trend) {
            $lines[] = 'Xu hướng: '.$trend.'.';
        }
        $recent = collect($d['recent_transactions'] ?? [])->take(8)->map(function ($t) use ($m) {
            $t = is_array($t) ? $t : $t->toArray();
            $kind = ['income' => 'thu', 'expense' => 'chi'][$t['kind']] ?? $t['kind'];

            return trim("{$t['transaction_date']} {$kind} {$m($t['amount'])} ".($t['category']['name'] ?? '').' '.($t['description'] ?? ''));
        })->implode('; ');
        if ($recent) {
            $lines[] = 'Giao dịch gần đây: '.$recent.'.';
        }

        return implode("\n", $lines);
    }

    /** Gợi ý ngắn theo màn hình: [{message, question}], cache theo dữ liệu. */
    public function suggestions(Family $family, string $screen, int $year, int $month, ?int $memberId, bool $fresh = false): array
    {
        $key = sprintf('ai:sug:%d:%s:%s:%d-%d:%s', $family->id, $this->version($family), $screen, $year, $month, $memberId ?? 'all');
        if (! $fresh && ($cached = Cache::get($key))) {
            return $cached;
        }

        $schema = [
            'type' => 'object',
            'properties' => [
                'suggestions' => [
                    'type' => 'array',
                    'items' => [
                        'type' => 'object',
                        'properties' => ['message' => ['type' => 'string'], 'question' => ['type' => 'string']],
                        'required' => ['message', 'question'],
                    ],
                ],
            ],
            'required' => ['suggestions'],
        ];
        $prompt = "Người dùng đang ở màn hình: ".(self::SCREENS[$screen] ?? $screen).".\n"
            .'Hãy tạo '.self::SUGGESTION_COUNT.' gợi ý ngắn, khác nhau, dựa trên số liệu thật ở trên và phù hợp màn hình này. '
            .'Mỗi gợi ý gồm: "message" — câu nhận xét hoặc câu hỏi gợi mở thật ngắn (tối đa 70 ký tự, có thể kèm 1 emoji) hiển thị trên bong bóng; '
            .'"question" — câu hỏi đầy đủ người dùng sẽ hỏi trợ lý khi bấm vào bong bóng (viết ở ngôi người dùng, ví dụ "Vì sao tháng này mình chi ăn uống nhiều vậy?"). '
            .'Ưu tiên cảnh báo (quá hạn, vượt kế hoạch, còn lại âm), rồi đến cơ hội tiết kiệm, rồi câu hỏi khám phá.';

        $raw = $this->chat([
            ['role' => 'system', 'content' => $this->systemPrompt($family, $year, $month, $memberId, $screen)],
            ['role' => 'user', 'content' => $prompt],
        ], format: $schema, temperature: 0.8);

        $items = collect(json_decode($raw, true)['suggestions'] ?? [])
            ->filter(fn ($s) => is_array($s) && filled($s['message'] ?? null) && filled($s['question'] ?? null))
            ->map(fn ($s) => ['message' => mb_substr(trim($s['message']), 0, 120), 'question' => trim($s['question'])])
            ->take(self::SUGGESTION_COUNT)->values()->all();

        if ($items) {
            Cache::put($key, $items, now()->addMinutes(30));
        }

        return $items;
    }

    /** Trả lời hội thoại. $messages = [{role: user|assistant, content}]. */
    public function reply(Family $family, array $messages, string $screen, int $year, int $month, ?int $memberId): string
    {
        $history = collect($messages)->take(-16)
            ->map(fn ($msg) => ['role' => $msg['role'] === 'assistant' ? 'assistant' : 'user', 'content' => (string) $msg['content']])
            ->values()->all();

        return trim($this->chat([
            ['role' => 'system', 'content' => $this->systemPrompt($family, $year, $month, $memberId, $screen)],
            ...$history,
        ]));
    }

    /**
     * Đọc ảnh hóa đơn: trả số tiền, ngày, nơi bán, danh mục gợi ý (trong danh sách danh mục của gia đình), các dòng hàng.
     */
    public function readReceipt(Family $family, string $imageBase64, string $kind = 'expense'): array
    {
        $cats = $family->categories()->where('type', $kind)->where('is_hidden', false)->ordered()->get(['id', 'name']);
        $schema = [
            'type' => 'object',
            'properties' => [
                'is_receipt' => ['type' => 'boolean'],
                'merchant' => ['type' => ['string', 'null']],
                'date' => ['type' => ['string', 'null'], 'description' => 'YYYY-MM-DD'],
                'total' => ['type' => ['number', 'null']],
                'category_id' => ['type' => ['integer', 'null']],
                'description' => ['type' => ['string', 'null']],
                'items' => [
                    'type' => 'array',
                    'items' => [
                        'type' => 'object',
                        'properties' => ['name' => ['type' => 'string'], 'amount' => ['type' => 'number']],
                        'required' => ['name', 'amount'],
                    ],
                ],
            ],
            'required' => ['is_receipt', 'merchant', 'date', 'total', 'category_id', 'description', 'items'],
        ];
        $prompt = "Đây là ảnh hóa đơn / biên lai / ảnh chụp màn hình chuyển khoản tại Việt Nam. Trích xuất thông tin:\n"
            ."- is_receipt: ảnh có phải hóa đơn/biên lai/giao dịch thanh toán không.\n"
            ."- merchant: tên cửa hàng / người nhận.\n"
            ."- date: ngày giao dịch dạng YYYY-MM-DD (null nếu không thấy). Hôm nay là ".now()->toDateString().".\n"
            ."- total: TỔNG TIỀN phải trả (VND, số nguyên, không dấu chấm phân cách; '120.000' = 120000).\n"
            ."- items: các dòng hàng (tên, thành tiền), tối đa 15 dòng.\n"
            ."- description: nội dung ngắn gọn cho giao dịch (vd \"Siêu thị Co.op - đồ ăn\").\n"
            ."- category_id: chọn id phù hợp nhất trong danh sách danh mục sau (null nếu không chắc):\n"
            .$cats->map(fn ($c) => "  {$c->id}: {$c->name}")->implode("\n");

        $raw = $this->chat([
            ['role' => 'user', 'content' => $prompt, 'images' => [$imageBase64]],
        ], format: $schema, model: config('services.ollama.vision_model'), temperature: 0.1);

        $data = json_decode($raw, true) ?: [];
        $date = $data['date'] ?? null;
        if ($date && ! preg_match('/^\d{4}-\d{2}-\d{2}$/', $date)) {
            $date = null;
        }
        $categoryId = $cats->firstWhere('id', $data['category_id'] ?? null)?->id;

        return [
            'is_receipt' => (bool) ($data['is_receipt'] ?? false),
            'merchant' => $data['merchant'] ?? null,
            'date' => $date,
            'total' => isset($data['total']) && is_numeric($data['total']) && $data['total'] > 0 ? round((float) $data['total']) : null,
            'category_id' => $categoryId,
            'description' => $data['description'] ?? ($data['merchant'] ?? null),
            'items' => collect($data['items'] ?? [])->filter(fn ($i) => is_array($i) && filled($i['name'] ?? null))
                ->map(fn ($i) => ['name' => mb_substr($i['name'], 0, 100), 'amount' => round((float) ($i['amount'] ?? 0))])
                ->take(15)->values()->all(),
        ];
    }

    private function systemPrompt(Family $family, int $year, int $month, ?int $memberId, string $screen): string
    {
        return "Bạn là \"Trợ lý tài chính\" trong ứng dụng quản lý tài chính gia đình \"{$family->name}\". "
            .'Luôn trả lời bằng tiếng Việt, thân thiện, ngắn gọn (tối đa khoảng 150 từ trừ khi được yêu cầu chi tiết), dùng gạch đầu dòng khi liệt kê. '
            .'Chỉ dựa vào số liệu dưới đây; không bịa số. Nếu thiếu dữ liệu hãy nói rõ và gợi ý người dùng nhập thêm trong app. '
            .'Đơn vị tiền là VND, viết dạng 1.250.000đ hoặc 1,25 triệu. '
            ."Thuật ngữ app: \"tháng tài chính\" là tháng tính theo ngày bắt đầu tháng của gia đình; \"Còn lại\" là tiền mặt còn sau thu chi, trả thẻ, trả vay, gửi tích lũy; \"Tích lũy\" là tài sản tiết kiệm/đầu tư.\n\n"
            ."Màn hình hiện tại của người dùng: ".(self::SCREENS[$screen] ?? $screen).".\n\n"
            ."SỐ LIỆU TÀI CHÍNH:\n".$this->context($family, $year, $month, $memberId);
    }

    /** Gọi Ollama /api/chat (không stream), trả nội dung trả lời. */
    private function chat(array $messages, array|string|null $format = null, ?string $model = null, float $temperature = 0.6): string
    {
        $cfg = config('services.ollama');
        $body = [
            'model' => $model ?: $cfg['model'],
            'messages' => $messages,
            'stream' => false,
            'keep_alive' => $cfg['keep_alive'],
            'options' => ['temperature' => $temperature],
        ];
        if ($format !== null) {
            $body['format'] = $format;
        }
        if ($cfg['think'] !== null && $cfg['think'] !== '') {
            $body['think'] = filter_var($cfg['think'], FILTER_VALIDATE_BOOLEAN);
        }

        try {
            $res = Http::timeout($cfg['timeout'])->post(rtrim($cfg['url'], '/').'/api/chat', $body);
        } catch (ConnectionException $e) {
            Log::warning('Ollama không kết nối được', ['error' => $e->getMessage()]);
            abort(503, 'Trợ lý AI đang không khả dụng (không kết nối được Ollama).');
        }
        if (! $res->successful()) {
            Log::warning('Ollama lỗi', ['status' => $res->status(), 'body' => mb_substr($res->body(), 0, 500)]);
            abort(502, 'Trợ lý AI trả lỗi: '.($res->json('error') ?? $res->status()));
        }

        return (string) $res->json('message.content', '');
    }

    private function version(Family $family): string
    {
        return (string) Cache::get(EnsureFamilyMember::versionKey($family->id), '0');
    }
}
