import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../widgets/ai_assistant.dart';
import '../widgets/ai_guide.dart';
import '../widgets/glass.dart';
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

  static const _destinations = <String, _Tab>{
    'dashboard': _Tab(Icons.space_dashboard_outlined, Icons.space_dashboard_rounded, 'Tổng quan'),
    'transactions': _Tab(Icons.receipt_long_outlined, Icons.receipt_long_rounded, 'Giao dịch'),
    'plan': _Tab(Icons.donut_large_outlined, Icons.donut_large_rounded, 'Kế hoạch'),
    'wallets': _Tab(Icons.account_balance_wallet_outlined, Icons.account_balance_wallet_rounded, 'Ví & Nợ'),
    'settings': _Tab(Icons.grid_view_outlined, Icons.grid_view_rounded, 'Khác'),
  };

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
    // Màn hình hiện tại cho trợ lý AI (gợi ý theo tab đang mở).
    _tabs = ['dashboard', 'transactions', if (!ownOnly) 'plan', 'wallets', 'settings'];
    final destinations = [for (final t in _tabs) _destinations[t]!];
    final index = _index.clamp(0, pages.length - 1);
    AiScreen.base = _tabs[index];
    // Tab ẩn: tắt TickerMode để AsyncView trong đó hoãn tải lại tới khi tab được mở.
    final body = IndexedStack(
      index: index,
      children: [for (var i = 0; i < pages.length; i++) TickerMode(enabled: i == index, child: pages[i])],
    );
    // Tab Kế hoạch không có nút thêm: thêm từng mục bằng nút + trong từng phần.
    final showAdd = index <= 1;
    void add() => Navigator.push(context, MaterialPageRoute(builder: (_) => const TransactionFormScreen()));
    void select(int i) {
      if (i != _index) HapticFeedback.selectionClick();
      setState(() => _index = i);
    }

    final width = MediaQuery.sizeOf(context).width;
    // iPad / màn hình rộng: thanh bên (sidebar) bên trái, nút thêm giao dịch nằm đầu thanh.
    if (width >= Breakpoints.rail) {
      final extended = width >= Breakpoints.extendedRail;
      final cs = Theme.of(context).colorScheme;
      return Scaffold(
        body: Row(
          children: [
            Container(
              decoration: BoxDecoration(
                color: Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xFF111113)
                    : const Color(0xFFEDEDF2),
                border: Border(right: BorderSide(color: cs.outlineVariant, width: .6)),
              ),
              child: NavigationRail(
                extended: extended,
                selectedIndex: index,
                onDestinationSelected: select,
                labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
                groupAlignment: -0.85,
                leading: Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 12),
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
                    NavigationRailDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selected), label: Text(d.label)),
                ],
              ),
            ),
            // Lề an toàn bên trái đã do thanh điều hướng chiếm.
            Expanded(
              child: MediaQuery.removePadding(context: context, removeLeft: true, child: body),
            ),
          ],
        ),
      );
    }

    // Điện thoại: thanh tab kính nổi (Liquid Glass), nội dung cuộn xuyên qua phía sau;
    // nút + tròn tách riêng bên phải như iOS.
    return Scaffold(
      extendBody: true,
      body: body,
      bottomNavigationBar: _GlassTabBar(
        tabs: destinations,
        index: index,
        onSelect: select,
        onAdd: showAdd ? add : null,
      ),
    );
  }
}

class _Tab {
  const _Tab(this.icon, this.selected, this.label);

  final IconData icon;
  final IconData selected;
  final String label;
}

/// Thanh tab nổi dạng viên kính; mục đang chọn có "giọt" kính sáng trượt theo.
class _GlassTabBar extends StatelessWidget {
  const _GlassTabBar({required this.tabs, required this.index, required this.onSelect, this.onAdd});

  final List<_Tab> tabs;
  final int index;
  final ValueChanged<int> onSelect;
  final VoidCallback? onAdd;

  static const _height = 62.0;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bottom = MediaQuery.paddingOf(context).bottom;
    const curve = Curves.easeOutBack;
    const duration = Duration(milliseconds: 380);
    return Padding(
      padding: EdgeInsets.fromLTRB(14, 0, 14, bottom > 0 ? bottom : 12),
      child: SizedBox(
        height: _height,
        child: Row(
          children: [
            Expanded(
              child: Glass(
                borderRadius: BorderRadius.circular(_height / 2),
                padding: const EdgeInsets.all(4),
                child: LayoutBuilder(
                  builder: (context, c) {
                    final w = c.maxWidth / tabs.length;
                    return Stack(
                      children: [
                        // Giọt kính đánh dấu tab đang chọn.
                        AnimatedPositioned(
                          duration: duration,
                          curve: curve,
                          left: w * index,
                          top: 0,
                          bottom: 0,
                          width: w,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: dark ? Colors.white.withValues(alpha: .14) : cs.primary.withValues(alpha: .12),
                              borderRadius: BorderRadius.circular(_height / 2),
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            for (var i = 0; i < tabs.length; i++)
                              Expanded(child: _item(context, tabs[i], i == index, () => onSelect(i))),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              child: onAdd == null
                  ? const SizedBox(height: _height)
                  : Padding(
                      padding: const EdgeInsets.only(left: 10),
                      child: GlassIconButton(
                        icon: Icons.add_rounded,
                        size: _height,
                        tint: cs.primary,
                        tooltip: 'Thêm giao dịch',
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          onAdd!();
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _item(BuildContext context, _Tab t, bool selected, VoidCallback onTap) {
    final cs = Theme.of(context).colorScheme;
    final color = selected ? cs.primary : cs.onSurface.withValues(alpha: .72);
    return Semantics(
      selected: selected,
      button: true,
      label: t.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedScale(
              scale: selected ? 1.08 : 1,
              duration: const Duration(milliseconds: 200),
              child: Icon(selected ? t.selected : t.icon, size: 24, color: color),
            ),
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  t.label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: color,
                    letterSpacing: -.1,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
