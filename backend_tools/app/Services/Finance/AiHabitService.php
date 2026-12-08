<?php

namespace App\Services\Finance;

use App\Models\Finance\AiHabit;
use App\Models\Finance\Family;
use App\Models\Finance\PlanItem;
use App\Models\Finance\RecurringExpense;
use App\Models\Finance\Transaction;
use Carbon\CarbonInterface;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

/**
 * Thói quen nhập liệu (bảng ai_habits), luôn cập nhật theo lịch sử của từng người:
 *  - mỗi giao dịch thu/chi, khoản cố định, kế hoạch thu/chi người đó tạo (nhập tay hay AI điền sẵn) → +1 cho lựa chọn đã lưu;
 *  - sửa lại danh mục / cách trả / tài khoản / thẻ, hoặc sửa khác gợi ý của AI → lựa chọn mới thắng ngay;
 *  - điểm giảm dần theo thời gian (nửa đời HALF_LIFE_DAYS ngày): thói quen gần đây quan trọng hơn thói quen cũ;
 *  - finance:habits --rebuild dựng lại từ toàn bộ lịch sử, --prune xóa thói quen đã phai (chạy hằng tuần).
 *
 * Khóa tra theo thứ tự cụ thể → chung:
 *  1. từ khóa nội dung ("an pho", "coop") — học cả danh mục;
 *  2. "*:{nguồn}" — mặc định theo nguồn AI (parse = ghi nhanh, chat, receipt = hóa đơn, receipt_transfer = ảnh chuyển khoản);
 *  3. "*" — mặc định chung của người đó.
 *
 * Điểm lưu (score) là điểm tại thời điểm last_used_at; điểm hiện tại = score × 0.5^(số ngày từ last_used_at / HALF_LIFE_DAYS).
 */
class AiHabitService
{
    /** Nguồn AI (client gửi trong ai_context). */
    public const SOURCES = ['parse', 'chat', 'receipt', 'receipt_transfer'];

    /** Nhập tay / sửa giao dịch: chỉ học khóa từ khóa nội dung và "*". */
    public const MANUAL = 'manual';

    public const FIELDS = ['category_id', 'payment_method', 'financial_account_id', 'credit_card_id'];

    public const HALF_LIFE_DAYS = 90;

    /** Dưới ngưỡng này (≈ 1 lần dùng cách đây hơn 1 năm) thì xóa khi dọn. */
    private const PRUNE_BELOW = 0.06;

    private const METHODS = ['cash', 'bank', 'ewallet', 'credit_card', 'other'];

    /** Chọn lại như cũ / như gợi ý: +1. Chủ động sửa: +3 và luôn vượt giá trị đang dẫn đầu. */
    private const KEEP_SCORE = 1.0;

    private const FIX_SCORE = 3.0;

    /** Từ không mang nghĩa phân loại: thời gian, động từ chung, đơn vị tiền. */
    private const STOP_WORDS = [
        'chi', 'mua', 'tra', 'tien', 'cho', 'cua', 'va', 'o', 'tai', 'luc', 'het', 'mat', 'nhan', 'duoc', 'thu',
        'hom', 'nay', 'qua', 'sang', 'trua', 'chieu', 'toi', 'dem', 'mai', 'ngay', 'tuan', 'thang', 'nam',
        'k', 'nghin', 'ngan', 'tr', 'trieu', 'cu', 'xi', 'vnd', 'd', 'dong', 'lit',
        'hoa', 'don', 'ban', 'hang', 'chuyen', 'khoan', 'ck', 'thanh', 'toan',
    ];

    /** Khóa từ nội dung: bỏ dấu, chữ thường, bỏ số và từ chung, giữ tối đa 3 từ đầu. Rỗng → null. */
    public function key(?string $text): ?string
    {
        if (! filled($text)) {
            return null;
        }
        $words = preg_split('/[^a-z]+/', Str::lower(Str::ascii($text)), -1, PREG_SPLIT_NO_EMPTY);
        $words = array_values(array_filter($words, fn ($w) => strlen($w) > 1 && ! in_array($w, self::STOP_WORDS, true)));
        $key = implode(' ', array_slice($words, 0, 3));

        return $key === '' ? null : mb_substr($key, 0, 100);
    }

