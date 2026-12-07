<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

/**
 * Khoản kế hoạch lẻ của một tháng:
 *  - saving: kế hoạch tích lũy thêm/giảm (có dấu);
 *  - expense / income: kế hoạch chi/thu phát sinh thêm, mỗi khoản riêng (tên = nội dung, loại chỉ để thống kê);
 *    thực tế = các giao dịch gắn vào khoản (transactions.plan_item_id);
 *  - loan: kế hoạch trả vay thêm (liability_id không bắt buộc).
 * Tích lũy / vay: tích "Đã thanh toán" ghi khoản thu/chi (transactions.plan_record_id); tích lũy ghi thêm
 * thay đổi giá trị tài sản (asset_contributions.plan_item_id).
 */
class PlanItem extends FinanceModel
{
    protected $casts = [
        'period' => 'date:Y-m-d',
        'amount' => 'decimal:2',
        'paid_at' => 'datetime',
        'details' => 'array',
    ];

    public function asset(): BelongsTo { return $this->belongsTo(Asset::class); }
    public function category(): BelongsTo { return $this->belongsTo(Category::class); }
    public function liability(): BelongsTo { return $this->belongsTo(Liability::class); }
    public function transactions(): HasMany { return $this->hasMany(Transaction::class); }
    /** Khoản thu/chi ghi khi tích kế hoạch tích lũy / vay. */
    public function records(): HasMany { return $this->hasMany(Transaction::class, 'plan_record_id'); }
    public function contributions(): HasMany { return $this->hasMany(AssetContribution::class); }

    /** Tổng kế hoạch lẻ (có dấu) của tháng. */
    public static function totalFor(int $familyId, string $kind, int $year, int $month): float
    {
        return round((float) static::where('family_id', $familyId)->where('kind', $kind)
            ->whereDate('period', RecurringExpense::periodKey($year, $month))->sum('amount'), 2);
    }
}
