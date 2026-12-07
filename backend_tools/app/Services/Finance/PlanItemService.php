<?php

namespace App\Services\Finance;

use App\Models\Finance\Family;
use App\Models\Finance\PlanItem;
use App\Models\Finance\Transaction;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;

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

    /**
     * Kế hoạch tích lũy / vay kèm trạng thái: đã tích, khoản thu/chi đã ghi (record), số thực tế (có dấu như kế hoạch).
     */
    public function presentRecords(iterable $items): array
    {
        $items = collect($items);
        $records = Transaction::with('account:id,name')->whereIn('plan_record_id', $items->pluck('id'))
            ->where('status', '!=', 'cancelled')->orderBy('id')
            ->get(['id', 'plan_record_id', 'kind', 'amount', 'transaction_date', 'financial_account_id']);
        $assetOwners = \App\Models\Finance\Asset::withTrashed()->whereIn('id', $items->pluck('asset_id')->filter())
            ->pluck('assignee_id', 'id');

        return $items->map(function (PlanItem $i) use ($records, $assetOwners) {
            $row = $i->toArray();
            if ($i->kind === 'saving' && $row['assignee_id'] === null && $i->asset_id) {
                $row['assignee_id'] = $assetOwners[$i->asset_id] ?? null;
            }
            $mine = $records->where('plan_record_id', $i->id);
            // Có dấu như kế hoạch: rút tích lũy (thu) là số âm.
            $actual = (float) $mine->sum(fn ($t) => $t->kind === 'income' ? -(float) $t->amount : (float) $t->amount);
            $first = $mine->first();

            return $row + [
                'paid' => $i->paid_at !== null,
                'actual' => round($actual, 2),
                'record' => $first ? ['id' => $first->id, 'kind' => $first->kind, 'amount' => (float) $first->amount,
                    'transaction_date' => $first->transaction_date->toDateString(), 'account' => $first->account?->name] : null,
            ];
        })->values()->all();
    }

    /**
     * Tích "Đã thanh toán" kế hoạch tích lũy / vay → ghi khoản thu/chi thật (tài khoản, Còn lại thực tế):
     *  - saving +: khoản chi "Gửi tích lũy" + tăng giá trị tài sản;
     *  - saving −: khoản thu "Bán/rút tích lũy" + giảm giá trị tài sản;
     *  - loan: khoản chi "Trả nợ vay".
     */
    public function payRecord(Family $family, PlanItem $item, array $data): PlanItem
    {
        if ($item->paid_at) {
            throw ValidationException::withMessages(['plan_item' => 'Khoản này đã thanh toán.']);
        }
        $saving = $item->kind === 'saving';
        $asset = $saving && $item->asset_id ? $family->assets()->find($item->asset_id) : null;
        if ($saving && ! $asset) {
            throw ValidationException::withMessages(['asset_id' => 'Chọn tài sản tích lũy cho khoản này (Sửa) trước khi tích.']);
        }
        $amount = round(abs((float) ($data['amount'] ?? $item->amount)), 2);
        if ($amount <= 0) {
            throw ValidationException::withMessages(['amount' => 'Số tiền phải lớn hơn 0.']);
        }
        $accountId = $data['financial_account_id'] ?? $family->accounts()->where('status', 'active')->orderBy('id')->value('id');
        $account = $accountId ? $family->accounts()->find($accountId) : null;
        if (! $account) {
            throw ValidationException::withMessages(['financial_account_id' => 'Chọn tài khoản.']);
        }
        $date = $data['transaction_date'] ?? $this->defaultDate($family, $item);
        $out = ! $saving || (float) $item->amount >= 0; // chi (gửi / trả vay) hay thu (rút)

        DB::transaction(function () use ($family, $item, $saving, $asset, $amount, $account, $date, $out) {
            if ($saving) {
                // Giá trị tài sản đổi theo số gửi / rút; tiền đi qua khoản thu/chi bên dưới (không ghi bút toán riêng).
                app(RecurringExpenseService::class)->contribute($asset, $account->id, $out ? $amount : -$amount, $date,
                    ['plan_item_id' => $item->id], $item->name, post: false);
            }
            $category = match (true) {
                $saving && $out => $family->categories()->firstOrCreate(
                    ['type' => 'expense', 'name' => self::SAVING_EXPENSE_CATEGORY], ['icon' => 'savings', 'sort_order' => 905])->id,
                $saving => $family->categories()->firstOrCreate(
                    ['type' => 'income', 'name' => TransactionService::ASSET_INCOME_CATEGORY], ['icon' => 'savings', 'sort_order' => 910])->id,
                default => $family->categories()->firstOrCreate(
                    ['type' => 'expense', 'name' => self::LOAN_EXPENSE_CATEGORY], ['icon' => 'account_balance', 'sort_order' => 906])->id,
            };
            $this->transactions->create($family, [
                'kind' => $out ? 'expense' : 'income',
                'category_id' => $category,
                'expense_nature' => $out ? 'financial' : null,
                'transaction_date' => $date,
                'amount' => $amount,
                'description' => $item->name,
                'payment_method' => $out ? (in_array($account->type, ['cash', 'ewallet'], true) ? $account->type : 'bank') : null,
                'financial_account_id' => $account->id,
                'plan_record_id' => $item->id,
                'performed_by' => $item->assignee_id,
                'status' => 'confirmed',
                'paid' => $out,
            ]);
            $item->update(['paid_at' => now()]);
        });

        return $item->fresh();
    }

    /** Bỏ tích kế hoạch tích lũy / vay: hủy khoản thu/chi đã ghi (hoàn tài khoản, Còn lại) và hoàn tác gửi/rút tài sản. */
    public function unpayRecord(PlanItem $item): PlanItem
    {
        DB::transaction(function () use ($item) {
            $this->cancelRecords($item);
            $item->update(['paid_at' => null]);
        });

        return $item->fresh();
    }

    /** Hủy các bản ghi thật đã tạo khi tích (dùng khi bỏ tích / xóa khoản / xóa tài sản). */
    public function cancelRecords(PlanItem $item): void
    {
        foreach ($item->records()->where('status', '!=', 'cancelled')->get() as $tx) {
            $this->transactions->cancel($tx, 'Bỏ tích kế hoạch '.$item->name);
        }
        $recurring = app(RecurringExpenseService::class);
        foreach ($item->contributions()->where('status', 'confirmed')->get() as $c) {
            $recurring->cancelContribution($c);
        }
    }

    /** Ngày mặc định: hôm nay nếu thuộc tháng của khoản, không thì ngày đầu tháng đó. */
    private function defaultDate(Family $family, PlanItem $item): string
    {
        [$start, $end] = $family->periodRange($item->period->year, $item->period->month);
        $today = now()->toDateString();

        return $today < $start->toDateString() || $today > $end->toDateString() ? $start->toDateString() : $today;
    }

    /** Danh mục chi cho gửi tích lũy / trả vay ghi từ kế hoạch. */
    public const SAVING_EXPENSE_CATEGORY = 'Gửi tích lũy';

    public const LOAN_EXPENSE_CATEGORY = 'Trả nợ vay';

    private function isDone(Transaction $t): bool
    {
        return $t->status === 'confirmed' && ($t->kind !== 'expense' || $t->paid_at !== null);
    }
}
