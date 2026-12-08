<?php

namespace App\Services\Finance;

use App\Models\Finance\Transaction;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Illuminate\Validation\ValidationException;

/**
 * Ảnh hóa đơn đính kèm giao dịch: lưu ở đĩa riêng tư (storage/app/private/receipts/{family}/…),
 * chỉ giữ KEEP_DAYS ngày rồi tự xóa (finance:prune-receipts, chạy hằng ngày).
 * Chuyển tiền (cặp chi ↔ thu): hai bên dùng chung một ảnh.
 */
class ReceiptImageService
{
    public const KEEP_DAYS = 30;

    private const DISK = 'local';

    /** Lưu ảnh (base64, có thể kèm tiền tố data:) cho giao dịch; thay ảnh cũ nếu có. */
    public function store(Transaction $tx, string $base64): Transaction
    {
        $raw = base64_decode(preg_replace('/^data:image\/[a-z]+;base64,/i', '', $base64), true);
        $ext = match (true) {
            $raw === false => null,
            str_starts_with($raw, "\xFF\xD8\xFF") => 'jpg',
            str_starts_with($raw, "\x89PNG") => 'png',
            str_starts_with($raw, 'RIFF') && substr($raw, 8, 4) === 'WEBP' => 'webp',
            default => null,
        };
        if ($ext === null) {
            throw ValidationException::withMessages(['image' => 'Ảnh không hợp lệ (chỉ nhận JPG, PNG, WEBP).']);
        }

        $this->delete($tx);
        $path = "receipts/{$tx->family_id}/{$tx->id}_".Str::random(12).".$ext";
        Storage::disk(self::DISK)->put($path, $raw);
        $this->setReceipt($tx, $path, now());

        return $tx;
    }

    /** Nội dung ảnh dạng base64 kèm loại và hạn xóa; null nếu không có / đã bị xóa. */
    public function read(Transaction $tx): ?array
    {
        $path = $tx->receipt_path;
        if (! $path || ! Storage::disk(self::DISK)->exists($path)) {
            return null;
        }

        return [
            'image' => base64_encode(Storage::disk(self::DISK)->get($path)),
            'mime' => match (pathinfo($path, PATHINFO_EXTENSION)) {
                'png' => 'image/png',
                'webp' => 'image/webp',
                default => 'image/jpeg',
            },
            'uploaded_at' => $tx->receipt_uploaded_at?->toIso8601String(),
            'expires_at' => $tx->receipt_uploaded_at?->copy()->addDays(self::KEEP_DAYS)->toDateString(),
        ];
    }

    /** Xóa ảnh của giao dịch (và bên kia của cặp chuyển tiền). */
    public function delete(Transaction $tx): void
    {
        if (! $tx->receipt_path) {
            return;
        }
        Storage::disk(self::DISK)->delete($tx->receipt_path);
        $this->setReceipt($tx, null, null);
    }

    /** Xóa mọi ảnh đã lưu quá KEEP_DAYS ngày. Trả số ảnh đã xóa. */
    public function prune(): int
    {
        $count = 0;
        Transaction::query()
            ->whereNotNull('receipt_path')
            ->where('receipt_uploaded_at', '<', now()->subDays(self::KEEP_DAYS))
            ->select('receipt_path')->distinct()
            ->pluck('receipt_path')
            ->chunk(200)
            ->each(function ($paths) use (&$count) {
                Storage::disk(self::DISK)->delete($paths->all());
                Transaction::query()->whereIn('receipt_path', $paths)
                    ->update(['receipt_path' => null, 'receipt_uploaded_at' => null]);
                $count += $paths->count();
            });

        return $count;
    }

    /** Ghi đường dẫn ảnh cho giao dịch và bên kia của cặp chuyển tiền (không đổi updated_at / người sửa). */
    private function setReceipt(Transaction $tx, ?string $path, $at): void
    {
        Transaction::query()->whereKey(array_filter([$tx->id, $tx->transfer_pair_id]))
            ->update(['receipt_path' => $path, 'receipt_uploaded_at' => $at]);
        $tx->forceFill(['receipt_path' => $path, 'receipt_uploaded_at' => $at])->syncOriginal();
    }
}
