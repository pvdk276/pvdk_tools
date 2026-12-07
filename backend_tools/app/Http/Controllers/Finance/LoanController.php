<?php

namespace App\Http\Controllers\Finance;

use App\Http\Middleware\EnsureFamilyMember;
use App\Http\Controllers\Controller;
use App\Models\Finance\Family;
use App\Models\Finance\Liability;
use App\Models\Finance\LiabilitySchedule;
use App\Models\Finance\LoanScheduleVersion;
use App\Services\Finance\LoanService;
use Illuminate\Http\Request;
use Illuminate\Validation\ValidationException;
use Carbon\CarbonImmutable;

class LoanController extends Controller
{
    public function __construct(private LoanService $service) {}

    public function index(Family $family)
    {
        return $family->liabilities()->when(EnsureFamilyMember::ownOnly(request()), fn ($q) => $q->assignedTo(request()->user()->id))->orderBy('status')->orderBy('name')->get()->map(fn ($l) => $this->summary($l));
    }

    public function store(Request $request, Family $family)
    {
        $data = $request->validate([
            'name' => 'required|string|max:150',
            'lender' => 'required|string|max:150',
            'contract_no' => 'nullable|string|max:100',
            'disbursed_at' => 'required|date',
            'original_principal' => 'required|numeric|gt:0',
            'tracking_principal' => 'nullable|numeric|gt:0',
            'tracking_start_date' => 'nullable|date',
            'annual_interest_rate' => 'required|numeric|min:0|max:100',
            'interest_type' => 'nullable|in:fixed,floating',
            'day_count' => 'nullable|in:actual_365,actual_360,30_360',
            'interest_method' => 'nullable|in:reducing_balance,flat',
            'repayment_method' => 'required|in:equal_principal,annuity,custom',
            'rate_periods' => 'nullable|array',
            'rate_periods.*.effective_from' => 'required|date',
            'rate_periods.*.annual_rate' => 'required|numeric|min:0|max:100',
            'rate_periods.*.note' => 'nullable|string|max:255',
            'payment_day' => 'nullable|integer|min:1|max:31',
            'first_payment_date' => 'required|date',
            'term_periods' => 'required|integer|min:1|max:600',
            'maturity_date' => 'nullable|date|after_or_equal:first_payment_date',
            'prepayment_fee_rate' => 'nullable|numeric|min:0|max:100',
            'receive_account_id' => 'nullable|integer',
            'note' => 'nullable|string|max:1000',
            'custom_rows' => 'required_if:repayment_method,custom|array',
            'custom_rows.*.due_date' => 'required|date',
            'custom_rows.*.planned_principal' => 'required|numeric|min:0',
            'custom_rows.*.planned_interest' => 'nullable|numeric|min:0',
            'custom_rows.*.planned_fee' => 'nullable|numeric|min:0',
            'assignee_id' => 'nullable|integer',
        ]);
        if (array_key_exists('assignee_id', $data)) {
            $data['assignee_id'] = Liability::validAssignee($family->id, $data['assignee_id']);
        }

        return response()->json($this->summary($this->service->create($family, $data)), 201);
    }

    public function show(Family $family, Liability $liability)
    {
        $version = $liability->appliedVersion()->with('rows')->first();

        return $this->summary($liability) + [
            'schedule_version' => $version,
            'payments' => $liability->payments()->with('account:id,name')->orderByDesc('payment_date')->get(),
            'pending_preview' => $liability->versions()->where('status', 'preview')->latest('id')->first(),
        ];
    }