    /**
     * Học từ một mục vừa tạo: giao dịch, khoản cố định hoặc kế hoạch thu/chi.
     *
     * @param  array|null  $context  giao dịch do AI điền sẵn: {source, text, suggested: {field: giá trị lúc AI điền xong}};
     *                               null = nhập tay
     */
    public function learnCreated(Model $item, ?array $context = null): void
    {
        $source = in_array($context['source'] ?? null, self::SOURCES, true) ? $context['source'] : self::MANUAL;
        $suggested = $source === self::MANUAL || ! is_array($context['suggested'] ?? null) ? [] : $context['suggested'];
        $text = $source === self::MANUAL ? null : ($context['text'] ?? null);
        $this->safely(fn () => $this->learn($item, $source, $text, $suggested));
    }

    /** Học thói quen không bao giờ được làm hỏng thao tác chính (lưu giao dịch / kế hoạch). */
    private function safely(callable $fn): void
    {
        try {
            $fn();
        } catch (\Throwable $e) {
            report($e);
        }
    }

    /** Ảnh chụp các lựa chọn của mục trước khi sửa (truyền lại cho learnUpdated). */
    public function snapshot(Model $item): array
    {
        return $this->record($item)['values'] ?? [];
    }

    /** Học từ lần sửa: trường nào đổi được xem là người dùng chủ động sửa. */
    public function learnUpdated(Model $item, array $before): void
    {
        $this->safely(function () use ($item, $before) {
            $item = $item->fresh() ?? $item;
            $now = $this->record($item)['values'] ?? [];
            $changed = array_filter($now, fn ($v, $f) => (string) ($before[$f] ?? '') !== (string) $v, ARRAY_FILTER_USE_BOTH);
            if ($changed) {
                // Chỉ trường đổi mới được ghi điểm (sửa tên / số tiền không làm tăng điểm các lựa chọn cũ).
                $this->learn($item, self::MANUAL, null, array_intersect_key($before, $changed), array_keys($changed));
            }
        });
    }

    /**
     * Gợi ý theo thói quen: {field: giá trị} (chỉ trường có thói quen). Người gọi tự kiểm tra id còn tồn tại.
     */
    public function suggest(Family $family, ?int $memberId, string $kind, string $source, ?string $text): array
    {
        if (! $memberId) {
            return [];
        }
        $keys = array_values(array_filter([$this->key($text), "*:$source", '*']));
        $rows = AiHabit::query()
            ->where('family_id', $family->id)->where('member_id', $memberId)->where('kind', $kind)
            ->whereIn('habit_key', $keys)
            ->get(['habit_key', 'field', 'value', 'score', 'last_used_at']);

        $out = [];
        foreach (self::FIELDS as $field) {
            foreach ($keys as $key) {
                $best = $rows->filter(fn ($r) => $r->field === $field && $r->habit_key === $key)
                    ->sortByDesc(fn ($r) => $this->current($r->score, $r->last_used_at))->first();
                if ($best) {
                    $out[$field] = $field === 'payment_method' ? $best->value : (int) $best->value;
                    break;
                }
            }
        }
        if (isset($out['payment_method']) && ! in_array($out['payment_method'], self::METHODS, true)) {
            unset($out['payment_method']);
        }

        return $out;
    }

    /**
     * Thói quen theo từ khóa để đưa vào prompt (vd "an pho" (expense): danh mục=3, cách trả=cash).
     *
     * @return Collection<int, string>
     */
    public function hints(Family $family, ?int $memberId, int $limit = 15): Collection
    {
        if (! $memberId) {
            return collect();
        }
        $labels = ['category_id' => 'danh mục', 'payment_method' => 'cách trả', 'financial_account_id' => 'tài khoản', 'credit_card_id' => 'thẻ'];

        return AiHabit::query()
            ->where('family_id', $family->id)->where('member_id', $memberId)
            ->where('habit_key', 'not like', '*%')
            ->orderByDesc('last_used_at')->limit($limit * 6)
            ->get(['kind', 'habit_key', 'field', 'value', 'score', 'last_used_at'])
            ->groupBy(fn ($r) => "{$r->kind}|{$r->habit_key}")
            // Từ khóa dùng nhiều nhất (theo điểm hiện tại) lên trước.
            ->sortByDesc(fn ($rows) => $rows->sum(fn ($r) => $this->current($r->score, $r->last_used_at)))
            ->take($limit)
            ->map(function ($rows, $group) use ($labels) {
                [$kind, $key] = explode('|', $group, 2);
                $best = $rows->sortByDesc(fn ($r) => $this->current($r->score, $r->last_used_at))
                    ->unique('field')->mapWithKeys(fn ($r) => [$r->field => $r->value]);

                return "\"$key\" ($kind): ".collect($labels)->filter(fn ($_, $f) => $best->has($f))
                    ->map(fn ($l, $f) => "$l={$best[$f]}")->implode(', ');
            })
            ->values();
    }

