import 'package:flutter/material.dart';

import '../widgets/common.dart';
import '../widgets/glass.dart';
import 'check_screen.dart';
import 'fortune_screen.dart';
import 'predict_screen.dart';
import 'stats_screen.dart';
import 'wallet_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int index = 0;

  static const _walletTab = 1;

  void _select(int i) {
    // Rời tab Ví vé: coi như đã xem các kết quả mới.
    if (index == _walletTab && i != _walletTab) AppScope.read(context).markAllSeen();
    setState(() => index = i);
  }

  static const _tabs = [
    (Icons.auto_awesome_rounded, 'Chọn số'),
    (Icons.confirmation_number_rounded, 'Ví vé'),
    (Icons.calendar_month_rounded, 'Tử vi'),
    (Icons.bar_chart_rounded, 'Thống kê'),
    (Icons.fact_check_rounded, 'Dò số'),
  ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final unseen = AppScope.of(context).unseenCount;
    return Scaffold(
      extendBody: true,
      backgroundColor: Colors.transparent,
      body: AmbientBackground(
        color: AppScope.of(context).game.color,
        child: IndexedStack(
          index: index,
          children: const [PredictScreen(), WalletScreen(), FortuneScreen(), StatsScreen(), CheckScreen()],
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.only(bottom: 12),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Glass(
                borderRadius: BorderRadius.circular(34),
                padding: const EdgeInsets.all(5),
                child: Row(
                  children: [
                    for (final (i, t) in _tabs.indexed)
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _select(i),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(30),
                              color: i == index ? cs.primary.withValues(alpha: .14) : Colors.transparent,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Badge(
                                  isLabelVisible: i == _walletTab && unseen > 0,
                                  label: Text('$unseen'),
                                  child: Icon(t.$1, size: 24, color: i == index ? cs.primary : cs.onSurfaceVariant),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  t.$2,
                                  maxLines: 1,
                                  overflow: TextOverflow.fade,
                                  softWrap: false,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: i == index ? FontWeight.w700 : FontWeight.w500,
                                    color: i == index ? cs.primary : cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
