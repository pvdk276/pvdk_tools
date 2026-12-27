<?php

use App\Http\Controllers\AuthController;
use App\Http\Controllers\Browser\BrowserController;
use App\Http\Controllers\Browser\ChatController;
use App\Http\Controllers\Browser\FamilyController as BrowserFamilyController;
use App\Http\Controllers\Browser\HistoryController;
use App\Http\Controllers\Browser\PasswordController;
use App\Http\Controllers\Browser\SettingController;
use App\Http\Controllers\Browser\ShareRelayController;
use App\Http\Controllers\Browser\SpaceController;
use App\Http\Controllers\Finance\AccountController;
use App\Http\Controllers\Finance\AiController;
use App\Http\Controllers\Finance\AssetController;
use App\Http\Controllers\Finance\BudgetController;
use App\Http\Controllers\Finance\CategoryController;
use App\Http\Controllers\Finance\CreditCardController;
use App\Http\Controllers\Finance\ExpenseGroupController;
use App\Http\Controllers\Finance\FamilyController;
use App\Http\Controllers\Finance\LoanController;
use App\Http\Controllers\Finance\PlanController;
use App\Http\Controllers\Finance\PlanItemController;
use App\Http\Controllers\Finance\RecurringExpenseController;
use App\Http\Controllers\Finance\RemainingController;
use App\Http\Controllers\Finance\ReportController;
use App\Http\Controllers\Finance\StockPortfolioController;
use App\Http\Controllers\Finance\TransactionController;
use App\Http\Controllers\Navigation\NavigationController;
use App\Http\Controllers\Vietlott\VietlottController;
use Illuminate\Support\Facades\Route;

/*
| Xác thực dùng chung cho mọi tool.
*/
Route::prefix('auth')->group(function () {
    Route::post('register', [AuthController::class, 'register'])->middleware('throttle:10,1');
    Route::post('login', [AuthController::class, 'login'])->middleware('throttle:10,1');
    Route::middleware('auth:sanctum')->group(function () {
        Route::get('me', [AuthController::class, 'me']);
        Route::post('logout', [AuthController::class, 'logout']);
    });
});

/*
| Tool: Dẫn Đường (app_navigation, cả Android Auto). Tìm kiếm / thông tin đường không cần đăng nhập
| (throttle theo IP); đồng bộ yêu thích + ghi chú cần đăng nhập (tài khoản dùng chung /auth).
*/
// Throttle cùng khóa (tên miền + IP) nếu không có prefix: mỗi nhóm một prefix để đếm riêng.
Route::prefix('navigation')->middleware('app:navigation')->group(function () {
    Route::middleware('throttle:120,1,nav')->group(function () {
        Route::get('categories', [NavigationController::class, 'categories']);
        Route::get('nearby', [NavigationController::class, 'nearby']);
        Route::get('search', [NavigationController::class, 'search']);
        Route::get('place', [NavigationController::class, 'place']);
        Route::get('reverse', [NavigationController::class, 'reverse']);
        Route::get('ai/health', [NavigationController::class, 'aiHealth']);
        Route::get('status', [NavigationController::class, 'status']);
    });
    // Gọi định kỳ khi xe chạy (mỗi 30–50 m hoặc 20 giây; cao tốc ~1 lần / 1–2 giây).
    Route::get('road', [NavigationController::class, 'road'])->middleware('throttle:120,1,nav-road');
    // Tải trước dữ liệu đường cả ô ~2 km (khoảng 1 lần / 1–2 km khi lái).
    Route::get('road/area', [NavigationController::class, 'roadArea'])->middleware('throttle:30,1,nav-area');
    // Biển báo đã lưu trong khung bản đồ (vẽ lên bản đồ khi sửa biển).
    Route::get('road/map', [NavigationController::class, 'roadMap'])->middleware('throttle:60,1,nav-map');
    Route::post('sync', [NavigationController::class, 'sync'])->middleware(['auth:sanctum', 'throttle:30,1,nav-sync']);
    // Vùng bản đồ chọn lưu: máy chủ tải sẵn dữ liệu đường (nav:road-regions), app tải về máy để dùng khi mất mạng.
    Route::middleware(['auth:sanctum', 'throttle:60,1,nav-region'])->group(function () {
        Route::get('road/regions', [NavigationController::class, 'regions']);
        Route::post('road/regions', [NavigationController::class, 'storeRegion']);
        Route::post('road/regions/{id}/refresh', [NavigationController::class, 'refreshRegion'])->whereNumber('id');
        Route::delete('road/regions/{id}', [NavigationController::class, 'destroyRegion'])->whereNumber('id');
        Route::get('road/regions/{id}/tiles', [NavigationController::class, 'regionTiles'])->whereNumber('id');
        Route::get('road/regions/{id}/stats', [NavigationController::class, 'regionStats'])->whereNumber('id');
    });
    Route::post('ai/chat', [NavigationController::class, 'chat'])->middleware('throttle:20,1,nav-ai');
});

