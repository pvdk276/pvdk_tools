<?php

namespace App\Services\Finance;

use App\Http\Middleware\EnsureFamilyMember;
use App\Models\Finance\Family;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;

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
        'timeline' => 'Timeline theo năm: so sánh kế hoạch và thực tế từng tháng, nhận xét tháng này, tháng sau và các tháng có biến động lớn',
    ];

    /**
     * Hành động app làm được khi người dùng bấm gợi ý / nút dưới câu trả lời.
     * App chỉ mở màn hình hoặc form điền sẵn, người dùng tự bấm Lưu (AI không tự ghi dữ liệu).
     */
    public const ACTIONS = [
        'none' => 'không làm gì, chỉ hỏi thêm trợ lý',
        'add_expense' => 'mở form thêm khoản chi (có thể điền sẵn amount, category_id, description)',
        'add_income' => 'mở form thêm khoản thu (có thể điền sẵn amount, category_id, description)',
        'quick_add' => 'mở ô "Ghi nhanh": người dùng gõ một câu như "trưa ăn phở 50k" để ghi thu/chi',
        'open_plan' => 'mở màn Kế hoạch tháng (đặt ngân sách, khoản cố định)',
        'open_timeline' => 'mở Timeline theo năm (xem kế hoạch / thực tế các tháng)',
        'open_wallets' => 'mở màn Ví & Nợ (ví, thẻ tín dụng, khoản vay)',
        'open_transactions' => 'mở danh sách giao dịch',
        'open_dashboard' => 'mở màn Tổng quan',
        'setup' => 'mở trình thiết lập ban đầu (ngày nhận lương, thu nhập, số tiền đang có, chi cố định)',
    ];

    /**
     * Hành động GHI DỮ LIỆU trong chat: app hiện thẻ xác nhận, chỉ ghi khi người dùng bấm "Đúng, ghi luôn".
     * Không dùng cho gợi ý trên bong bóng.
     */
    public const RECORD_ACTIONS = [
        'create_transaction' => 'ghi một khoản chi / thu / chuyển tiền: kind (expense|income|transfer), amount, description, category_id (thu/chi), account_id (tài khoản nguồn / nhận tiền), to_account_id (chỉ chuyển tiền), card_id (chỉ khi chi bằng thẻ tín dụng), date (YYYY-MM-DD, bỏ trống = hôm nay)',
        'set_budget' => 'đặt ngân sách tháng này cho một danh mục chi: category_id, amount',
        'create_recurring' => 'tạo khoản thu / chi cố định hằng tháng (lương, tiền nhà, học phí…): kind (expense|income), amount, description (tên khoản), category_id, account_id, day_of_month',
    ];

    private const SUGGESTION_COUNT = 6;

    public function __construct(private ReportService $reports, private AiHabitService $habits) {}

    /**
     * Gợi ý theo thói quen của người đang dùng (bảng ai_habits), chỉ giữ id còn tồn tại:
     * {category_id?, payment_method?, account_id?, card_id?}.
     */
    private function habitSuggestion(Family $family, string $kind, string $source, ?string $text, $cats, $accounts, $cards): array
    {
        $h = $this->habits->suggest($family, auth()->id(), $kind, $source, $text);
        $out = [
            'category_id' => $cats->where('type', $kind)->firstWhere('id', $h['category_id'] ?? null)?->id,
            'payment_method' => $kind === 'expense' ? ($h['payment_method'] ?? null) : null,
            'account_id' => $accounts->firstWhere('id', $h['financial_account_id'] ?? null)?->id,
            'card_id' => $cards->firstWhere('id', $h['credit_card_id'] ?? null)?->id,
        ];
        if ($out['payment_method'] === 'credit_card' && ! $out['card_id']) {
            $out['card_id'] = $cards->first()?->id;
            if (! $out['card_id']) {
                $out['payment_method'] = null;
            }
        }

        return array_filter($out, fn ($v) => $v !== null);
    }

    /**
     * Gợi ý mặc định cho form nhập tay (giao dịch, khoản cố định, kế hoạch) theo thói quen của người đang dùng.
     * Không gọi model.
     */
    public function habitDefaults(Family $family, string $kind, ?string $text): array
    {
        return $this->habitSuggestion(
            $family, $kind, AiHabitService::MANUAL, $text,
            $family->categories()->where('is_hidden', false)->get(['id', 'name', 'type']),
            $family->accounts()->where('status', 'active')->get(['id', 'name', 'type']),
            $family->creditCards()->get(['id', 'card_name']),
        );
    }

    /** Dòng thói quen cho prompt (rỗng nếu chưa có). */
    private function habitPrompt(Family $family): string
    {
        $hints = $this->habits->hints($family, auth()->id());

        return $hints->isEmpty() ? '' : "\nTHÓI QUEN của người dùng (từ khóa nội dung → lựa chọn hay dùng; ưu tiên khi nội dung khớp): "
            .$hints->implode('; ');
    }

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
                        'properties' => [
                            'message' => ['type' => 'string'],
                            'question' => ['type' => 'string'],
                            'action' => ['type' => 'string', 'enum' => array_keys(self::ACTIONS)],
                        ],
                        'required' => ['message', 'question', 'action'],
                    ],
                ],
            ],
            'required' => ['suggestions'],
        ];
        $prompt = 'Người dùng đang ở màn hình: '.(self::SCREENS[$screen] ?? $screen).".\n"
            .'Hãy tạo '.self::SUGGESTION_COUNT.' gợi ý ngắn, khác nhau, dựa trên số liệu thật ở trên và phù hợp màn hình này. '
            .'Người dùng có thể chưa có kiến thức tài chính: dùng lời lẽ đời thường, tránh thuật ngữ. '
            .'Mỗi gợi ý gồm: "message" — câu nhận xét hoặc câu hỏi gợi mở thật ngắn (tối đa 70 ký tự, có thể kèm 1 emoji) hiển thị trên bong bóng; '
            .'"question" — câu hỏi đầy đủ người dùng sẽ hỏi trợ lý khi bấm vào bong bóng (viết ở ngôi người dùng, ví dụ "Vì sao tháng này mình chi ăn uống nhiều vậy?"); '
            .'"action" — việc app làm khi bấm (chọn "none" nếu chỉ cần trò chuyện): '.$this->actionList().'. '
            .'Ưu tiên cảnh báo (quá hạn, vượt kế hoạch, còn lại âm), rồi đến việc cần làm (chưa có kế hoạch, chưa ghi chi tiêu), rồi cơ hội tiết kiệm, rồi câu hỏi khám phá.';

        $raw = $this->chat([
            ['role' => 'system', 'content' => $this->systemPrompt($family, $year, $month, $memberId, $screen)],
            ['role' => 'user', 'content' => $prompt],
        ], format: $schema, temperature: 0.8);

        $items = collect(json_decode($raw, true)['suggestions'] ?? [])
            ->filter(fn ($s) => is_array($s) && filled($s['message'] ?? null) && filled($s['question'] ?? null))
            ->map(fn ($s) => [
                'message' => mb_substr(trim($s['message']), 0, 120),
                'question' => trim($s['question']),
                'action' => array_key_exists($s['action'] ?? '', self::ACTIONS) ? $s['action'] : 'none',
            ])
            ->take(self::SUGGESTION_COUNT)->values()->all();

        if ($items) {
            Cache::put($key, $items, now()->addMinutes(30));
        }

        return $items;
    }

    /**
     * Trả lời hội thoại kèm nút hành động. $messages = [{role: user|assistant, content}].
     *
     * @return array{reply: string, actions: list<array>}
     */
    public function reply(Family $family, array $messages, string $screen, int $year, int $month, ?int $memberId): array
    {
        $history = collect($messages)->take(-16)
            ->map(fn ($msg) => ['role' => $msg['role'] === 'assistant' ? 'assistant' : 'user', 'content' => (string) $msg['content']])
            ->values()->all();

        $cats = $family->categories()->where('is_hidden', false)->ordered()->get(['id', 'name', 'type']);
        $accounts = $family->accounts()->where('status', 'active')->orderBy('id')->get(['id', 'name', 'type']);
        $cards = $family->creditCards()->get(['id', 'card_name']);
        $types = [...array_keys(self::ACTIONS), ...array_keys(self::RECORD_ACTIONS)];
        $schema = [
            'type' => 'object',
            'properties' => [
                'reply' => ['type' => 'string'],
                'actions' => [
                    'type' => 'array',
                    'items' => [
                        'type' => 'object',
                        'properties' => [
                            'type' => ['type' => 'string', 'enum' => $types],
                            'label' => ['type' => 'string'],
                            'kind' => ['type' => ['string', 'null'], 'enum' => ['expense', 'income', 'transfer', null]],
                            'amount' => ['type' => ['number', 'null']],
                            'category_id' => ['type' => ['integer', 'null']],
                            'description' => ['type' => ['string', 'null']],
                            'account_id' => ['type' => ['integer', 'null']],
                            'to_account_id' => ['type' => ['integer', 'null']],
                            'card_id' => ['type' => ['integer', 'null']],
                            'date' => ['type' => ['string', 'null']],
                            'day_of_month' => ['type' => ['integer', 'null']],
                        ],
                        'required' => ['type', 'label'],
                    ],
                ],
            ],
            'required' => ['reply', 'actions'],
        ];
        // Tài khoản mặc định: theo thói quen ghi bằng chat của người dùng, chưa có thì tiền mặt.
        $default = $accounts->firstWhere('id', $this->habitSuggestion($family, 'expense', 'chat', null, $cats, $accounts, $cards)['account_id'] ?? null)
            ?? $this->defaultAccount($accounts);
        $records = collect(self::RECORD_ACTIONS)->map(fn ($d, $k) => "$k = $d")->implode('; ');
        $guide = "\n\nĐỊNH DẠNG TRẢ LỜI: JSON {\"reply\": nội dung trả lời (markdown đơn giản), \"actions\": tối đa 2 nút}.\n"
            .'1) KHI NGƯỜI DÙNG KỂ / YÊU CẦU GHI MỘT KHOẢN TIỀN (vd "chi 10k cho đi chợ", "nhận lương 15tr", "chuyển 2tr từ tiền mặt sang ngân hàng", '
            .'"đặt ngân sách ăn uống 3tr", "tiền nhà 5tr mỗi tháng"): reply là MỘT câu hỏi xác nhận ngắn nêu đủ số tiền, nội dung, danh mục và tài khoản, '
            .'ví dụ "Có phải bạn chi 10.000đ cho đi chợ (Ăn uống) từ Tiền mặt không?"; actions gồm ĐÚNG 1 nút ghi dữ liệu: '.$records.'. '
            .'Không nói tài khoản thì dùng tài khoản mặc định'.($default ? " ({$default->id}={$default->name})" : '').'. '
            .'Không được nói là đã ghi — app sẽ hỏi người dùng bấm Đồng ý rồi mới ghi. Nếu người dùng sửa lại (vd "không, từ ngân hàng") thì hỏi xác nhận lại với thông tin mới.'."\n"
            .'2) Các trường hợp khác: thêm nút mở màn hình khi một bước tiếp theo giúp ích: '.$this->actionList().'. '
            .'Mỗi nút có label (chữ trên nút, tối đa 30 ký tự). Không cần nút thì để actions rỗng.'
            ."\nDanh mục chi: ".$cats->where('type', 'expense')->map(fn ($c) => "{$c->id}={$c->name}")->implode(', ')
            ."\nDanh mục thu: ".$cats->where('type', 'income')->map(fn ($c) => "{$c->id}={$c->name}")->implode(', ')
            ."\nTài khoản: ".$accounts->map(fn ($a) => "{$a->id}={$a->name} (".(['cash' => 'tiền mặt', 'bank' => 'ngân hàng', 'ewallet' => 'ví điện tử'][$a->type] ?? $a->type).')')->implode(', ')
            .($cards->isNotEmpty() ? "\nThẻ tín dụng: ".$cards->map(fn ($c) => "{$c->id}={$c->card_name}")->implode(', ') : '')
            .$this->habitPrompt($family);

        $raw = $this->chat([
            ['role' => 'system', 'content' => $this->systemPrompt($family, $year, $month, $memberId, $screen).$guide],
            ...$history,
        ], format: $schema);

        $data = json_decode($raw, true);
        if (! is_array($data) || ! is_string($data['reply'] ?? null)) {
            // JSON bị cắt / sai định dạng: lấy phần "reply" đọc được (không hiện JSON thô cho người dùng).
            return ['reply' => $this->salvageReply($raw), 'actions' => []];
        }
        $actions = collect($data['actions'] ?? [])
            ->filter(fn ($a) => is_array($a) && in_array($a['type'] ?? '', $types, true) && $a['type'] !== 'none')
            ->map(function ($a) use ($cats, $accounts, $cards, $default, $family) {
                if (array_key_exists($a['type'], self::RECORD_ACTIONS)) {
                    return $this->recordAction($family, $a, $cats, $accounts, $cards, $default);
                }
                $tx = in_array($a['type'], ['add_expense', 'add_income'], true);
                $catType = $a['type'] === 'add_income' ? 'income' : 'expense';

                return array_filter([
                    'type' => $a['type'],
                    'label' => mb_substr(trim((string) ($a['label'] ?? '')), 0, 40) ?: null,
                    'amount' => $tx && is_numeric($a['amount'] ?? null) && $a['amount'] > 0 ? round((float) $a['amount']) : null,
                    // Chỉ nhận danh mục có thật, đúng loại thu/chi.
                    'category_id' => $tx ? $cats->where('type', $catType)->firstWhere('id', $a['category_id'] ?? null)?->id : null,
                    'description' => $tx && filled($a['description'] ?? null) ? mb_substr(trim($a['description']), 0, 255) : null,
                ], fn ($v) => $v !== null);
            })
            ->filter()
            ->take(2)->values()->all();

        return ['reply' => trim($data['reply']), 'actions' => $actions];
    }

    /**
     * Trạng thái để app tự nhắc: hôm nay đã ghi thu/chi chưa, tháng tài chính hiện tại đã có kế hoạch chưa,
     * gia đình mới (chưa có dữ liệu → mời thiết lập ban đầu). Không gọi model, chạy nhanh.
     */
    public function status(Family $family, ?int $memberId): array
    {
        $today = now()->toDateString();
        [$y, $m] = $family->periodOf(now());
        $mine = fn ($q) => $memberId ? $q->where(fn ($q) => $q->where('user_id', $memberId)->orWhere('performed_by', $memberId)) : $q;
        $todayKinds = $mine($family->transactions()->where('status', '!=', 'cancelled')->whereDate('transaction_date', $today))
            ->selectRaw('kind, COUNT(*) as n')->groupBy('kind')->pluck('n', 'kind');
        $d = $this->reports->dashboard($family, $y, $m, $memberId);
        $planned = (float) data_get($d, 'income.planned', 0) + (float) data_get($d, 'expense.planned', 0);
        // Thẻ / vay sắp đến hạn hoặc quá hạn (cả gia đình; thành viên chỉ xem của mình thì bỏ qua).
        $due = $memberId ? [] : collect(data_get($d, 'due_soon.items', []))
            ->map(fn ($i) => collect($i)->only(['type', 'parent_id', 'name', 'due_date', 'amount', 'overdue'])->all())
            ->take(5)->values()->all();

        return [
            'today' => $today,
            'period' => ['year' => $y, 'month' => $m],
            'today_expense' => (int) ($todayKinds['expense'] ?? 0) + (int) ($todayKinds['transfer'] ?? 0),
            'today_income' => (int) ($todayKinds['income'] ?? 0),
            'has_plan' => $planned > 0,
            'transaction_count' => $family->transactions()->count(),
            'recurring_count' => $family->recurringExpenses()->count(),
            'is_new' => ! $family->transactions()->exists() && ! $family->recurringExpenses()->exists(),
            'due' => $due,
        ];
    }

    /**
     * Ghi nhanh: hiểu một câu tự nhiên ("trưa ăn phở 50k", "nhận lương 15 triệu") thành khoản thu/chi để app mở form điền sẵn.
     *
     * @return array{kind: string, amount: ?float, category_id: ?int, description: ?string, date: ?string}
     */
    public function parse(Family $family, string $text): array
    {
        $cats = $family->categories()->where('is_hidden', false)->ordered()->get(['id', 'name', 'type']);
        $accounts = $family->accounts()->where('status', 'active')->orderBy('id')->get(['id', 'name', 'type']);
        $cards = $family->creditCards()->get(['id', 'card_name']);
        $schema = [
            'type' => 'object',
            'properties' => [
                'kind' => ['type' => 'string', 'enum' => ['expense', 'income']],
                'amount' => ['type' => ['number', 'null']],
                'category_id' => ['type' => ['integer', 'null']],
                'description' => ['type' => ['string', 'null']],
                'date' => ['type' => ['string', 'null'], 'description' => 'YYYY-MM-DD'],
            ],
            'required' => ['kind', 'amount', 'category_id', 'description', 'date'],
        ];
        $prompt = "Người dùng Việt Nam ghi nhanh một khoản tiền: \"{$text}\".\n"
            .'Hôm nay là '.now()->toDateString().' ('.['CN', 'T2', 'T3', 'T4', 'T5', 'T6', 'T7'][now()->dayOfWeek].").\n"
            ."- kind: expense (chi, mua, trả, đóng…) hoặc income (nhận, lương, thưởng, được cho…).\n"
            ."- amount: số tiền VND, số nguyên ('50k' = 50000, '1tr2' = 1200000, '1,5 triệu' = 1500000); null nếu không có.\n"
            ."- description: nội dung ngắn gọn viết hoa chữ đầu, bỏ số tiền và thời gian (vd \"Ăn phở\").\n"
            ."- date: ngày phát sinh YYYY-MM-DD ('hôm qua' = hôm qua…), null nếu là hôm nay hoặc không rõ.\n"
            ."- category_id: id phù hợp nhất, đúng loại thu/chi, null nếu không chắc.\n"
            .'Danh mục chi: '.$cats->where('type', 'expense')->map(fn ($c) => "{$c->id}={$c->name}")->implode(', ')."\n"
            .'Danh mục thu: '.$cats->where('type', 'income')->map(fn ($c) => "{$c->id}={$c->name}")->implode(', ')
            .$this->habitPrompt($family);

        $data = json_decode($this->chat([['role' => 'user', 'content' => $prompt]], format: $schema, temperature: 0.1), true) ?: [];
        $kind = ($data['kind'] ?? '') === 'income' ? 'income' : 'expense';
        $date = $data['date'] ?? null;
        if ($date && (! preg_match('/^\d{4}-\d{2}-\d{2}$/', $date) || $date > now()->toDateString())) {
            $date = null;
        }

        $description = filled($data['description'] ?? null) ? mb_substr(trim($data['description']), 0, 255) : null;
        // Thói quen (cùng từ khóa nội dung) thắng đoán của model: người dùng đã từng tự chọn / sửa như vậy.
        $habit = $this->habitSuggestion($family, $kind, 'parse', $description ?? $text, $cats, $accounts, $cards);

        return [
            'kind' => $kind,
            'amount' => is_numeric($data['amount'] ?? null) && $data['amount'] > 0 ? round((float) $data['amount']) : null,
            'category_id' => $habit['category_id'] ?? $cats->where('type', $kind)->firstWhere('id', $data['category_id'] ?? null)?->id,
            'description' => $description,
            'date' => $date,
            'payment_method' => $habit['payment_method'] ?? null,
            'account_id' => $habit['account_id'] ?? null,
            'card_id' => $habit['card_id'] ?? null,
        ];
    }

    /** Tài khoản mặc định khi người dùng không nói: tiền mặt đầu tiên, không có thì tài khoản đầu tiên. */
    private function defaultAccount($accounts)
    {
        return $accounts->firstWhere('type', 'cash') ?? $accounts->first();
    }

    /**
     * Kiểm tra / bổ sung nút ghi dữ liệu do model đề xuất: chỉ nhận id có thật, điền mặc định, kèm tên để app hiện thẻ xác nhận.
     * Thiếu thông tin bắt buộc → bỏ nút (null).
     */
    private function recordAction(Family $family, array $a, $cats, $accounts, $cards, $default): ?array
    {
        $amount = is_numeric($a['amount'] ?? null) && $a['amount'] > 0 ? round((float) $a['amount']) : null;
        if ($amount === null) {
            return null;
        }
        $desc = filled($a['description'] ?? null) ? mb_substr(trim($a['description']), 0, 255) : null;
        $category = function (string $type) use ($cats, $a) {
            $list = $cats->where('type', $type);

            // Danh mục không hợp lệ → "Khác" / "Thu khác" để vẫn ghi được (người dùng thấy trên thẻ xác nhận).
            return $list->firstWhere('id', $a['category_id'] ?? null)
                ?? $list->firstWhere('name', $type === 'income' ? 'Thu khác' : 'Khác')
                ?? $list->first();
        };
        $account = $accounts->firstWhere('id', $a['account_id'] ?? null) ?? $default;

        switch ($a['type']) {
            case 'create_transaction':
                $kind = in_array($a['kind'] ?? null, ['expense', 'income', 'transfer'], true) ? $a['kind'] : 'expense';
                $date = $a['date'] ?? null;
                if (! is_string($date) || ! preg_match('/^\d{4}-\d{2}-\d{2}$/', $date) || $date > now()->toDateString()) {
                    $date = now()->toDateString();
                }
                $card = $kind === 'expense' ? $cards->firstWhere('id', $a['card_id'] ?? null) : null;
                $to = $kind === 'transfer' ? $accounts->firstWhere('id', $a['to_account_id'] ?? null) : null;
                if ($kind === 'transfer' && (! $to || ! $account || $to->id === $account->id)) {
                    return null;
                }
                if (! $card && ! $account) {
                    return null;
                }
                $cat = $kind === 'transfer' ? null : $category($kind);

                return array_filter([
                    'type' => 'create_transaction',
                    'kind' => $kind,
                    'amount' => $amount,
                    'description' => $desc ?? $cat?->name,
                    'category_id' => $cat?->id,
                    'category_name' => $cat?->name,
                    'account_id' => $card ? null : $account?->id,
                    'account_name' => $card ? null : $account?->name,
                    'account_type' => $card ? null : $account?->type,
                    'to_account_id' => $to?->id,
                    'to_account_name' => $to?->name,
                    'card_id' => $card?->id,
                    'card_name' => $card?->card_name,
                    'date' => $date,
                ], fn ($v) => $v !== null);

            case 'set_budget':
                $cat = $cats->where('type', 'expense')->firstWhere('id', $a['category_id'] ?? null);

                return $cat ? ['type' => 'set_budget', 'amount' => $amount, 'category_id' => $cat->id, 'category_name' => $cat->name] : null;

            case 'create_recurring':
                $kind = ($a['kind'] ?? null) === 'income' ? 'income' : 'expense';
                $cat = $category($kind);
                $day = (int) ($a['day_of_month'] ?? 0);
                if (! $account || ! $cat) {
                    return null;
                }

                return [
                    'type' => 'create_recurring',
                    'kind' => $kind,
                    'amount' => $amount,
                    'description' => $desc ?? $cat->name,
                    'category_id' => $cat->id,
                    'category_name' => $cat->name,
                    'account_id' => $account->id,
                    'account_name' => $account->name,
                    'account_type' => $account->type,
                    'day_of_month' => $day >= 1 && $day <= 31 ? $day : (int) ($family->month_start_day ?: 1),
                ];
        }

        return null;
    }

    private function actionList(): string
    {
        return collect(self::ACTIONS)->map(fn ($d, $k) => "$k = $d")->implode('; ');
    }

    /**
     * Đọc ảnh hóa đơn: trả số tiền, ngày, nơi bán, danh mục gợi ý (trong danh sách danh mục của gia đình), các dòng hàng.
     */
    public function readReceipt(Family $family, string $imageBase64, string $kind = 'expense'): array
    {
        $cats = $family->categories()->where('type', $kind)->where('is_hidden', false)->ordered()->get(['id', 'name', 'type']);
        $schema = [
            'type' => 'object',
            'properties' => [
                'is_receipt' => ['type' => 'boolean'],
                'doc_type' => ['type' => 'string', 'enum' => ['receipt', 'transfer', 'other']],
                'merchant' => ['type' => ['string', 'null']],
                'sender_name' => ['type' => ['string', 'null']],
                'sender_bank' => ['type' => ['string', 'null']],
                'receiver_name' => ['type' => ['string', 'null']],
                'receiver_bank' => ['type' => ['string', 'null']],
                'reference_no' => ['type' => ['string', 'null']],
                'transfer_note' => ['type' => ['string', 'null']],
                'date' => ['type' => ['string', 'null'], 'description' => 'YYYY-MM-DD'],
                'total' => ['type' => ['number', 'null']],
                'category_id' => ['type' => ['integer', 'null']],
                'description' => ['type' => ['string', 'null']],
                'items' => [
                    'type' => 'array',
                    'items' => [
                        'type' => 'object',
                        'properties' => [
                            'name' => ['type' => 'string'],
                            'quantity' => ['type' => ['number', 'null']],
                            'unit_price' => ['type' => ['number', 'null']],
                            'amount' => ['type' => 'number'],
                        ],
                        'required' => ['name', 'quantity', 'unit_price', 'amount'],
                    ],
                ],
            ],
            'required' => ['is_receipt', 'doc_type', 'merchant', 'sender_name', 'sender_bank', 'receiver_name', 'receiver_bank',
                'reference_no', 'transfer_note', 'date', 'total', 'category_id', 'description', 'items'],
        ];
        $prompt = "Đây là ảnh hóa đơn / biên lai / ảnh chụp màn hình chuyển khoản ngân hàng hoặc ví điện tử tại Việt Nam. "
            ."Chỉ ghi những gì THẤY RÕ trong ảnh, chép nguyên văn đầy đủ (không rút gọn, không dịch, không đoán); không thấy thì để null.\n"
            ."- is_receipt: ảnh có phải hóa đơn/biên lai/giao dịch thanh toán/chuyển khoản không.\n"
            ."- doc_type: \"receipt\" nếu là hóa đơn/biên lai mua hàng; \"transfer\" nếu là ảnh chụp màn hình chuyển khoản / giao dịch ngân hàng, ví (MoMo, ZaloPay…); \"other\" nếu khác.\n"
            ."- merchant: hóa đơn → tên cửa hàng in ở đầu hóa đơn (null nếu bị che/cắt mất; KHÔNG lấy tên khách hàng); chuyển khoản → null.\n"
            ."- sender_name, sender_bank: chuyển khoản → họ tên đầy đủ và ngân hàng/ví bên chuyển (mục \"Từ\", \"Tài khoản nguồn\").\n"
            ."- receiver_name, receiver_bank: chuyển khoản → họ tên đầy đủ và ngân hàng/ví bên nhận (mục \"Đến\", \"Người nhận\", \"Tài khoản thụ hưởng\").\n"
            ."- reference_no: \"Số HĐ\" / số hóa đơn, hoặc \"Mã GD\" / mã giao dịch / mã tham chiếu, chép đúng từng ký tự kể cả chữ hoa/thường.\n"
            ."- transfer_note: chuyển khoản → nội dung / mô tả / lời nhắn, chép nguyên văn đầy đủ.\n"
            .'- date: ngày giao dịch dạng YYYY-MM-DD; ảnh Việt Nam ghi ngày trước tháng (01-11-2026 = 2026-11-01). Hôm nay là '.now()->toDateString().".\n"
            ."- total: hóa đơn → \"TỔNG THANH TOÁN\" / tổng tiền phải trả sau giảm giá; chuyển khoản → SỐ TIỀN CHUYỂN, số dương (bỏ dấu -), không phải số dư, không cộng phí. "
            ."VND số nguyên; dấu chấm hoặc phẩy đều là phân cách nghìn: '120.000' = '120,000' = 120000.\n"
            ."- items: hóa đơn → mỗi MÓN HÀNG một phần tử, tối đa 15. Hóa đơn bán lẻ thường in tên hàng trên một dòng, dòng dưới là \"ĐVT  SL  Đơn giá  Thành tiền\" "
            ."(vd \"Túi 2 52,000 104,000\"): gộp hai dòng đó thành một món {name: tên hàng, quantity: SL, unit_price: đơn giá, amount: thành tiền}. "
            ."Đơn vị tính (Túi, Hộp, Chai, Cái, Kg…) KHÔNG phải món hàng. Không đưa dòng tổng, giảm giá, VAT vào items. Chuyển khoản → mảng rỗng.\n"
            ."- description: nội dung ngắn gọn cho giao dịch chỉ dựa trên ảnh (vd \"Mua hàng - trân châu, sữa, socola\", \"Chuyển khoản cho NGUYEN VAN A\"); không bịa mục đích.\n"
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
        $docType = in_array($data['doc_type'] ?? null, ['receipt', 'transfer', 'other'], true) ? $data['doc_type'] : 'receipt';
        $str = fn ($v, $max = 100) => is_string($v) && trim($v) !== '' ? mb_substr(trim($v), 0, $max) : null;
        $num = fn ($v) => is_numeric($v) ? abs((float) $v) : null;

        $transfer = $docType === 'transfer';
        $sender = $str($data['sender_name'] ?? null);
        $receiver = $str($data['receiver_name'] ?? null);
        // Bên đối diện: khoản chi → người nhận, khoản thu → người chuyển.
        [$party, $bank] = $kind === 'income'
            ? [$sender, $str($data['sender_bank'] ?? null)]
            : [$receiver, $str($data['receiver_bank'] ?? null)];
        $total = $num($data['total'] ?? null);
        $merchant = $transfer ? $party : $str($data['merchant'] ?? null);
        $habit = $this->habitSuggestion(
            $family, $kind, $transfer ? 'receipt_transfer' : 'receipt', $merchant ?? $str($data['description'] ?? null),
            $cats, $family->accounts()->where('status', 'active')->orderBy('id')->get(['id', 'name', 'type']),
            $family->creditCards()->get(['id', 'card_name']),
        );

        return [
            'is_receipt' => (bool) ($data['is_receipt'] ?? false),
            'doc_type' => $docType,
            'merchant' => $merchant,
            'sender_name' => $transfer ? $sender : null,
            'receiver_name' => $transfer ? $receiver : null,
            // Người chuyển và người nhận cùng tên → chuyển giữa các tài khoản của chính mình.
            'self_transfer' => $transfer && $sender && $receiver && $this->sameName($sender, $receiver),
            'reference_no' => $str($data['reference_no'] ?? null),
            'bank' => $transfer ? $bank : null,
            'transfer_note' => $transfer ? $str($data['transfer_note'] ?? null, 255) : null,
            'date' => $date,
            'total' => $total > 0 ? round($total) : null,
            'category_id' => $habit['category_id'] ?? $categoryId,
            'description' => $str($data['description'] ?? null, 255) ?? $merchant,
            // Thói quen: cách trả / tài khoản / thẻ người dùng hay chọn cho loại ảnh này (hoặc cửa hàng này).
            'payment_method' => $habit['payment_method'] ?? null,
            'account_id' => $habit['account_id'] ?? null,
            'card_id' => $habit['card_id'] ?? null,
            'items' => $transfer ? [] : $this->receiptItems($data['items'] ?? []),
        ];
    }

    /** Dòng hàng: bỏ dòng chỉ là đơn vị tính, tự tính thành tiền = SL × đơn giá khi AI lấy nhầm đơn giá. */
    private function receiptItems(mixed $items): array
    {
        $units = ['tui', 'hop', 'chai', 'cai', 'kg', 'g', 'goi', 'lon', 'thung', 'bich', 'ly', 'coc', 'phan', 'dia', 'to', 'chiec', 'bo', 'cuon'];

        return collect(is_array($items) ? $items : [])
            ->filter(fn ($i) => is_array($i) && filled($i['name'] ?? null)
                && ! in_array(Str::lower(Str::ascii(trim($i['name']))), $units, true))
            ->map(function ($i) {
                $qty = is_numeric($i['quantity'] ?? null) ? (float) $i['quantity'] : null;
                $price = is_numeric($i['unit_price'] ?? null) ? (float) $i['unit_price'] : null;
                $amount = (float) ($i['amount'] ?? 0);
                if ($qty && $price && ($amount <= 0 || ($qty != 1 && abs($amount - $price) < 1))) {
                    $amount = $qty * $price;
                }
                $name = trim($i['name']).($qty && $qty != 1 ? ' (x'.rtrim(rtrim(number_format($qty, 2, '.', ''), '0'), '.').')' : '');

                return ['name' => mb_substr($name, 0, 100), 'amount' => round($amount)];
            })
            ->take(15)->values()->all();
    }

    /** So tên người (bỏ dấu, hoa/thường, khoảng trắng): trùng hẳn hoặc một tên là phần đầu của tên kia (tên bị cắt). */
    private function sameName(string $a, string $b): bool
    {
        $norm = fn ($s) => preg_replace('/\s+/', ' ', trim(Str::upper(Str::ascii($s))));
        [$a, $b] = [$norm($a), $norm($b)];

        return $a === $b || (min(strlen($a), strlen($b)) >= 8 && (str_starts_with($a, $b) || str_starts_with($b, $a)));
    }

    private function systemPrompt(Family $family, int $year, int $month, ?int $memberId, string $screen): string
    {
        return "Bạn là \"Trợ lý tài chính\" trong ứng dụng quản lý tài chính gia đình \"{$family->name}\". "
            .'Luôn trả lời bằng tiếng Việt, thân thiện, ngắn gọn (tối đa khoảng 150 từ trừ khi được yêu cầu chi tiết), dùng gạch đầu dòng khi liệt kê. '
            .'Chỉ dựa vào số liệu dưới đây; không bịa số. Nếu thiếu dữ liệu hãy nói rõ và gợi ý người dùng nhập thêm trong app. '
            .'Đơn vị tiền là VND, viết dạng 1.250.000đ hoặc 1,25 triệu. '
            ."Thuật ngữ app: \"tháng tài chính\" là tháng tính theo ngày bắt đầu tháng của gia đình; \"Còn lại\" là tiền mặt còn sau thu chi, trả thẻ, trả vay, gửi tích lũy; \"Tích lũy\" là tài sản tiết kiệm/đầu tư.\n\n"
            .'Màn hình hiện tại của người dùng: '.(self::SCREENS[$screen] ?? $screen).".\n\n"
            ."SỐ LIỆU TÀI CHÍNH:\n".$this->context($family, $year, $month, $memberId)
            .(in_array($screen, ['timeline', 'plan'], true) ? "\n\n".$this->timelineContext($family, $memberId) : '');
    }

    /** Kế hoạch / thực tế từng tháng (từ tháng trước tới 6 tháng sau) để nhận xét tháng này, tháng sau, tháng có biến động. */
    private function timelineContext(Family $family, ?int $memberId): string
    {
        $m = fn ($v) => $v === null ? '-' : number_format((float) $v, 0, ',', '.');
        [$cy, $cm] = $family->periodOf(now());
        $from = $cy * 12 + $cm - 2; // khóa năm*12+tháng (tháng 1..12 → trừ 1 khi tách)
        $rows = [];
        foreach (array_unique([intdiv($from, 12), intdiv($from + 7, 12)]) as $y) {
            foreach ($this->reports->cachedTimeline($family, $y, false, $memberId)['months'] ?? [] as $mo) {
                $key = $mo['year'] * 12 + $mo['month'] - 1;
                if ($key < $from || $key > $from + 7) {
                    continue;
                }
                $p = $mo['planned'];
                $a = $mo['actual'];
                $label = ['past' => 'đã qua', 'current' => 'THÁNG NÀY', 'future' => 'tương lai'][$mo['status']] ?? '';
                $rows[$key] = sprintf('%02d/%d (%s): KH thu %s, chi %s, trả vay %s, còn lại %s, tích lũy %s%s',
                    $mo['month'], $mo['year'], $label, $m($p['income']), $m($p['expense']), $m($p['loan']), $m($p['remaining']), $m($p['accumulation']),
                    $a ? sprintf(' | TT thu %s, chi %s, còn lại %s', $m($a['income']), $m($a['expense']), $m($a['remaining'])) : '');
            }
        }
        ksort($rows);

        return "TIMELINE (KH = kế hoạch, TT = thực tế, đơn vị đồng):\n".implode("\n", $rows);
    }

    /**
     * Lấy nội dung "reply" từ JSON hỏng (thường do trả lời bị cắt): {"reply": "abc… → "abc…".
     * Không phải JSON thì trả nguyên văn.
     */
    private function salvageReply(string $raw): string
    {
        $raw = trim($raw);
        if (! str_starts_with($raw, '{')) {
            return $raw;
        }
        if (preg_match('/"reply"\s*:\s*"((?:[^"\\\\]|\\\\.)*)("?)/s', $raw, $m)) {
            $text = json_decode('"'.preg_replace('/\\\\$/', '', $m[1]).'"') ?? stripcslashes($m[1]);
            $text = trim((string) $text);
            if ($text !== '') {
                return $m[2] === '"' ? $text : $text.'…';
            }
        }

        return 'Xin lỗi, mình chưa trả lời trọn vẹn được. Bạn hỏi lại ngắn gọn hơn nhé.';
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
            'options' => array_filter([
                'temperature' => $temperature,
                'num_ctx' => $cfg['num_ctx'] ?? null,
                'num_predict' => $cfg['num_predict'] ?? null,
            ], fn ($v) => $v !== null && $v !== 0),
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
            Cache::put('ollama_online', false, 60);
            abort(503, 'Trợ lý AI đang không khả dụng (không kết nối được Ollama).');
        }
        if (! $res->successful()) {
            Log::warning('Ollama lỗi', ['status' => $res->status(), 'body' => mb_substr($res->body(), 0, 500)]);
            abort(502, 'Trợ lý AI trả lỗi: '.($res->json('error') ?? $res->status()));
        }

        if ($res->json('done_reason') === 'length') {
            // Hết chỗ (num_ctx) hoặc chạm num_predict: trả lời bị cắt — ghi log để chỉnh cấu hình.
            Log::warning('Ollama trả lời bị cắt (done_reason=length)', [
                'prompt_tokens' => $res->json('prompt_eval_count'),
                'output_tokens' => $res->json('eval_count'),
                'num_ctx' => $cfg['num_ctx'] ?? null,
            ]);
        }

        return (string) $res->json('message.content', '');
    }

    /** Kiểm tra nhanh Ollama còn chạy không (GET /api/tags, chờ tối đa 3 giây); nhớ kết quả 60 giây. */
    public function online(): bool
    {
        return Cache::remember('ollama_online', 60, function () {
            try {
                return Http::timeout(3)->connectTimeout(2)
                    ->get(rtrim(config('services.ollama.url'), '/').'/api/tags')->successful();
            } catch (ConnectionException) {
                return false;
            }
        });
    }

    private function version(Family $family): string
    {
        return (string) Cache::get(EnsureFamilyMember::versionKey($family->id), '0');
    }
}
