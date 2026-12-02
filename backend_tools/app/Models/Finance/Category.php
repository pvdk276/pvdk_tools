<?php

namespace App\Models\Finance;

class Category extends FinanceModel
{
    protected $casts = ['is_hidden' => 'boolean'];

    public const DEFAULT_EXPENSE = [
        'Ăn uống', 'Điện', 'Nước', 'Internet', 'Học phí', 'Nhà cửa', 'Vay ngân hàng', 'Xăng xe',
        'Bảo hiểm', 'Y tế', 'Giải trí', 'Mua sắm', 'Chi tiêu', 'Phí & lãi tài chính', 'Khác',
    ];

    public const DEFAULT_INCOME = [
        'Lương chính', 'Lương phụ/Freelance', 'Kinh doanh', 'Lãi tiền gửi/Đầu tư', 'Thu khác',
    ];
}