    /**
     * Dựng lại thói quen của gia đình từ lịch sử: giao dịch, khoản cố định, kế hoạch thu/chi.
     * Điểm = Σ 0.5^((lần dùng cuối − lần dùng i) / nửa đời) — không phụ thuộc thứ tự duyệt.
     * Giữ khóa "*:{nguồn AI}" (lịch sử không ghi nguồn AI). Trả số dòng thói quen đã ghi.
     */
    public function rebuild(Family $family): int
    {
        $epoch = now()->subYears(5);
        $acc = [];
        $collect = function ($items) use (&$acc, $epoch) {
            foreach ($items as $item) {
                $r = $this->record($item, $item->user_id);
                if (! $r || ! $item->created_at) {
                    continue;
                }
                $w = 2 ** ($epoch->diffInSeconds($item->created_at, false) / 86400 / self::HALF_LIFE_DAYS);
                foreach ($this->entries($r, null) as [$key, $field, $value]) {
                    $id = implode("\x1f", [$r['member_id'], $r['kind'], $key, $field, $value]);
                    $acc[$id]['sum'] = ($acc[$id]['sum'] ?? 0) + $w;
                    $acc[$id]['uses'] = ($acc[$id]['uses'] ?? 0) + 1;
                    $acc[$id]['at'] = max($acc[$id]['at'] ?? $item->created_at, $item->created_at);
                }
            }
        };
        Transaction::query()->where('family_id', $family->id)->whereIn('kind', ['expense', 'income'])
            ->where('status', '!=', 'cancelled')->chunkById(500, $collect);
        RecurringExpense::withTrashed()->where('family_id', $family->id)->chunkById(500, $collect);
        PlanItem::query()->where('family_id', $family->id)->whereIn('kind', ['expense', 'income'])->chunkById(500, $collect);

        return DB::transaction(function () use ($family, $acc, $epoch) {
            AiHabit::query()->where('family_id', $family->id)->where('habit_key', 'not like', '*:%')->delete();
            $now = now();
            $rows = [];
            foreach ($acc as $id => $a) {
                [$member, $kind, $key, $field, $value] = explode("\x1f", $id);
                $rows[] = [
                    'app_id' => $family->app_id, 'user_id' => (int) $member, 'family_id' => $family->id,
                    'member_id' => (int) $member, 'kind' => $kind, 'habit_key' => $key, 'field' => $field, 'value' => $value,
                    'score' => round($a['sum'] * 2 ** (-$epoch->diffInSeconds($a['at'], false) / 86400 / self::HALF_LIFE_DAYS), 4),
                    'uses' => $a['uses'], 'last_used_at' => $a['at'], 'created_at' => $now, 'updated_at' => $now,
                ];
            }
            foreach (array_chunk($rows, 500) as $chunk) {
                AiHabit::query()->insert($chunk);
            }

            return count($rows);
        });
    }

    /** Xóa thói quen đã phai (điểm hiện tại rất thấp). Trả số dòng đã xóa. */
    public function prune(): int
    {
        $deleted = 0;
        AiHabit::query()->where('last_used_at', '<', now()->subDays(self::HALF_LIFE_DAYS))
            ->select(['id', 'score', 'last_used_at'])
            ->chunkById(1000, function ($rows) use (&$deleted) {
                $ids = $rows->filter(fn ($r) => $this->current($r->score, $r->last_used_at) < self::PRUNE_BELOW)->pluck('id');
                $deleted += $ids->isEmpty() ? 0 : AiHabit::query()->whereKey($ids)->delete();
            });

        return $deleted;
    }

