<?php

namespace App\Models\Finance;

use Illuminate\Database\Eloquent\Builder;

class Category extends FinanceModel
{
    /** Tên của mục "Khác": luôn xếp cuối danh sách, bất kể sort_order. */
    public const OTHER_NAMES = ['Khác', 'Thu khác', 'Chi khác'];

    protected $casts = ['is_hidden' => 'boolean'];

    public const DEFAULT_EXPENSE = [
        'Ăn uống', 'Điện', 'Nước', 'Internet', 'Học phí', 'Nhà cửa', 'Vay ngân hàng', 'Xăng xe',
        'Bảo hiểm', 'Y tế', 'Giải trí', 'Mua sắm', 'Chi tiêu', 'Phí & lãi tài chính', 'Khác',
    ];

    public const DEFAULT_INCOME = [
        'Lương chính', 'Lương phụ/Freelance', 'Kinh doanh', 'Lãi tiền gửi/Đầu tư', 'Thu khác',
    ];

    /** Thứ tự hiển thị: theo sort_order, mục "Khác" luôn cuối cùng. */
    public function scopeOrdered(Builder $q): Builder
    {
        $in = implode(',', array_fill(0, count(self::OTHER_NAMES), '?'));

        return $q->orderByRaw("CASE WHEN name IN ($in) THEN 1 ELSE 0 END", self::OTHER_NAMES)
            ->orderBy('sort_order')->orderBy('id');
    }
}
