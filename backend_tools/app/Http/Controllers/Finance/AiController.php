<?php

namespace App\Http\Controllers\Finance;

use App\Http\Controllers\Controller;
use App\Http\Middleware\EnsureFamilyMember;
use App\Models\Finance\Family;
use App\Services\Finance\AiService;
use Illuminate\Http\Request;
use Illuminate\Validation\Rule;

/**
 * Trợ lý AI (Ollama). Các route POST này không ghi dữ liệu: không làm đổi phiên bản cache gia đình
 * và thành viên dùng được (xem EnsureFamilyMember, MemberWriteGuard).
 */
class AiController extends Controller
{
    public function __construct(private AiService $ai) {}

    /** Gợi ý ngắn theo màn hình hiện tại. */
    public function suggestions(Request $request, Family $family)
    {
        $data = $request->validate($this->scopeRules() + ['fresh' => 'nullable|boolean']);
        set_time_limit(180);

        return ['items' => $this->ai->suggestions(
            $family, $data['screen'], ...$this->scope($request, $family, $data), fresh: $request->boolean('fresh'),
        )];
    }

    /** Chat với trợ lý (gửi cả lịch sử hội thoại). */
    public function chat(Request $request, Family $family)
    {
        $data = $request->validate($this->scopeRules() + [
            'messages' => 'required|array|min:1|max:40',
            'messages.*.role' => 'required|in:user,assistant',
            'messages.*.content' => 'required|string|max:4000',
        ]);
        set_time_limit(180);

        return $this->ai->reply($family, $data['messages'], $data['screen'], ...$this->scope($request, $family, $data));
    }

    /** Ghi nhanh bằng một câu: trả {kind, amount, category_id, description, date} để app mở form điền sẵn. */
    public function parse(Request $request, Family $family)
    {
        $data = $request->validate(['text' => 'required|string|max:500']);
        set_time_limit(120);

        return $this->ai->parse($family, $data['text']);
    }

    /**
     * Lựa chọn quen dùng cho form nhập tay: {category_id?, payment_method?, account_id?, card_id?}.
     * Có text (nội dung / tên khoản) → theo từ khóa; không có → mặc định chung của người dùng. Không gọi model.
     */
    public function habits(Request $request, Family $family)
    {
        $data = $request->validate([
            'kind' => 'required|in:expense,income',
            'text' => 'nullable|string|max:255',
        ]);

        return (object) $this->ai->habitDefaults($family, $data['kind'], $data['text'] ?? null);
    }

    /** Máy chủ Ollama có kết nối được không — app ẩn trợ lý khi không kết nối được. */
    public function health()
    {
        return ['online' => $this->ai->online()];
    }

    /** Trạng thái để app tự nhắc (ghi chi tiêu hôm nay, lập kế hoạch, thiết lập ban đầu). Không gọi model. */
    public function status(Request $request, Family $family)
    {
        $data = $request->validate(['member_id' => 'nullable|integer']);
        $memberId = EnsureFamilyMember::ownOnly($request) ? $request->user()->id : ($data['member_id'] ?? null);

        return $this->ai->status($family, $memberId ? (int) $memberId : null);
    }

    /** Nhận dạng ảnh hóa đơn (base64, không kèm tiền tố data:). */
    public function receipt(Request $request, Family $family)
    {
        $data = $request->validate([
            'image' => 'required|string|max:12000000',
            'kind' => 'nullable|in:expense,income',
        ]);
        $image = preg_replace('/^data:image\/[a-z]+;base64,/i', '', $data['image']);
        abort_unless(base64_decode($image, true) !== false, 422, 'Ảnh không hợp lệ.');
        set_time_limit(240);

        return $this->ai->readReceipt($family, $image, $data['kind'] ?? 'expense');
    }

    private function scopeRules(): array
    {
        return [
            'screen' => ['required', 'string', Rule::in(array_keys(AiService::SCREENS))],
            'year' => 'nullable|integer|min:2000|max:2100',
            'month' => 'nullable|integer|min:1|max:12',
            'member_id' => 'nullable|integer',
        ];
    }

    /** [year, month, memberId] — thành viên chỉ xem của mình luôn bị giới hạn về chính họ. */
    private function scope(Request $request, Family $family, array $data): array
    {
        $memberId = EnsureFamilyMember::ownOnly($request) ? $request->user()->id : ($data['member_id'] ?? null);
        abort_if($memberId && ! $family->memberships()->where('member_id', $memberId)->exists(), 422, 'Thành viên không thuộc gia đình.');

        return [$data['year'] ?? now()->year, $data['month'] ?? now()->month, $memberId ? (int) $memberId : null];
    }
}