    /**
     * Thông tin học được từ một mục (null = không học): {family_id, app_id, member_id, kind, text, values}.
     * Bỏ chuyển tiền, giao dịch hệ thống tự sinh (kế hoạch tích lũy / vay, bán tài sản, trả thẻ), mục đã hủy,
     * khoản cố định trả vay / tích lũy, kế hoạch tích lũy / vay.
     *
     * @param  int|null  $memberId  người học thói quen (mặc định: người đang đăng nhập, không có thì người tạo)
     */
    private function record(Model $item, ?int $memberId = null): ?array
    {
        $memberId ??= auth()->id() ?? $item->user_id;
        if (! $memberId || ! in_array($item->kind, ['expense', 'income'], true)) {
            return null;
        }
        $learnable = match (true) {
            $item instanceof Transaction => $item->status !== 'cancelled' && ! $item->transfer_pair_id && ! $item->plan_record_id
                && ! $item->asset_sale_id && ! $item->asset_trade_id && ! $item->credit_card_payment_id,
            $item instanceof RecurringExpense => ! $item->isTransfer() && ! $item->liability_id && ! $item->asset_id,
            $item instanceof PlanItem => true,
            default => false,
        };
        if (! $learnable) {
            return null;
        }
        $method = $item instanceof PlanItem || $item->kind !== 'expense' ? null : $item->payment_method;
        $values = $item instanceof PlanItem
            ? ['category_id' => $item->category_id]
            : [
                'category_id' => $item->category_id,
                'payment_method' => $method,
                // Chi bằng thẻ / khác: không có tài khoản; chi bằng thẻ: nhớ thẻ.
                'financial_account_id' => in_array($method, ['credit_card', 'other'], true) ? null : $item->financial_account_id,
                'credit_card_id' => $method === 'credit_card' ? $item->credit_card_id : null,
            ];

        return [
            'family_id' => $item->family_id,
            'app_id' => $item->app_id,
            'member_id' => (int) $memberId,
            'kind' => $item->kind,
            'text' => $item instanceof Transaction ? $item->description : $item->name,
            'values' => array_filter($values, fn ($v) => $v !== null && $v !== ''),
        ];
    }

    /**
     * @param  array  $suggested  giá trị trước đó (gợi ý của AI / trước khi sửa): khác giá trị lưu = chủ động sửa
     * @param  string[]|null  $only  chỉ học các trường này
     */
    private function learn(Model $item, string $source, ?string $text, array $suggested, ?array $only = null): void
    {
        $r = $this->record($item);
        if (! $r) {
            return;
        }
        $at = now();
        DB::transaction(function () use ($r, $source, $text, $suggested, $only, $at) {
            foreach ($this->entries($r, $text, $source) as [$key, $field, $value]) {
                if ($only !== null && ! in_array($field, $only, true)) {
                    continue;
                }
                $fixed = array_key_exists($field, $suggested) && (string) $suggested[$field] !== (string) $value;
                $this->bump($r, $key, $field, $value, $fixed, $at);
            }
        });
    }

    /** Các bộ (khóa, trường, giá trị) cần ghi điểm. */
    private function entries(array $r, ?string $text, string $source = self::MANUAL): array
    {
        $textKey = $this->key($text) ?? $this->key($r['text']);
        $out = [];
        foreach ($r['values'] as $field => $value) {
            $keys = $field === 'category_id'
                ? [$textKey]
                : [$textKey, $source === self::MANUAL ? null : "*:$source", '*'];
            foreach (array_filter($keys) as $key) {
                $out[] = [$key, $field, mb_substr((string) $value, 0, 40)];
            }
        }

        return $out;
    }

    private function bump(array $r, string $key, string $field, string $value, bool $fixed, CarbonInterface $at): void
    {
        $where = ['family_id' => $r['family_id'], 'member_id' => $r['member_id'], 'kind' => $r['kind'], 'habit_key' => $key, 'field' => $field];
        $habit = AiHabit::query()->lockForUpdate()->firstOrNew($where + ['value' => $value]);
        $score = $this->decay((float) $habit->score, $habit->last_used_at, $at) + ($fixed ? self::FIX_SCORE : self::KEEP_SCORE);
        if ($fixed) {
            // Người dùng chủ động sửa: lựa chọn mới phải thắng giá trị đang dẫn đầu.
            $top = AiHabit::query()->where($where)->where('value', '!=', $value)->get(['score', 'last_used_at'])
                ->max(fn ($r) => $this->current($r->score, $r->last_used_at)) ?? 0;
            $score = max($score, $top + 1);
        }
        $habit->forceFill([
            'app_id' => $habit->app_id ?? $r['app_id'],
            'user_id' => $habit->user_id ?? $r['member_id'],
            'score' => round($score, 4),
            'uses' => $habit->uses + 1,
            'last_used_at' => $at,
        ])->save();
    }

    /** Điểm hiện tại của một thói quen. */
    private function current($score, $lastUsed): float
    {
        return $this->decay((float) $score, $lastUsed, now());
    }

    private function decay(float $score, $from, CarbonInterface $to): float
    {
        if (! $from || $score <= 0) {
            return max(0.0, $score);
        }
        $days = max(0, $from->diffInSeconds($to, false) / 86400);

        return $score * 0.5 ** ($days / self::HALF_LIFE_DAYS);
    }
}
