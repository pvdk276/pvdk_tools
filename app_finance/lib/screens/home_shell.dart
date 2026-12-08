import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../widgets/ai_assistant.dart';
import '../widgets/ai_guide.dart';
import '../widgets/responsive.dart';
import 'budget_screen.dart';
import 'dashboard_screen.dart';
import 'plan_timeline_screen.dart';
import 'settings_screen.dart';
import 'transaction_form_screen.dart';
import 'transactions_screen.dart';
import 'wallets_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  /// Tên các tab đang hiện (theo quyền), để trợ lý chuyển tab theo tên.
  List<String> _tabs = const [];

  @override
  void initState() {
    super.initState();
    AiNav.tab.addListener(_onAiTab);
    // Mở lại app: chỉ còn family_id đã lưu, cần tải thông tin gia đình (tên, ngày bắt đầu tháng).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final s = context.read<AppState>();
      if (s.family == null) s.loadFamily();
    });
  }

  @override
  void dispose() {
    AiNav.tab.removeListener(_onAiTab);
    super.dispose();
  }

  /// Trợ lý yêu cầu mở một tab (VD "Lập kế hoạch" → tab Kế hoạch).
  void _onAiTab() {
    final tab = AiNav.tab.value;
    if (tab == null) return;
    final i = _tabs.indexOf(tab);
    if (i >= 0 && mounted) setState(() => _index = i);
    AiNav.tab.value = null;
  }

  static const _dashboard = NavigationDestination(
    icon: Icon(Icons.space_dashboard_outlined),
    selectedIcon: Icon(Icons.space_dashboard_rounded),
    label: 'Tổng quan',
  );
  static const _transactions = NavigationDestination(
    icon: Icon(Icons.receipt_long_outlined),
    selectedIcon: Icon(Icons.receipt_long_rounded),
    label: 'Giao dịch',
  );
  static const _plan = NavigationDestination(
    icon: Icon(Icons.donut_large_outlined),
    selectedIcon: Icon(Icons.donut_large_rounded),
    label: 'Kế hoạch',
  );
  static const _wallets = NavigationDestination(
    icon: Icon(Icons.account_balance_wallet_outlined),
    selectedIcon: Icon(Icons.account_balance_wallet_rounded),
    label: 'Ví & Nợ',
  );
  static const _more = NavigationDestination(
    icon: Icon(Icons.grid_view_outlined),
    selectedIcon: Icon(Icons.grid_view_rounded),
    label: 'Khác',
  );

  @override
  Widget build(BuildContext context) {
    // Thành viên: tab Kế hoạch chỉ có timeline (xem), nút góc phải mở Báo cáo năm.
    final member = context.select<AppState, bool>((s) => s.isMember);
    // Thành viên chỉ được xem của mình: không có tab Kế hoạch (timeline là số chung của gia đình).
    final ownOnly = !context.select<AppState, bool>((s) => s.canViewFamily);
    final pages = [
      const DashboardScreen(),
      const TransactionsScreen(),
      if (!ownOnly) member ? const PlanTimelineScreen(embedded: true) : const BudgetScreen(),
      const WalletsScreen(),
      const SettingsScreen(),
    ];
    final destinations = [_dashboard, _transactions, if (!ownOnly) _plan, _wallets, _more];
    final index = _index.clamp(0, pages.length - 1);
    // Màn hình hiện tại cho trợ lý AI (gợi ý theo tab đang mở).
    _tabs = ['dashboard', 'transactions', if (!ownOnly) 'plan', 'wallets', 'settings'];
    AiScreen.base = _tabs[index];
    // Tab ẩn: tắt TickerMode để AsyncView trong đó hoãn tải lại tới khi tab được mở.
    final body = IndexedStack(
      index: index,
      children: [for (var i = 0; i < pages.length; i++) TickerMode(enabled: i == index, child: pages[i])],
    );
    // Tab Kế hoạch không có nút nổi: thêm từng mục bằng nút + trong từng phần.
    final showAdd = index <= 1;
    void add() => Navigator.push(context, MaterialPageRoute(builder: (_) => const TransactionFormScreen()));
    void select(int i) => setState(() => _index = i);

    final width = MediaQuery.sizeOf(context).width;
    // iPad / màn hình rộng: thanh điều hướng dọc bên trái, nút thêm giao dịch nằm đầu thanh.
    if (width >= Breakpoints.rail) {
      final extended = width >= Breakpoints.extendedRail;
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              extended: extended,
              selectedIndex: index,
              onDestinationSelected: select,
              labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
              groupAlignment: -0.85,
              leading: Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 8),
                child: AnimatedOpacity(
                  opacity: showAdd ? 1 : 0,
                  duration: const Duration(milliseconds: 150),
                  child: IgnorePointer(
                    ignoring: !showAdd,
                    child: extended
                        ? FloatingActionButton.extended(
                            heroTag: 'rail-add',
                            elevation: 0,
                            onPressed: add,
                            icon: const Icon(Icons.add_rounded),
                            label: const Text('Thêm giao dịch'),
                          )
                        : FloatingActionButton(
                            heroTag: 'rail-add',
                            elevation: 0,
                            tooltip: 'Thêm giao dịch',
                            onPressed: add,
                            child: const Icon(Icons.add_rounded, size: 30),
                          ),
                  ),
                ),
              ),
              destinations: [
                for (final d in destinations)
                  NavigationRailDestination(icon: d.icon, selectedIcon: d.selectedIcon, label: Text(d.label)),
              ],
            ),
            // Lề an toàn bên trái đã do thanh điều hướng chiếm.
            Expanded(
              child: MediaQuery.removePadding(context: context, removeLeft: true, child: body),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      body: body,
      floatingActionButton: showAdd
          ? FloatingActionButton(
              tooltip: 'Thêm giao dịch',
              onPressed: add,
              child: const Icon(Icons.add_rounded, size: 30),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: select,
        destinations: destinations,
      ),
    );
  }
}
