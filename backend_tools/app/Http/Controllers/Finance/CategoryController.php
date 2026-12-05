<?php

namespace App\Http\Controllers\Finance;

use App\Http\Controllers\Controller;
use App\Models\Finance\Category;
use App\Models\Finance\Family;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

class CategoryController extends Controller
{
    public function index(Request $request, Family $family)
    {
        return $family->categories()
            ->when($request->query('type'), fn ($q, $t) => $q->where('type', $t))
            ->when(! $request->boolean('include_hidden'), fn ($q) => $q->where('is_hidden', false))
            ->orderBy('type')->ordered()->get();
    }

    public function store(Request $request, Family $family)
    {
        $data = $request->validate([
            'type' => 'required|in:expense,income',
            'name' => 'required|string|max:100',
            'icon' => 'nullable|string|max:50',
        ]);
        $data['sort_order'] = (int) $family->categories()->where('type', $data['type'])->max('sort_order') + 1;

        return response()->json($family->categories()->create($data), 201);
    }

    /** Sửa/ẩn danh mục. Không có xóa: danh mục đã dùng phải giữ lại để bảo toàn lịch sử. */
    public function update(Request $request, Family $family, Category $category)
    {
        $category->update($request->validate([
            'name' => 'sometimes|string|max:100',
            'icon' => 'nullable|string|max:50',
            'is_hidden' => 'sometimes|boolean',
            'sort_order' => 'sometimes|integer|min:0',
        ]));

        return $category;
    }

    /** Sắp xếp lại danh mục của một loại theo thứ tự ids gửi lên. Mục "Khác" vẫn luôn hiển thị cuối. */
    public function reorder(Request $request, Family $family)
    {
        $data = $request->validate([
            'type' => 'required|in:expense,income',
            'ids' => 'required|array|max:500',
            'ids.*' => 'integer',
        ]);
        $cats = $family->categories()->where('type', $data['type'])->get()->keyBy('id');
        DB::transaction(function () use ($cats, $data) {
            $order = 0;
            foreach (array_unique($data['ids']) as $id) {
                if ($c = $cats->get($id)) {
                    $c->update(['sort_order' => $order++]);
                    $cats->forget($id);
                }
            }
            // Danh mục không có trong danh sách gửi lên: giữ thứ tự cũ, xếp sau.
            foreach ($cats->sortBy('sort_order') as $c) {
                $c->update(['sort_order' => $order++]);
            }
        });

        return $family->categories()->where('type', $data['type'])->ordered()->get();
    }

    public function destroy(Family $family, Category $category)
    {
        abort_if($family->transactions()->where('category_id', $category->id)->exists()
            || $family->budgets()->where('category_id', $category->id)->exists(),
            422, 'Danh mục đã được sử dụng; chỉ có thể ẩn.');
        $category->delete();

        return response()->noContent();
    }
}
