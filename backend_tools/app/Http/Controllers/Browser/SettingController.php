<?php

namespace App\Http\Controllers\Browser;

use App\Http\Controllers\Controller;
use App\Models\Browser\BrowserSetting;
use App\Models\Browser\BrowserSpace;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

/** Cài đặt app_browser đồng bộ theo tài khoản; điện thoại sửa được cả nhóm `tv`. */
class SettingController extends Controller
{
    use HandlesBackground;

    public function show(Request $request, string $scope)
    {
        return $this->find($request, $scope)->toApi();
    }

    /** Chỉ ghi các mục được gửi lên, giữ nguyên mục khác. */
    public function update(Request $request, string $scope)
    {
        $data = $request->validate([
            'zoom' => 'sometimes|numeric|between:0.5,2.5',
            'lock_after' => 'sometimes|integer|in:0,60,300,900',
            // Chặn quảng cáo: 0 tắt, 1 nhẹ, 2 vừa, 3 mạnh.
            'ad_level' => 'sometimes|integer|between:0,3',
            // TV, khi xem phim: tự phóng toàn màn hình, vẽ video trực tiếp.
            'auto_fullscreen' => 'sometimes|boolean:strict',
            'direct_video' => 'sometimes|boolean:strict',
            // Màu mặc định của app (space Chung); null = màu gốc.
            'color' => 'sometimes|nullable|integer|between:0,16777215',
            // Widget ở trang bắt đầu của space Chung.
            'widget' => ['sometimes', ...BrowserSpace::WIDGET],
        ]);

        return DB::transaction(function () use ($request, $scope, $data) {
            $s = $this->find($request, $scope, lock: true);
            $s->data = array_merge($s->data ?? [], $data);
            $s->save();

            return $s->toApi();
        });
    }

    public function background(Request $request, string $scope)
    {
        return $this->sendBackground($request, $this->find($request, $scope));
    }

    public function saveBackground(Request $request, string $scope)
    {
        return $this->storeBackground($request, fn () => $this->find($request, $scope, lock: true));
    }

    public function destroyBackground(Request $request, string $scope)
    {
        return $this->replaceBackground(fn () => $this->find($request, $scope, lock: true), null);
    }

    private function find(Request $request, string $scope, bool $lock = false): BrowserSetting
    {
        $key = ['user_id' => $request->user()->id, 'scope' => $scope];
        $s = BrowserSetting::where($key)->when($lock, fn ($q) => $q->lockForUpdate())->first();
        if (! $s) {
            $s = new BrowserSetting(['scope' => $scope]);
            $s->user_id = $key['user_id'];
        }

        return $s;
    }
}
