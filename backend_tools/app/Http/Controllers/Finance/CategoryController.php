<?php

namespace App\Http\Controllers\Finance;

use App\Http\Controllers\Controller;
use App\Models\Finance\Category;
use App\Models\Finance\Family;
use Illuminate\Http\Request;

class CategoryController extends Controller
{
    public function index(Request $request, Family $family)
    {
        return $family->categories()
            ->when($request->query('type'), fn ($q, $t) => $q->where('type', $t))
            ->when(! $request->boolean('include_hidden'), fn ($q) => $q->where('is_hidden', false))
            ->orderBy('type')->orderBy('sort_order')->get();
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

    public function destroy(Family $family, Category $category)
    {
        abort_if($family->transactions()->where('category_id', $category->id)->exists()
            || $family->budgets()->where('category_id', $category->id)->exists(),
            422, 'Danh mục đã được sử dụng; chỉ có thể ẩn.');
        $category->delete();

        return response()->noContent();
    }
}
