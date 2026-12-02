<?php

namespace App\Services\Finance;

use App\Models\Finance\AccountEntry;
use App\Models\Finance\FinancialAccount;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Validation\ValidationException;

/**
 * Sổ cái tài khoản tiền. Mọi thay đổi số dư đi qua đây; số dư không bao giờ được cập nhật trực tiếp.
 */
class LedgerService
{
    public function post(
        FinancialAccount $account,
        float $amount,
        string $date,
        string $flowType,
        Model $source,
        ?string $description = null,
    ): AccountEntry {
        if ($account->status !== 'active') {
            throw ValidationException::withMessages(['financial_account_id' => 'Tài khoản tiền đã ngừng sử dụng.']);
        }

        return AccountEntry::create([
            'family_id' => $account->family_id,
            'financial_account_id' => $account->id,
            'entry_date' => $date,
            'amount' => round($amount, 2),
            'flow_type' => $flowType,
            'source_type' => $source->getMorphClass(),
            'source_id' => $source->getKey(),
            'description' => $description,
        ]);
    }

    /** Đảo (void) toàn bộ bút toán của một chứng từ nguồn. Không xóa cứng. */
    public function voidFor(Model $source): void
    {
        AccountEntry::where('source_type', $source->getMorphClass())
            ->where('source_id', $source->getKey())
            ->whereNull('voided_at')
            ->update(['voided_at' => now()]);
    }
}
