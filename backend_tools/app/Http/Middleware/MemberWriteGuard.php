<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Http\Request;

/**
 * Thành viên (role = member) chỉ được ghi:
 *  - giao dịch: tạo mới; sửa/hủy/tích thanh toán chỉ với giao dịch do mình tạo
 *    (tích khoản cố định, chi tiết phát sinh được phép — như màn Giao dịch);
 *  - ví và thẻ tín dụng do chính mình tạo (tạo mới, sửa, sao kê, thanh toán thẻ).
 * Mọi mục khác chỉ xem. Chủ hộ / quản trị không bị giới hạn.
 */
class MemberWriteGuard
{
    private const PREFIX = 'api/finance/families/{family}/';

    /** Mẫu route (phần sau PREFIX) thành viên được ghi; giá trị = tham số route phải thuộc về thành viên. */
    private const ALLOWED = [
        'transactions' => null,
        'transactions/bulk' => null,
        'transactions/{transaction}' => 'transaction',
        'transactions/{transaction}/*' => 'transaction',
        'recurring-expenses/{recurringExpense}/pay' => null,
        'recurring-expenses/{recurringExpense}/unpay' => null,
        'expense-groups' => null,
        'expense-groups/{expenseGroup}' => null,
        'accounts' => null,
        'accounts/{account}' => 'account',
        'credit-cards' => null,
        'credit-cards/{creditCard}' => 'creditCard',
        'credit-cards/{creditCard}/*' => 'creditCard',
        'plan/goal' => null, // mục tiêu + ghi chú năm của chính mình (kiểm tra trong controller)
        'remaining/actual' => null, // Còn lại thực tế của chính mình (controller ép member_id = mình)
        'appearance' => null, // giao diện của chính mình
        'ai/*' => null, // trợ lý AI chỉ đọc; controller tự giới hạn số liệu khi thành viên chỉ xem của mình
    ];

    /** Mục đọc mà controller tự giới hạn về số của chính thành viên (chỉ xem của mình vẫn mở được). */
    private const OWN_SCOPED_READS = ['plan/goal', 'reports/timeline', 'accumulation', 'remaining/plan'];

    /** Mục chỉ có số chung của gia đình: thành viên bị giới hạn (chỉ xem của mình) không được xem. */
    private const FAMILY_ONLY_READS = [
        'reports/*', 'plan/*', 'accumulation', 'remaining', 'remaining/*', 'recurring-expenses/all',
    ];

    public function handle(Request $request, Closure $next)
    {
        if ($request->isMethodSafe() && EnsureFamilyMember::ownOnly($request)) {
            $uri = substr($request->route()->uri(), strlen(self::PREFIX));
            // Mục tiêu năm, timeline, tích lũy, Còn lại: controller tự giới hạn về số của chính thành viên.
            abort_if(! in_array($uri, self::OWN_SCOPED_READS, true) && \Illuminate\Support\Str::is(self::FAMILY_ONLY_READS, $uri), 403,
                'Bạn chỉ được xem dữ liệu của mình.');
        }
        if ($request->isMethodSafe() || $request->attributes->get('family_role') !== 'member') {
            return $next($request);
        }

        $uri = substr($request->route()->uri(), strlen(self::PREFIX));
        foreach (self::ALLOWED as $pattern => $owned) {
            if (! \Illuminate\Support\Str::is($pattern, $uri)) {
                continue;
            }
            if ($owned !== null) {
                $model = $request->route($owned);
                if (! $model instanceof Model) { // phòng khi chưa bind model
                    $model = match ($owned) {
                        'account' => \App\Models\Finance\FinancialAccount::find($model),
                        'creditCard' => \App\Models\Finance\CreditCard::find($model),
                        'transaction' => \App\Models\Finance\Transaction::find($model),
                    };
                }
                abort_unless($model instanceof Model && self::canEdit($request, $model), 403,
                    $owned === 'transaction' ? 'Bạn chỉ được sửa giao dịch do mình tạo.' : 'Bạn chỉ được sửa ví/thẻ do mình tạo.');
            }

            return $next($request);
        }

        abort(403, 'Thành viên chỉ được xem mục này.');
    }

    /** Người dùng hiện tại sửa được bản ghi: chủ hộ/quản trị, hoặc chính người tạo. */
    public static function canEdit(Request $request, Model $model): bool
    {
        return $request->attributes->get('family_role') !== 'member'
            || (int) $model->getAttribute('user_id') === (int) $request->user()?->id;
    }
}
