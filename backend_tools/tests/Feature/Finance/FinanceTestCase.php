<?php

namespace Tests\Feature\Finance;

use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

abstract class FinanceTestCase extends TestCase
{
    use RefreshDatabase;

    protected User $user;
    protected int $familyId;
    protected int $bankId;

    protected function setUp(): void
    {
        parent::setUp();
        $this->user = User::factory()->create();
        Sanctum::actingAs($this->user);
        $this->familyId = $this->postJson('/api/finance/families', ['name' => 'Nhà A'])->assertCreated()->json('id');
        $this->bankId = $this->api('post', 'accounts', ['name' => 'VCB', 'type' => 'bank', 'opening_balance' => 10_000_000])
            ->assertCreated()->json('id');
    }

    protected function api(string $method, string $path, array $data = [])
    {
        return $this->json(strtoupper($method), "/api/finance/families/{$this->familyId}/{$path}", $data);
    }

    protected function categoryId(string $type, string $name = null): int
    {
        $cats = collect($this->api('get', "categories?type={$type}")->json());

        return $name ? $cats->firstWhere('name', $name)['id'] : $cats->first()['id'];
    }

    protected function balance(int $accountId): float
    {
        return (float) $this->api('get', "accounts/{$accountId}")->json('current_balance');
    }

    protected function createCard(array $overrides = []): int
    {
        return $this->api('post', 'credit-cards', $overrides + [
            'card_name' => 'Visa Platinum',
            'bank_name' => 'ACB',
            'network' => 'visa',
            'last_four_digits' => '1234',
            'credit_limit' => 50_000_000,
            'statement_day' => 20,
            'due_days_after_statement' => 15,
        ])->assertCreated()->json('id');
    }

    protected function dashboard(int $year = 2026, int $month = 12): array
    {
        return $this->api('get', "dashboard?year={$year}&month={$month}")->assertOk()->json();
    }
}
