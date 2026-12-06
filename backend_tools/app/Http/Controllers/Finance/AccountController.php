<?php

namespace App\Http\Controllers\Finance;

use App\Http\Controllers\Controller;
use App\Http\Middleware\EnsureFamilyMember;
use App\Http\Middleware\MemberWriteGuard;
use App\Models\Finance\Family;
use App\Models\Finance\FinancialAccount;
use Illuminate\Http\Request;

class AccountController extends Controller
{
    public function index(Request $request, Family $family)
    {
        return $family->accounts()
            ->when(EnsureFamilyMember::ownOnly(request()), fn ($q) => $q->where('user_id', request()->user()->id))
            ->when(! $request->boolean('include_inactive'), fn ($q) => $q->where('status', 'active'))
            ->orderBy('type')->orderBy('name')->get()
            ->map(fn ($a) => $this->present($request, $a));
    }

    public function store(Request $request, Family $family)
    {
        $data = $request->validate([
            'name' => 'required|string|max:100',
            'type' => 'required|in:cash,bank,ewallet',
            'opening_balance' => 'nullable|numeric',
            'opening_date' => 'nullable|date',
            'note' => 'nullable|string|max:500',
            'color' => 'nullable|regex:/^#[0-9A-Fa-f]{6}$/',
            'pattern' => 'nullable|in:none,stripes,dots,grid,waves,rings,zigzag',
        ]);
        $account = $family->accounts()->create($data);

        return response()->json($this->present($request, $account), 201);
    }

    public function show(Request $request, Family $family, FinancialAccount $account)
    {
        return $this->present($request, $account);
    }

    public function update(Request $request, Family $family, FinancialAccount $account)
    {
        $rules = [
            'name' => 'sometimes|string|max:100',
            'status' => 'sometimes|in:active,inactive',
            'note' => 'nullable|string|max:500',
            'color' => 'nullable|regex:/^#[0-9A-Fa-f]{6}$/',
            'pattern' => 'nullable|in:none,stripes,dots,grid,waves,rings,zigzag',
        ];
        // Chỉ được sửa số dư đầu kỳ khi tài khoản chưa có phát sinh.
        if (! $account->entries()->exists()) {
            $rules['opening_balance'] = 'sometimes|numeric';
            $rules['type'] = 'sometimes|in:cash,bank,ewallet';
        }
        $account->update($request->validate($rules));

        return $this->present($request, $account);
    }

    /** Số dư hiện tại + quyền sửa của người dùng (thành viên chỉ sửa ví do mình tạo). */
    private function present(Request $request, FinancialAccount $account): array
    {
        return $account->toArray() + [
            'current_balance' => $account->currentBalance(),
            'can_edit' => MemberWriteGuard::canEdit($request, $account),
        ];
    }

    /** Lịch sử dòng tiền của tài khoản. */
    public function entries(Request $request, Family $family, FinancialAccount $account)
    {
        return $account->entries()
            ->when($request->query('from'), fn ($q, $d) => $q->whereDate('entry_date', '>=', $d))
            ->when($request->query('to'), fn ($q, $d) => $q->whereDate('entry_date', '<=', $d))
            ->orderByDesc('entry_date')->orderByDesc('id')
            ->paginate($request->integer('per_page', 50));
    }
}
