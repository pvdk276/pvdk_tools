<?php

namespace App\Http\Controllers\Finance;

use App\Http\Middleware\EnsureFamilyMember;
use App\Http\Controllers\Controller;
use App\Http\Middleware\MemberWriteGuard;
use App\Models\Finance\CreditCard;
use App\Models\Finance\CreditCardPayment;
use App\Models\Finance\Family;
use App\Services\Finance\CreditCardService;
use Illuminate\Http\Request;

class CreditCardController extends Controller
{
    public function __construct(private CreditCardService $service) {}

    public function index(Request $request, Family $family)
    {
        return $family->creditCards()
            ->when(EnsureFamilyMember::ownOnly(request()), fn ($q) => $q->where('user_id', request()->user()->id))
            ->when(! $request->boolean('include_inactive'), fn ($q) => $q->where('status', 'active'))
            ->get()->map(fn ($c) => $this->summary($c));
    }

    public function store(Request $request, Family $family)
    {
        $card = $family->creditCards()->create($request->validate($this->rules()));

        return response()->json($this->summary($card), 201);
    }

    public function show(Family $family, CreditCard $creditCard)
    {
        return $this->summary($creditCard) + [
            'statements' => $creditCard->statements()->orderByDesc('statement_date')->limit(24)->get(),
            'payments' => $creditCard->payments()->with('account:id,name', 'allocations')->orderByDesc('payment_date')->limit(50)->get(),
        ];
    }

    public function update(Request $request, Family $family, CreditCard $creditCard)
    {
        $rules = collect($this->rules())->map(fn ($r) => str_replace('required', 'sometimes', $r))->all();
        $rules['status'] = 'sometimes|in:active,inactive';
        $creditCard->update($request->validate($rules));

        return $this->summary($creditCard);
    }

    /** Lịch sử biến động dư nợ thẻ (mua, phí, lãi, hoàn, thanh toán). */
    public function entries(Request $request, Family $family, CreditCard $creditCard)
    {
        return $creditCard->entries()->with('transaction:id,category_id,description')
            ->when($request->query('statement_id'), fn ($q, $id) => $q->where('credit_card_statement_id', $id))
            ->when($request->boolean('unbilled'), fn ($q) => $q->whereNull('credit_card_statement_id')->where('entry_type', '!=', 'payment'))
            ->orderByDesc('entry_date')->orderByDesc('id')
            ->paginate($request->integer('per_page', 50));
    }

    public function generateStatement(Request $request, Family $family, CreditCard $creditCard)
    {
        $data = $request->validate([
            'statement_date' => 'required|date',
            'minimum_due' => 'nullable|numeric|min:0',
        ]);

        return response()->json($this->service->generateStatement($creditCard, $data['statement_date'], $data['minimum_due'] ?? null), 201);
    }

    public function storeStatement(Request $request, Family $family, CreditCard $creditCard)
    {
        $data = $request->validate([
            'statement_date' => 'required|date',
            'period_start' => 'nullable|date',
            'period_end' => 'nullable|date',
            'due_date' => 'nullable|date',
            'statement_amount' => 'required|numeric|min:0',
            'minimum_due' => 'nullable|numeric|min:0',
        ]);

        return response()->json($this->service->createManualStatement($creditCard, $data), 201);
    }

    public function pay(Request $request, Family $family, CreditCard $creditCard)
    {
        $data = $request->validate([
            'financial_account_id' => 'required|integer',
            'payment_date' => 'required|date',
            'amount' => 'required|numeric|gt:0',
            'credit_card_statement_id' => 'nullable|integer',
            'note' => 'nullable|string|max:500',
        ]);

        return response()->json($this->service->pay($creditCard, $data), 201);
    }

    public function cancelPayment(Family $family, CreditCard $creditCard, CreditCardPayment $payment)
    {
        return $this->service->cancelPayment($payment);
    }

    private function summary(CreditCard $card): array
    {
        $latest = $card->statements()->orderByDesc('statement_date')->first();
        $debt = $card->currentDebt();
        $nextClose = $card->statementDateFor(now());

        return $card->toArray() + [
            'current_debt' => $debt,
            'available_limit' => $card->availableLimit(),
            'latest_statement' => $latest,
            'next_statement_date' => $nextClose->toDateString(),
            'next_payment_date' => $card->dueDateFor($nextClose)->toDateString(),
            'unbilled_amount' => round((float) $card->entries()->whereNull('voided_at')
                ->whereNull('credit_card_statement_id')->where('entry_type', '!=', 'payment')->sum('amount'), 2),
            // Thành viên chỉ sửa thẻ do mình tạo.
            'can_edit' => MemberWriteGuard::canEdit(request(), $card),
        ];
    }

    private function rules(): array
    {
        return [
            'card_name' => 'required|string|max:100',
            'bank_name' => 'required|string|max:100',
            'network' => 'nullable|in:visa,mastercard,jcb,amex,napas,other',
            'last_four_digits' => 'nullable|digits:4', // không lưu số thẻ đầy đủ/CVV/PIN
            'credit_limit' => 'required|numeric|min:0',
            'statement_day' => 'required|integer|min:1|max:31',
            'payment_due_day' => 'required|integer|min:1|max:31',
            'interest_rate' => 'nullable|numeric|min:0|max:100',
            'opening_debt' => 'nullable|numeric|min:0',
            'note' => 'nullable|string|max:500',
            'color' => 'nullable|regex:/^#[0-9A-Fa-f]{6}$/',
            'pattern' => 'nullable|in:none,stripes,dots,grid,waves,rings,zigzag',
        ];
    }
}
