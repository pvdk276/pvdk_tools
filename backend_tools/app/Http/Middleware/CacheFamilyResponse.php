<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Symfony\Component\HttpFoundation\Response;

/**
 * Cache kết quả các API đọc nặng (báo cáo, kế hoạch, Còn lại…) của gia đình.
 *
 * Khóa gồm phiên bản dữ liệu của gia đình (đổi sau mọi thao tác ghi thành công — xem EnsureFamilyMember),
 * người xem (quyền / bộ lọc riêng), ngày hôm nay (số dự báo, đến hạn tính theo ngày) và đường dẫn + tham số.
 * → Có ghi là tự hết hiệu lực; không ghi gì thì mở lại màn hình / đổi tab / quay lại tháng cũ trả ngay.
 * Chỉ dùng sau `family.member` (cần family_role đã gắn và cơ chế đổi phiên bản).
 */
class CacheFamilyResponse
{
    private const TTL_HOURS = 12;

    /** Tăng khi đổi cấu trúc / cách tính của response → bỏ cache cũ ngay khi deploy. */
    private const SCHEMA = 2;

    public function handle(Request $request, Closure $next)
    {
        if (! $request->isMethod('GET') || $request->boolean('refresh')) {
            return $next($request);
        }
        $family = $request->route('family');
        $familyId = is_object($family) ? $family->getKey() : (int) $family;
        $version = Cache::get(EnsureFamilyMember::versionKey($familyId), '0');
        $query = $request->query();
        ksort($query);
        $key = 'finance:resp:v'.self::SCHEMA.':'.$familyId.':'.$version.':'.$request->user()->id.':'.now()->toDateString().':'
            .md5($request->path().'?'.http_build_query($query));

        $hit = Cache::get($key);
        if (is_string($hit)) {
            return response($hit, 200, ['Content-Type' => 'application/json', 'X-Cache' => 'HIT']);
        }

        $response = $next($request);
        if ($response->getStatusCode() === Response::HTTP_OK
            && str_contains((string) $response->headers->get('Content-Type'), 'json')) {
            Cache::put($key, $response->getContent(), now()->addHours(self::TTL_HOURS));
            $response->headers->set('X-Cache', 'MISS');
            $this->pruneSometimes();
        }

        return $response;
    }

    /** Cache lưu bằng database không tự xóa bản hết hạn: thỉnh thoảng (1/50 lần ghi cache) dọn bớt. */
    private function pruneSometimes(): void
    {
        if (config('cache.default') !== 'database' || random_int(1, 50) !== 1) {
            return;
        }
        rescue(fn () => DB::connection(config('cache.stores.database.connection'))
            ->table(config('cache.stores.database.table', 'cache'))
            ->where('expiration', '<', now()->getTimestamp())
            ->delete(), report: false);
    }
}