/*
| Tool: Vietlott (app_vietlot). Kết quả xổ số app tự tải từ kho dữ liệu mở; máy chủ chỉ lưu hồ sơ tử vi
| và gọi Ollama (xem bói, lập lịch mua vé) — cần đăng nhập bằng tài khoản dùng chung /auth.
*/
// Giá trị Jackpot là dữ liệu công khai: không cần đăng nhập.
Route::prefix('vietlott')->middleware(['app:vietlott', 'throttle:60,1,vietlott-public'])->group(function () {
    Route::get('jackpots', [VietlottController::class, 'jackpots']);
});
Route::prefix('vietlott')->middleware(['auth:sanctum', 'app:vietlott'])->group(function () {
    Route::post('sync', [VietlottController::class, 'sync'])->middleware('throttle:30,1,vietlott-sync');
    Route::middleware('throttle:60,1,vietlott')->group(function () {
        Route::get('profile', [VietlottController::class, 'profile']);
        Route::put('profile', [VietlottController::class, 'updateProfile']);
        Route::put('fortune', [VietlottController::class, 'saveFortune']);
    });
    Route::middleware('throttle:10,1,vietlott-ai')->group(function () {
        Route::post('fortune', [VietlottController::class, 'generateFortune']);
        Route::post('schedule', [VietlottController::class, 'generateSchedule']);
    });
});

