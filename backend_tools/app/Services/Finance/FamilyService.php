<?php

namespace App\Services\Finance;

use App\Models\Finance\Category;
use App\Models\Finance\Family;
use App\Models\User;
use Illuminate\Support\Facades\DB;

class FamilyService
{
    public function create(User $owner, array $data): Family
    {
        return DB::transaction(function () use ($owner, $data) {
            $family = Family::create([
                'name' => $data['name'],
                'base_currency' => $data['base_currency'] ?? 'VND',
                'month_start_day' => $data['month_start_day'] ?? 1,
            ]);
            $family->memberships()->create(['member_id' => $owner->id, 'role' => 'owner']);

            foreach (Category::DEFAULT_EXPENSE as $i => $name) {
                $family->categories()->create(['type' => 'expense', 'name' => $name, 'sort_order' => $i]);
            }
            foreach (Category::DEFAULT_INCOME as $i => $name) {
                $family->categories()->create(['type' => 'income', 'name' => $name, 'sort_order' => $i]);
            }
            foreach (['Tiền còn lại', 'Quỹ dự phòng', 'Khoản để dành'] as $i => $name) {
                $family->remainingItems()->create(['name' => $name, 'sort_order' => $i]);
            }
            $family->accounts()->create(['name' => 'Tiền mặt', 'type' => 'cash', 'opening_balance' => 0]);

            return $family;
        });
    }
}
