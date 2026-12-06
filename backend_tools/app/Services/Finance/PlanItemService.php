<?php

namespace App\Services\Finance;

use App\Models\Finance\Family;
use App\Models\Finance\PlanItem;
use App\Models\Finance\Transaction;
use Illuminate\Support\Facades\DB;

/**
 * Khoản kế hoạch chi/thu phát sinh thêm: quản lý như khoản cố định nhưng chỉ trong tháng của khoản.
 *  - Tích "Đã thanh toán" (chi) / "Đã nhận" (thu): ghi giao dịch thật (hoặc thanh toán/xác nhận giao dịch đã ghi nhận).
 *  - "Chỉ ghi nhận": lưu số thực tế, chưa thanh toán (chi) / chưa nhận (thu nháp), tích sau.
 */
class PlanItemService
{
    public function __construct(private TransactionService $transactions) {}

    /** Danh sách khoản của tháng kèm trạng thái (giống khoản cố định). */
    public function present(iterable $items): array
    {
        $items = collect($items);
        $txs = Transaction::whereIn('plan_item_id', $items->pluck('id'))->where('status', '!=', 'cancelled')
            ->orderBy('id')->get(['id', 'plan_item_id', 'kind', 'status', 'amount', 'paid_at', 'payment_method', 'transaction_date']);

        // Kế hoạch tích lũy chưa giao ai: thuộc người được giao tài sản.
        $assetOwners = \App\Models\Finance\Asset::withTrashed()->whereIn('id', $items->where('kind', 'saving')->pluck('asset_id')->filter())
            ->pluck('assignee_id', 'id');

        return $items->map(function (PlanItem $i) use ($txs, $assetOwners) {
            $mine = $txs->where('plan_item_id', $i->id)->values();
            $done = $mine->filter(fn ($t) => $this->isDone($t));
            $first = $mine->first();

            $row = $i->toArray();
            if ($i->kind === 'saving' && $row['assignee_id'] === null && $i->asset_id) {
                $row['assignee_id'] = $assetOwners[$i->asset_id] ?? null;
            }

            return $row + [
                'paid' => $i->paid_at !== null,
                'entered' => $mine->isNotEmpty(),
                'actual' => round((float) $mine->sum('amount'), 2), // số đã ghi nhận (kể cả chưa thanh toán)
                'actual_amount' => round((float) $done->sum('amount'), 2), // đã thanh toán / đã nhận
                'pending_amount' => round((float) $mine->sum('amount') - (float) $done->sum('amount'), 2),
                'pending_count' => $mine->count() - $done->count(),
                'entries_count' => $mine->count(),
                'transaction' => $first ? ['id' => $first->id, 'amount' => (float) $first->amount,
                    'transaction_date' => $first->transaction_date->toDateString()] : null,
            ];
        })->values()->all();
    }

    public function pay(Family $family, PlanItem $item, array $data): PlanItem
    {
        $recordOnly = (bool) ($data['record_only'] ?? false);
        $expense = $item->kind === 'expense';

        DB::transaction(function () use ($family, $item, $data, $recordOnly, $expense) {
            $linked = $item->transactions()->where('status', '!=', 'cancelled')->orderBy('id')->get();
            $pending = $linked->reject(fn ($t) => $this->isDone($t));
            if ($linked->isEmpty()) {
                $accountId = $data['financial_account_id'] ?? $family->accounts()->where('status', 'active')->orderBy('id')->value('id');
                $accountType = $accountId ? $family->accounts()->whereKey($accountId)->value('type') : null;
                $this->transactions->create($family, [
                    'kind' => $item->kind,
                    'category_id' => $item->category_id
                        ?? $family->categories()->where('type', $item->kind)->orderBy('sort_order')->value('id'),
                    'transaction_date' => $data['transaction_date'] ?? now()->toDateString(),
                    'amount' => $data['amount'] ?? $item->amount,
                    'description' => $item->name,
                    'payment_method' => $expense ? (in_array($accountType, ['cash', 'ewallet'], true) ? $accountType : 'bank') : null,
                    'financial_account_id' => $accountId,
                    'plan_item_id' => $item->id,
                    'performed_by' => $item->assignee_id, // thực hiện = người phụ trách (trống → người nhập)
                    // Thu chỉ ghi nhận = nháp (chưa nhận); chi chỉ ghi nhận = đã lưu, chưa thanh toán.
                    'status' => ! $expense && $recordOnly ? 'draft' : 'confirmed',
                    'paid' => $expense && ! $recordOnly,
                ]);
            } elseif ($recordOnly) {
                // Đã có số ghi nhận: chỉ cập nhật số tiền khi có đúng 1 giao dịch chờ.
                if ($pending->count() === 1 && isset($data['amount']) && (float) $data['amount'] !== (float) $pending->first()->amount) {
                    $this->transactions->update($pending->first(), ['amount' => $data['amount']]);
                }
            } else {
                foreach ($pending as $tx) {
                    $expense ? $this->transactions->pay($tx) : $this->transactions->confirm($tx);
                }
            }
            if (! $recordOnly) {
                $item->update(['paid_at' => now()]);
            }
        });

        return $item->fresh();
    }

    /** Bỏ tích: hoàn thanh toán (chi) / bỏ xác nhận đã nhận (thu); số đã ghi nhận vẫn giữ. */
    public function unpay(PlanItem $item): PlanItem
    {
        DB::transaction(function () use ($item) {
            foreach ($item->transactions()->where('status', '!=', 'cancelled')->get() as $tx) {
                if ($tx->kind === 'expense' && $tx->paid_at && $tx->payment_method !== 'credit_card') {
                    $this->transactions->unpay($tx);
                } elseif ($tx->kind === 'income' && $tx->status === 'confirmed') {
                    $this->transactions->unconfirm($tx);
                }
            }
            $item->update(['paid_at' => null]);
        });

        return $item->fresh();
    }

    private function isDone(Transaction $t): bool
    {
        return $t->status === 'confirmed' && ($t->kind !== 'expense' || $t->paid_at !== null);
    }
}