/*
| Tool: KP Browser (app_browser: Android TV + điện thoại). TV đăng nhập bằng mã 6 số duyệt trên điện thoại;
| máy chủ giữ danh sách TV + trang yêu thích và ký quyền kênh Pusher dùng để điều khiển TV.
*/
Route::prefix('browser')->middleware('app:browser')->group(function () {
    Route::post('pair', [BrowserController::class, 'pairStart'])->middleware('throttle:10,1,browser-pair');
    Route::post('pair/poll', [BrowserController::class, 'pairPoll'])->middleware('throttle:60,1,browser-poll');
    Route::middleware('auth:sanctum')->group(function () {
        Route::post('pair/approve', [BrowserController::class, 'pairApprove'])->middleware('throttle:10,1,browser-approve');
        // Gửi tệp qua máy chủ khi hai máy không nối trực tiếp được (mỗi khúc ~0,9 MB).
        Route::prefix('share/relay/{id}')->where(['id' => '[A-Za-z0-9_-]{16}', 'n' => '[0-9]{1,7}'])
            ->middleware('throttle:1800,1,browser-relay')->group(function () {
                Route::put('{n}', [ShareRelayController::class, 'store']);
                Route::get('{n}', [ShareRelayController::class, 'show']);
                Route::delete('/', [ShareRelayController::class, 'destroy']);
            });
        // Nhắn tin trong gia đình. Tệp tải lên từng khúc ~0,9 MB; ảnh / video tải về nhiều yêu cầu nhỏ.
        Route::prefix('chat')->where(['thread' => '[fu][0-9]{1,12}', 'id' => '[0-9]{1,18}'])->group(function () {
            Route::put('uploads/{upload}/{offset}', [ChatController::class, 'upload'])
                ->where(['upload' => '[A-Za-z0-9_-]{16}', 'offset' => '[0-9]{1,12}'])->middleware('throttle:1200,1,browser-upload');
            Route::middleware('throttle:600,1,browser-chat')->group(function () {
                Route::get('threads', [ChatController::class, 'threads']);
                Route::get('threads/{thread}/messages', [ChatController::class, 'messages']);
                Route::post('threads/{thread}/messages', [ChatController::class, 'store'])->middleware('throttle:60,1,browser-chat-send');
                Route::post('threads/{thread}/read', [ChatController::class, 'read']);
                Route::get('messages/{id}', [ChatController::class, 'show']);
                Route::delete('messages/{id}', [ChatController::class, 'destroy']);
                Route::put('messages/{id}/location', [ChatController::class, 'move']);
                Route::delete('messages/{id}/location', [ChatController::class, 'stopLive']);
                Route::get('messages/{id}/file', [ChatController::class, 'file']);
                Route::get('messages/{id}/thumb', [ChatController::class, 'thumb']);
                Route::post('push', [ChatController::class, 'pushToken']);
            });
        });
        Route::middleware('throttle:120,1,browser')->group(function () {
            Route::get('history', [HistoryController::class, 'index']);
            Route::post('history', [HistoryController::class, 'store']);
            Route::delete('history', [HistoryController::class, 'destroy']);
            Route::get('devices', [BrowserController::class, 'devices']);
            Route::put('devices/{uid}', [BrowserController::class, 'saveDevice'])->whereUuid('uid');
            Route::delete('devices/{uid}', [BrowserController::class, 'destroyDevice'])->whereUuid('uid');
            Route::put('devices/{uid}/family', [BrowserController::class, 'shareDevice'])->whereUuid('uid');
            // Gia đình (chung với app Finance): thành viên điều khiển được TV mà chủ TV chia sẻ.
            Route::get('families', [BrowserFamilyController::class, 'index']);
            Route::post('families', [BrowserFamilyController::class, 'store']);
            Route::post('families/{family}/members', [BrowserFamilyController::class, 'addMember'])->middleware('family.member:admin');
            Route::delete('families/{family}/members/{user}', [BrowserFamilyController::class, 'removeMember'])->middleware('family.member');
            Route::get('realtime', [BrowserController::class, 'realtime']);
            Route::post('realtime/auth', [BrowserController::class, 'realtimeAuth']);
            Route::get('share', [BrowserController::class, 'share']);
            Route::post('share/auth', [BrowserController::class, 'shareAuth']);
            Route::get('bookmarks', [BrowserController::class, 'bookmarks']);
            Route::post('bookmarks', [BrowserController::class, 'saveBookmark']);
            Route::delete('bookmarks', [BrowserController::class, 'destroyBookmark']);
            // Space: mỗi space một bộ yêu thích riêng (tham số `space` của bookmarks).
            Route::get('spaces', [SpaceController::class, 'index']);
            Route::put('spaces/{uid}', [SpaceController::class, 'save'])->whereUuid('uid');
            Route::delete('spaces/{uid}', [SpaceController::class, 'destroy'])->whereUuid('uid');
            Route::get('spaces/{uid}/background', [SpaceController::class, 'background'])->whereUuid('uid');
            Route::put('spaces/{uid}/background', [SpaceController::class, 'saveBackground'])->whereUuid('uid');
            Route::delete('spaces/{uid}/background', [SpaceController::class, 'destroyBackground'])->whereUuid('uid');
            // Yêu thích của chế độ riêng tư: danh sách tách hẳn, TV không tải.
            Route::get('private-bookmarks', [BrowserController::class, 'bookmarks'])->defaults('private', true);
            Route::post('private-bookmarks', [BrowserController::class, 'saveBookmark'])->defaults('private', true);
            Route::delete('private-bookmarks', [BrowserController::class, 'destroyBookmark'])->defaults('private', true);
            // Mật khẩu đã lưu: mã hóa đầu cuối, máy chủ không đọc được.
            Route::get('passwords', [PasswordController::class, 'index']);
            Route::post('passwords', [PasswordController::class, 'sync']);
            Route::put('passwords/vault', [PasswordController::class, 'saveVault']);
            Route::delete('passwords/vault', [PasswordController::class, 'destroyVault']);
            // Cài đặt + ảnh nền theo tài khoản: TV nạp từ đây, không lưu trên máy.
            Route::prefix('settings/{scope}')->whereIn('scope', ['tv', 'phone'])->group(function () {
                Route::get('/', [SettingController::class, 'show']);
                Route::put('/', [SettingController::class, 'update']);
                Route::get('background', [SettingController::class, 'background']);
                Route::put('background', [SettingController::class, 'saveBackground']);
                Route::delete('background', [SettingController::class, 'destroyBackground']);
            });
        });
    });
});