    /**
     * Sửa toàn bộ thông tin khoản vay. Thông số tính lịch thay đổi không tự ghi đè lịch đang áp dụng:
     * người dùng nhấn "Tính toán lại" hoặc "Khớp với ngân hàng".
     */
    public function update(Request $request, Family $family, Liability $liability)
    {
        $data = $request->validate([
            'name' => 'sometimes|string|max:150',
            'lender' => 'sometimes|string|max:150',
            'contract_no' => 'nullable|string|max:100',
            'disbursed_at' => 'sometimes|date',
            'original_principal' => 'sometimes|numeric|gt:0',
            'tracking_principal' => 'sometimes|numeric|gt:0',
            'tracking_start_date' => 'sometimes|date',
            'annual_interest_rate' => 'sometimes|numeric|min:0|max:100',
            'interest_type' => 'sometimes|in:fixed,floating',
            'day_count' => 'sometimes|in:actual_365,actual_360,30_360',
            'interest_method' => 'sometimes|in:reducing_balance,flat',
            'repayment_method' => 'sometimes|in:equal_principal,annuity,custom',
            'payment_day' => 'sometimes|integer|min:1|max:31',
            'first_payment_date' => 'sometimes|date',
            'term_periods' => 'sometimes|integer|min:1|max:600',
            'maturity_date' => 'nullable|date',
            'prepayment_fee_rate' => 'nullable|numeric|min:0|max:100',
            'status' => 'sometimes|in:active,settled,paused,closed',
            'note' => 'nullable|string|max:1000',
            'assignee_id' => 'nullable|integer',
        ]);
        if (array_key_exists('assignee_id', $data)) {
            $data['assignee_id'] = Liability::validAssignee($family->id, $data['assignee_id']);
        }
        // Ngày trả hàng tháng luôn theo ngày của kỳ trả đầu tiên.
        if (isset($data['first_payment_date'])) {
            $data['payment_day'] = CarbonImmutable::parse($data['first_payment_date'])->day;
        }
        $liability->update($data);

        // Thông tin tính lịch thay đổi → tạo lại lịch ngay (khi chưa có thanh toán ghi trên app).
        $scheduleFields = ['original_principal', 'tracking_principal', 'tracking_start_date', 'annual_interest_rate', 'day_count',
            'interest_method', 'repayment_method', 'payment_day', 'first_payment_date', 'term_periods', 'maturity_date'];
        $warning = null;
        if ($liability->wasChanged($scheduleFields)) {
            try {
                $this->service->rebuild($liability->fresh());
            } catch (ValidationException $e) {
                $warning = collect($e->errors())->flatten()->first();
            }
        }

        return $this->summary($liability->fresh()) + ['warning' => $warning];
    }

    /** Khớp với ngân hàng: ngày + số tiền kỳ tới + ngày đáo hạn → lịch mới áp dụng ngay; các kỳ trước xem như đã trả. */
    public function syncBank(Request $request, Family $family, Liability $liability)
    {
        $data = $request->validate([
            'next_due_date' => 'required|date',
            'next_amount' => 'required_without:outstanding_principal|nullable|numeric|gt:0',
            'maturity_date' => 'required|date|after_or_equal:next_due_date',
            'outstanding_principal' => 'nullable|numeric|gt:0',
            'annual_interest_rate' => 'nullable|numeric|min:0|max:100',
            'repayment_method' => 'nullable|in:equal_principal,annuity',
            'interest_method' => 'nullable|in:reducing_balance,flat',
            'day_count' => 'nullable|in:actual_365,actual_360,30_360',
            'payment_day' => 'nullable|integer|min:1|max:31',
        ]);
        $this->service->syncWithBank($liability, $data);

        return $this->show($family, $liability->fresh());
    }

    /** Lãi suất theo từng tháng. Sau khi lưu, nhấn "Tính toán lại" để xem trước lịch mới. */
    public function ratePeriods(Family $family, Liability $liability)
    {
        return $liability->ratePeriods()->get();
    }

    public function setRatePeriods(Request $request, Family $family, Liability $liability)
    {
        $data = $request->validate([
            'rate_periods' => 'present|array',
            'rate_periods.*.effective_from' => 'required|date',
            'rate_periods.*.annual_rate' => 'required|numeric|min:0|max:100',
            'rate_periods.*.note' => 'nullable|string|max:255',
        ]);
        $this->service->setRatePeriods($liability, $data['rate_periods']);

        return $liability->ratePeriods()->get();
    }

    public function pay(Request $request, Family $family, Liability $liability)
    {
        $data = $request->validate([
            'liability_schedule_id' => 'nullable|integer',
            'financial_account_id' => 'required|integer',
            'payment_date' => 'required|date',
            'principal_paid' => 'nullable|numeric|min:0',
            'interest_paid' => 'nullable|numeric|min:0',
            'fee_paid' => 'nullable|numeric|min:0',
            'note' => 'nullable|string|max:500',
        ]);

        return response()->json($this->service->recordPayment($liability, $data), 201);
    }

    public function prepay(Request $request, Family $family, Liability $liability)
    {
        $data = $request->validate([
            'payment_date' => 'required|date',
            'principal_amount' => 'required|numeric|gt:0',
            'interest_amount' => 'nullable|numeric|min:0',
            'fee_amount' => 'nullable|numeric|min:0',
            'financial_account_id' => 'required|integer',
            'mode' => 'required|in:reduce_payment,reduce_term',
            'note' => 'nullable|string|max:500',
        ]);

        return response()->json($this->service->prepay($liability, $data), 201);
    }

