<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\SoftDeletes;
use Illuminate\Support\Str;

/**
 * Khoản chi / khoản thu có chi tiết (kind = expense | income): chỉ là nhóm chứa, không phải giao dịch (không bị cộng trùng).
 * Có tháng áp dụng (period) → là một khoản kế hoạch chi của tháng đó: KH = planned_amount, TT = các giao dịch.
 * Hạng mục (details: {key, name, planned}): có hạng mục thì planned_amount = tổng KH hạng mục;
 * giao dịch gắn hạng mục qua transactions.expense_group_item.
 */
class ExpenseGroup extends FinanceModel
{
    use SoftDeletes;

    protected $casts = [
        'planned_amount' => 'decimal:2',
        'start_date' => 'date:Y-m-d',
        'period' => 'date:Y-m-d',
        'paid_at' => 'datetime',
        'details' => 'array',
        'assignee_id' => 'integer',
    ];

    public function transactions(): HasMany { return $this->hasMany(Transaction::class); }

    /** Giao dịch đã ghi nhận nhưng chưa thực chi/thu: chi chưa tích "Đã thanh toán" / thu còn nháp (chưa nhận). */
    public function pendingTransactions(): HasMany
    {
        return $this->kind === 'income'
            ? $this->transactions()->where('kind', 'income')->where('status', 'draft')
            : $this->transactions()->unpaidExpense();
    }

    /** Phần KH chưa thanh toán (dự báo Còn lại): đã tích → 0; chưa: KH − đã chi, không ít hơn số đã ghi nhận chưa thanh toán. */
    public function plannedLeft(): float
    {
        if ($this->paid_at !== null) {
            return 0.0;
        }

        return max((float) $this->planned_amount - (float) $this->transactions()->spent()->sum('amount'),
            (float) $this->pendingTransactions()->sum('amount'), 0);
    }

    public function scopeOfKind(Builder $q, string $kind): Builder
    {
        return $q->where('kind', $kind);
    }

    /** Khoản chi có chi tiết áp dụng cho tháng tài chính (năm, tháng). */
    public function scopeInPeriod(Builder $q, int $year, int $month): Builder
    {
        return $q->whereDate('period', RecurringExpense::periodKey($year, $month));
    }

    /**
     * Hạng mục về dạng {key, name, planned}: giữ key đã có, tạo key cho mục mới / dữ liệu cũ ({name, amount} → planned),
     * bỏ dòng trống.
     *
     * @return list<array{key: string, name: ?string, planned: ?float}>
     */
    public static function normalizeDetails(?array $details): array
    {
        $num = fn ($v) => $v === null || $v === '' ? null : round((float) $v, 2);

        return collect($details ?? [])
            ->map(fn ($d) => [
                'key' => isset($d['key']) && preg_match('/^[A-Za-z0-9-]{1,36}$/', (string) $d['key'])
                    ? (string) $d['key'] : (string) Str::uuid(),
                'name' => isset($d['name']) && trim((string) $d['name']) !== '' ? trim((string) $d['name']) : null,
                'planned' => $num($d['planned'] ?? $d['amount'] ?? null),
            ])
            ->filter(fn ($d) => $d['name'] !== null || $d['planned'] !== null)
            ->unique('key')->values()->all();
    }

    /** Hạng mục đã chuẩn hóa; mục cũ chưa có key → lưu key mới ngay để giao dịch gắn được ổn định. */
    public function items(): array
    {
        $items = self::normalizeDetails($this->details);
        $stored = collect($this->details ?? []);
        if ($stored->contains(fn ($d) => empty($d['key']) || array_key_exists('amount', $d))) {
            $this->details = $items ?: null;
            $this->saveQuietly();
        }

        return $items;
    }

    /** Khóa các hạng mục hiện có. */
    public function itemKeys(): array
    {
        return array_column($this->items(), 'key');
    }

    /**
     * KH = tổng KH các hạng mục (có hạng mục) hoặc số nhập tay; TT = các giao dịch của khoản chi.
     * Mỗi hạng mục: TT = giao dịch chi đã thanh toán gắn hạng mục; "Chưa phân hạng mục" = phần còn lại.
     */
    public function summary(): array
    {
        $confirmed = $this->transactions()->spent();
        $items = $this->items();
        $spentBy = (clone $confirmed)->selectRaw('expense_group_item as k, SUM(amount) as total')
            ->groupBy('expense_group_item')->pluck('total', 'k');
        $pendingBy = $this->pendingTransactions()->selectRaw('expense_group_item as k, SUM(amount) as total')
            ->groupBy('expense_group_item')->pluck('total', 'k');
        $keys = array_column($items, 'key');
        $items = array_map(fn ($i) => $i + [
            'actual' => round((float) ($spentBy[$i['key']] ?? 0), 2),
            'pending' => round((float) ($pendingBy[$i['key']] ?? 0), 2),
        ], $items);
        // Giao dịch chưa gắn hạng mục (hoặc gắn hạng mục đã xóa).
        $loose = fn ($by) => round((float) collect($by)->reject(fn ($v, $k) => $k !== '' && in_array($k, $keys, true))->sum(), 2);

        return ['details' => $items] + $this->toArray() + [
            'details_planned' => round((float) array_sum(array_column($items, 'planned')), 2),
            'unassigned_actual' => $loose($spentBy),
            'unassigned_pending' => $loose($pendingBy),
            'year' => $this->period?->year,
            'month' => $this->period?->month,
            'paid' => $this->paid_at !== null,
            'actual_amount' => round((float) (clone $confirmed)->sum('amount'), 2),
            'pending_amount' => round((float) $this->pendingTransactions()->sum('amount'), 2),
            'items_count' => $this->transactions()->where('status', '!=', 'cancelled')->count(),
            'first_date' => (clone $confirmed)->min('transaction_date'),
            'last_date' => (clone $confirmed)->max('transaction_date'),
        ];
    }
}