/*
| Tool: Family Finance
*/
Route::prefix('finance')->middleware(['auth:sanctum', 'app:finance'])->group(function () {
    Route::get('families', [FamilyController::class, 'index']);
    Route::post('families', [FamilyController::class, 'store']);

    Route::prefix('families/{family}')->middleware(['family.member', 'member.guard'])->scopeBindings()->group(function () {
        Route::get('/', [FamilyController::class, 'show']);
        Route::put('/', [FamilyController::class, 'update'])->middleware('family.member:admin');
        Route::delete('/', [FamilyController::class, 'destroy'])->middleware('family.member:owner');
        // Giao diện (màu, nền thẻ Còn lại…) của chính người dùng ở hộ này.
        Route::get('appearance', [FamilyController::class, 'appearance']);
        Route::put('appearance', [FamilyController::class, 'updateAppearance']);
        Route::get('period-notes', [FamilyController::class, 'notes']);
        Route::put('period-notes', [FamilyController::class, 'updateNote']);
        Route::post('members', [FamilyController::class, 'addMember'])->middleware('family.member:admin');
        Route::put('members/{user}', [FamilyController::class, 'updateMember'])
            ->middleware('family.member:owner')->withoutScopedBindings();
        Route::delete('members/{user}', [FamilyController::class, 'removeMember'])
            ->middleware('family.member:admin')->withoutScopedBindings();

        // Trợ lý AI: POST nhưng không ghi dữ liệu (không đổi phiên bản cache, thành viên dùng được).
        Route::prefix('ai')->name('finance.ai.')->middleware('throttle:30,1')->group(function () {
            Route::post('suggestions', [AiController::class, 'suggestions'])->name('suggestions');
            Route::post('chat', [AiController::class, 'chat'])->name('chat');
            Route::post('receipt', [AiController::class, 'receipt'])->name('receipt');
            Route::get('status', [AiController::class, 'status'])->name('status');
            Route::get('habits', [AiController::class, 'habits'])->name('habits');
            Route::get('health', [AiController::class, 'health'])->name('health');
            Route::post('parse', [AiController::class, 'parse'])->name('parse');
        });

        Route::get('dashboard', [ReportController::class, 'dashboard'])->middleware('family.cache');
        Route::get('reports/period', [ReportController::class, 'period'])->middleware('family.cache');
        Route::get('reports/year', [ReportController::class, 'year'])->middleware('family.cache');
        Route::get('reports/timeline', [ReportController::class, 'timeline'])->middleware('family.cache');
        Route::get('reports/category-breakdown', [ReportController::class, 'categoryBreakdown'])->middleware('family.cache');
        Route::get('reports/net-worth', [ReportController::class, 'netWorth'])->middleware('family.cache');

        Route::get('categories', [CategoryController::class, 'index']);
        Route::post('categories', [CategoryController::class, 'store']);
        Route::post('categories/reorder', [CategoryController::class, 'reorder']);
        Route::put('categories/{category}', [CategoryController::class, 'update']);
        Route::delete('categories/{category}', [CategoryController::class, 'destroy']);

        Route::get('budgets', [BudgetController::class, 'index'])->middleware('family.cache');
        Route::put('budgets', [BudgetController::class, 'upsert']);
        Route::post('budgets/copy-previous', [BudgetController::class, 'copyPrevious']);
        Route::get('plan-items', [PlanItemController::class, 'index'])->middleware('family.cache');
        Route::post('plan-items', [PlanItemController::class, 'store']);
        Route::put('plan-items/{planItem}', [PlanItemController::class, 'update']);
        Route::delete('plan-items/{planItem}', [PlanItemController::class, 'destroy']);
        Route::post('plan-items/{planItem}/pay', [PlanItemController::class, 'pay']);
        Route::post('plan-items/{planItem}/unpay', [PlanItemController::class, 'unpay']);
        Route::get('accumulation', [BudgetController::class, 'accumulation'])->middleware('family.cache');
        Route::put('accumulation', [BudgetController::class, 'updateAccumulation']);

        Route::get('plan/year', [PlanController::class, 'year'])->middleware('family.cache');
        Route::get('plan/goal', [PlanController::class, 'goal']);
        Route::put('plan/goal', [PlanController::class, 'updateGoal']);
        Route::get('plan/cards', [PlanController::class, 'cards'])->middleware('family.cache');
        Route::post('plan/cards/{creditCard}/pay', [PlanController::class, 'payCard']);
        Route::post('plan/cards/{creditCard}/unpay', [PlanController::class, 'unpayCard']);
        Route::get('plan/loans', [PlanController::class, 'loans'])->middleware('family.cache');
        Route::post('plan/loans/{liability}/rate', [PlanController::class, 'changeLoanRate']);
        Route::post('plan/loans/{liability}/schedules/{schedule}/pay', [PlanController::class, 'payLoan']);
        Route::post('plan/loans/{liability}/schedules/{schedule}/unpay', [PlanController::class, 'unpayLoan']);
        Route::post('plan/loans/{liability}/schedules/{schedule}/prepay-plan', [PlanController::class, 'prepayPlan']);
        Route::post('plan/loans/{liability}/schedules/{schedule}/prepay-plan/cancel', [PlanController::class, 'cancelPrepayPlan']);

        Route::get('remaining', [RemainingController::class, 'index'])->middleware('family.cache');
        Route::get('remaining/plan', [RemainingController::class, 'plan'])->middleware('family.cache');
        Route::get('remaining/detail', [RemainingController::class, 'detail'])->middleware('family.cache');
        Route::put('remaining/plan', [RemainingController::class, 'updatePlan']);
        Route::put('remaining/actual', [RemainingController::class, 'updateActual']);
        Route::put('remaining', [RemainingController::class, 'upsert']);
        Route::post('remaining-items', [RemainingController::class, 'storeItem']);
        Route::put('remaining-items/{remainingItem}', [RemainingController::class, 'updateItem']);

        Route::get('recurring-expenses', [RecurringExpenseController::class, 'index'])->middleware('family.cache');
        Route::get('recurring-expenses/all', [RecurringExpenseController::class, 'all'])->middleware('family.cache');
        Route::post('recurring-expenses', [RecurringExpenseController::class, 'store']);
        Route::put('recurring-expenses/{recurringExpense}', [RecurringExpenseController::class, 'update']);
        Route::delete('recurring-expenses/{recurringExpense}', [RecurringExpenseController::class, 'destroy']);
        Route::post('recurring-expenses/{recurringExpense}/stop', [RecurringExpenseController::class, 'stop']);
        Route::post('recurring-expenses/{recurringExpense}/pay', [RecurringExpenseController::class, 'pay']);
        Route::post('recurring-expenses/{recurringExpense}/unpay', [RecurringExpenseController::class, 'unpay']);
        Route::put('recurring-expenses/{recurringExpense}/month', [RecurringExpenseController::class, 'updateMonth']);
        Route::delete('recurring-expenses/{recurringExpense}/month', [RecurringExpenseController::class, 'resetMonth']);

        Route::get('expense-groups', [ExpenseGroupController::class, 'index']);
        Route::post('expense-groups', [ExpenseGroupController::class, 'store']);
        Route::get('expense-groups/{expenseGroup}', [ExpenseGroupController::class, 'show']);
        Route::put('expense-groups/{expenseGroup}', [ExpenseGroupController::class, 'update']);
        Route::delete('expense-groups/{expenseGroup}', [ExpenseGroupController::class, 'destroy']);

        Route::get('accounts', [AccountController::class, 'index'])->middleware('family.cache');
        Route::post('accounts', [AccountController::class, 'store']);
        Route::get('accounts/{account}', [AccountController::class, 'show']);
        Route::put('accounts/{account}', [AccountController::class, 'update']);
        Route::get('accounts/{account}/entries', [AccountController::class, 'entries']);

        Route::get('transactions', [TransactionController::class, 'index']);
        Route::post('transactions', [TransactionController::class, 'store']);
        Route::post('transactions/bulk', [TransactionController::class, 'bulkStore']);
        Route::get('transactions/{transaction}', [TransactionController::class, 'show']);
        Route::put('transactions/{transaction}', [TransactionController::class, 'update']);
        Route::post('transactions/{transaction}/confirm', [TransactionController::class, 'confirm']);
        Route::post('transactions/{transaction}/unconfirm', [TransactionController::class, 'unconfirm']);
        Route::post('transactions/{transaction}/cancel', [TransactionController::class, 'cancel']);
        Route::post('transactions/{transaction}/pay', [TransactionController::class, 'pay']);
        Route::post('transactions/{transaction}/unpay', [TransactionController::class, 'unpay']);
        Route::post('transactions/{transaction}/amount', [TransactionController::class, 'changeAmount']);
        Route::get('transactions/{transaction}/receipt', [TransactionController::class, 'receipt']);
        Route::post('transactions/{transaction}/receipt', [TransactionController::class, 'storeReceipt']);
        Route::delete('transactions/{transaction}/receipt', [TransactionController::class, 'destroyReceipt']);

        Route::get('credit-cards', [CreditCardController::class, 'index'])->middleware('family.cache');
        Route::post('credit-cards', [CreditCardController::class, 'store']);
        Route::get('credit-cards/{creditCard}', [CreditCardController::class, 'show']);
        Route::put('credit-cards/{creditCard}', [CreditCardController::class, 'update']);
        Route::get('credit-cards/{creditCard}/entries', [CreditCardController::class, 'entries']);
        Route::post('credit-cards/{creditCard}/statements/generate', [CreditCardController::class, 'generateStatement']);
        Route::post('credit-cards/{creditCard}/statements', [CreditCardController::class, 'storeStatement']);
        Route::post('credit-cards/{creditCard}/payments', [CreditCardController::class, 'pay']);
        Route::post('credit-cards/{creditCard}/payments/{payment}/cancel', [CreditCardController::class, 'cancelPayment']);

        Route::get('assets', [AssetController::class, 'index'])->middleware('family.cache');
        Route::post('assets', [AssetController::class, 'store']);
        Route::get('assets/{asset}', [AssetController::class, 'show']);
        Route::put('assets/{asset}', [AssetController::class, 'update']);
        Route::delete('assets/{asset}', [AssetController::class, 'destroy']);
        Route::post('assets/{asset}/valuations', [AssetController::class, 'revalue']);
        Route::put('assets/{asset}/valuations/{valuation}', [AssetController::class, 'updateValuation']);
        Route::delete('assets/{asset}/valuations/{valuation}', [AssetController::class, 'destroyValuation']);
        Route::post('assets/{asset}/sales', [AssetController::class, 'sell']);
        Route::post('assets/{asset}/sales/{sale}/cancel', [AssetController::class, 'cancelSale']);
        // Tài khoản chứng khoán: tiền mặt + nhiều mã cổ phiếu.
        Route::post('assets/{asset}/deposits', [StockPortfolioController::class, 'deposit']);
        Route::post('assets/{asset}/deposits/{contribution}/cancel', [StockPortfolioController::class, 'cancelDeposit']);
        Route::post('assets/{asset}/buy', [StockPortfolioController::class, 'buy']);
        Route::post('assets/{asset}/holdings/{holding}/sell', [StockPortfolioController::class, 'sell']);
        Route::put('assets/{asset}/holdings/{holding}', [StockPortfolioController::class, 'updateHolding']);
        Route::delete('assets/{asset}/holdings/{holding}', [StockPortfolioController::class, 'destroyHolding']);
        Route::post('assets/{asset}/withdraw', [StockPortfolioController::class, 'withdraw']);
        Route::post('assets/{asset}/dividends', [StockPortfolioController::class, 'dividend']);
        Route::post('assets/{asset}/trades/{trade}/cancel', [StockPortfolioController::class, 'cancelTrade']);
        Route::post('assets/{asset}/prices', [StockPortfolioController::class, 'prices']);
        Route::put('assets/{asset}/cash', [StockPortfolioController::class, 'setCash']);

        Route::get('loans', [LoanController::class, 'index'])->middleware('family.cache');
        Route::post('loans', [LoanController::class, 'store']);
        Route::get('loans/{liability}', [LoanController::class, 'show']);
        Route::put('loans/{liability}', [LoanController::class, 'update']);
        Route::get('loans/{liability}/rate-periods', [LoanController::class, 'ratePeriods']);
        Route::put('loans/{liability}/rate-periods', [LoanController::class, 'setRatePeriods']);
        Route::post('loans/{liability}/payments', [LoanController::class, 'pay']);
        Route::post('loans/{liability}/prepayments', [LoanController::class, 'prepay']);
        Route::post('loans/{liability}/recalculate', [LoanController::class, 'recalculate']);
        Route::post('loans/{liability}/sync-bank', [LoanController::class, 'syncBank']);
        Route::post('loans/{liability}/import-schedule', [LoanController::class, 'importSchedule']);
        Route::get('loans/{liability}/versions', [LoanController::class, 'versions']);
        Route::get('loans/{liability}/versions/{version}', [LoanController::class, 'showVersion']);
        Route::post('loans/{liability}/versions/{version}/apply', [LoanController::class, 'applyVersion']);
        Route::post('loans/{liability}/versions/{version}/cancel', [LoanController::class, 'cancelVersion']);
        Route::post('loans/{liability}/versions/{version}/restore', [LoanController::class, 'restoreVersion']);
        Route::delete('loans/{liability}/versions/{version}', [LoanController::class, 'destroyVersion']);
        Route::put('loans/{liability}/schedules/{schedule}', [LoanController::class, 'updateSchedule']);
    });
});