    public function recalculate(Request $request, Family $family, Liability $liability)
    {
        $data = $request->validate([
            'mode' => 'required|in:reduce_payment,reduce_term',
            'annual_interest_rate' => 'nullable|numeric|min:0|max:100',
            'repayment_method' => 'nullable|in:equal_principal,annuity',
            'interest_method' => 'nullable|in:reducing_balance,flat',
            'day_count' => 'nullable|in:actual_365,actual_360,30_360',
            'remaining_periods' => 'nullable|integer|min:1|max:600',
            'maturity_date' => 'nullable|date',
            'fixed_amount' => 'nullable|numeric|gt:0',
            'first_due_date' => 'nullable|date',
            'effective_date' => 'nullable|date',
            'reason' => 'nullable|string|max:255',
        ]);

        return response()->json($this->service->recalculate($liability, $data), 201);
    }

    public function importSchedule(Request $request, Family $family, Liability $liability)
    {
        $data = $request->validate([
            'is_bank_official' => 'nullable|boolean',
            'reason' => 'nullable|string|max:255',
            'rows' => 'required|array|min:1',
            'rows.*.due_date' => 'required|date',
            'rows.*.planned_principal' => 'required|numeric|min:0',
            'rows.*.planned_interest' => 'nullable|numeric|min:0',
            'rows.*.planned_fee' => 'nullable|numeric|min:0',
        ]);

        return response()->json($this->service->importSchedule($liability, $data['rows'], (bool) ($data['is_bank_official'] ?? false), $data['reason'] ?? null), 201);
    }

    public function versions(Family $family, Liability $liability)
    {
        return $liability->versions()->with('creator:id,name')->orderByDesc('version_number')->get();
    }

    public function showVersion(Family $family, Liability $liability, LoanScheduleVersion $version)
    {
        return $version->load('rows');
    }

    public function applyVersion(Family $family, Liability $liability, LoanScheduleVersion $version)
    {
        return $this->service->applyVersion($version);
    }

    public function cancelVersion(Family $family, Liability $liability, LoanScheduleVersion $version)
    {
        return $this->service->cancelVersion($version);
    }

    /** Xoá một bản trong lịch sử tính toán (không phải bản đang áp dụng). */
    public function destroyVersion(Family $family, Liability $liability, LoanScheduleVersion $version)
    {
        abort_unless((int) $version->liability_id === (int) $liability->id, 404);
        $this->service->deleteVersion($version);

        return response()->noContent();
    }

    /** Áp dụng lại một bản cũ vào hiện tại: tạo bản xem trước mới (giữ các kỳ đã thanh toán). */
    public function restoreVersion(Family $family, Liability $liability, LoanScheduleVersion $version)
    {
        abort_unless((int) $version->liability_id === (int) $liability->id, 404);

        return response()->json($this->service->restoreVersion($version), 201);
    }

    public function updateSchedule(Request $request, Family $family, Liability $liability, LiabilitySchedule $schedule)
    {
        return $this->service->editRow($schedule, $request->validate([
            'due_date' => 'sometimes|date',
            'planned_principal' => 'sometimes|numeric|min:0',
            'planned_interest' => 'sometimes|numeric|min:0',
            'planned_fee' => 'sometimes|numeric|min:0',
            'note' => 'nullable|string|max:500',
            'reason' => 'nullable|string|max:255',
        ]));
    }

    private function summary(Liability $loan): array
    {
        $version = $loan->appliedVersion()->first();
        $next = $version?->rows()->whereIn('status', ['unpaid', 'partial'])->orderBy('period_no')->first();

        $rates = $loan->rateSchedule();
        $current = (float) $loan->annual_interest_rate;
        foreach ($rates as $r) {
            if ($r['from'] <= now()->toDateString()) {
                $current = $r['rate'];
            }
        }

        return $loan->toArray() + [
            'rate_periods' => $loan->ratePeriods()->get(),
            'current_rate' => $current,
            'outstanding_principal' => $loan->outstandingPrincipal(),
            'next_due' => $next,
            'projected_end_date' => $version?->projected_end_date?->toDateString(),
            'remaining_interest' => (float) ($version?->rows()->whereIn('status', ['unpaid', 'partial'])->sum('planned_interest') ?? 0),
        ];
    }
}
