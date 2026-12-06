import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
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

  @override
  void initState() {
    super.initState();
    // Mở lại app: chỉ còn family_id đã lưu, cần tải thông tin gia đình (tên, ngày bắt đầu tháng).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final s = context.read<AppState>();
      if (s.family == null) s.loadFamily();
    });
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
    return Scaffold(
      // Tab ẩn: tắt TickerMode để AsyncView trong đó hoãn tải lại tới khi tab được mở.
      body: IndexedStack(
        index: index,
        children: [for (var i = 0; i < pages.length; i++) TickerMode(enabled: i == index, child: pages[i])],
      ),
      // Tab Kế hoạch không có nút nổi: thêm từng mục bằng nút + trong từng phần.
      floatingActionButton: index <= 1
          ? FloatingActionButton(
              tooltip: 'Thêm giao dịch',
              onPressed: () =>
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const TransactionFormScreen())),
              child: const Icon(Icons.add_rounded, size: 30),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: destinations,
      ),
    );
  }
}
