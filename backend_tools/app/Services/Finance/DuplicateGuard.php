<?php

namespace App\Services\Finance;

use App\Models\Finance\AssetContribution;
use App\Models\Finance\Family;
use App\Models\Finance\RecurringExpense;
use Carbon\CarbonImmutable;

/**
 * Cảnh báo ghi trùng giữa khoản chi và gửi tích lũy (cùng một khoản tiền ghi hai cách → bị trừ hai lần vào Còn lại).
 * Chỉ cảnh báo, không chặn.
 */
class DuplicateGuard
{
    /** Khoản chi trùng (±1 ngày, cùng số tiền, cùng tài khoản nếu có) với một khoản gửi tích lũy đã ghi. */
    public function expenseVsSaving(Family $family, string $date, float $amount, ?int $accountId, ?int $ignoreContributionId = null): array
    {
        $d = CarbonImmutable::parse($date);
        $hit = AssetContribution::with('asset:id,name')->where('family_id', $family->id)->where('status', 'confirmed')
            ->whereBetween('contribution_date', [$d->subDay()->toDateString(), $d->addDay()->toDateString()])
            ->where('amount', $amount)
            ->when($accountId, fn ($q) => $q->where('financial_account_id', $accountId))
            ->when($ignoreContributionId, fn ($q) => $q->whereKeyNot($ignoreContributionId))
            ->first();

        return $hit ? [sprintf(
            'Có thể trùng với khoản gửi tích lũy "%s" ngày %s cùng số tiền. Nếu đây là tiền gửi tích lũy, hãy hủy khoản chi này '
            .'(gửi tích lũy đã được trừ vào Còn lại).',
            $hit->asset?->name ?? 'tài sản', $hit->contribution_date->format('d/m/Y'),
        )] : [];
    }

    /** Khoản gửi tích lũy trùng (±1 ngày, cùng số tiền, cùng tài khoản) với một khoản chi đã ghi. */
    public function savingVsExpense(Family $family, string $date, float $amount, ?int $accountId): array
    {
        $d = CarbonImmutable::parse($date);
        $hit = $family->transactions()->where('kind', 'expense')->where('status', '!=', 'cancelled')
            ->whereBetween('transaction_date', [$d->subDay()->toDateString(), $d->addDay()->toDateString()])
            ->where('amount', $amount)
            ->when($accountId, fn ($q) => $q->where('financial_account_id', $accountId))
            ->first();

        return $hit ? [sprintf(
            'Có thể trùng với khoản chi "%s" ngày %s cùng số tiền. Nếu khoản chi đó là tiền gửi tích lũy này, hãy hủy khoản chi '
            .'để không bị trừ hai lần vào Còn lại.',
            $hit->description ?: 'không tên', $hit->transaction_date->format('d/m/Y'),
        )] : [];
    }

    /**
     * Khoản cố định chi ↔ tích lũy đang hiệu lực có cùng số tiền và ngày trong tháng → có thể cùng một khoản tiền.
     */
    public function recurring(Family $family, RecurringExpense $item): array
    {
        $other = match ($item->kind) {
            'expense' => 'saving',
            'saving' => 'expense',
            default => null,
        };
        if (! $other) {
            return [];
        }
        [$y, $m] = $family->periodOf(now());
        $key = RecurringExpense::periodKey($y, $m);
        $hit = RecurringExpense::where('family_id', $family->id)->where('kind', $other)->whereKeyNot($item->id)
            ->where('amount', $item->amount)
            ->where(fn ($q) => $q->whereNull('end_period')->orWhereDate('end_period', '>=', $key))
            ->when($item->day_of_month, fn ($q) => $q->where('day_of_month', $item->day_of_month))
            ->first();
        if (! $hit) {
            return [];
        }

        return [$item->kind === 'expense'
            ? sprintf('Khoản tích lũy cố định "%s" có cùng số tiền và ngày. Nếu đây là tiền gửi tích lũy, hãy dùng loại "Tích lũy" '
                .'thay vì khoản chi để không bị trừ hai lần vào Còn lại.', $hit->name)
            : sprintf('Khoản chi cố định "%s" có cùng số tiền và ngày. Nếu đó là cùng khoản gửi này, hãy ngừng khoản chi cố định '
                .'để không bị trừ hai lần vào Còn lại.', $hit->name)];
    }
}
