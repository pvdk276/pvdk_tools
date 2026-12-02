import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/icons.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import 'card_detail_screen.dart';
import 'loan_detail_screen.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final name = context.watch<AppState>().family?['name'] ?? '';
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          children: [
            const IconBubble(Icons.home_rounded, size: 36, filled: true),
            const SizedBox(width: 10),
            Expanded(child: Text(name, overflow: TextOverflow.ellipsis)),
          ],
        ),
        bottom: const PreferredSize(preferredSize: Size.fromHeight(56), child: MonthSelector()),
      ),
      body: AsyncView(
        load: () => s.api.get(s.api.f('dashboard'), query: {'year': s.year, 'month': s.monthNo}),
        builder: (context, d, reload) => ListView(
          padding: const EdgeInsets.only(top: 4, bottom: 96),
          children: [
            _NetWorthHero(d['net_worth']),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Column(
                children: [
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: _incomeTile(d)),
                        const SizedBox(width: 12),
                        Expanded(child: _expenseTile(d)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: _remainingTile(d)),
                        const SizedBox(width: 12),
                        Expanded(child: _cashFlowTile(d)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            _DueSoon(d['due_soon']),
            _OverBudget(List.from(d['over_budget'])),
            _TrendCard(List.from(d['trend'])),
          ],
        ),
      ),
    );
  }

  Widget _incomeTile(dynamic d) {
    final p = toNum(d['income']['planned']);
    final a = toNum(d['income']['actual']);
    return StatTile(
      icon: Icons.south_west_rounded,
      label: 'Thu',
      value: money(a),
      color: AppColors.income,
      progress: p > 0 ? a / p : null,
      hint: d['income']['scope'],
      footer: IconText(Icons.flag_rounded, 'Dự kiến ${p > 0 ? moneyShort(p) : '—'}'),
    );
  }

  Widget _expenseTile(dynamic d) {
    final p = toNum(d['expense']['planned']);
    final a = toNum(d['expense']['actual']);
    return StatTile(
      icon: Icons.north_east_rounded,
      label: 'Chi',
      value: money(a),
      color: AppColors.expense,
      progress: p > 0 ? a / p : null,
      hint: '${d['expense']['scope']}\n\n🛒 Chi tiêu tiêu dùng\n％ Chi phí tài chính (lãi, phí)',
      footer: Wrap(
        spacing: 10,
        runSpacing: 4,
        children: [
          IconText(Icons.flag_rounded, 'Dự kiến ${p > 0 ? moneyShort(p) : '—'}'),
          IconText(Icons.shopping_cart_rounded, moneyShort(d['expense']['consumption'])),
          IconText(Icons.percent_rounded, moneyShort(d['expense']['financial'])),
        ],
      ),
    );
  }

  Widget _remainingTile(dynamic d) {
    final r = d['remaining'];
    final p = toNum(r['planned']);
    final a = toNum(r['actual']);
    return StatTile(
      icon: Icons.savings_rounded,
      label: 'Còn lại',
      value: money(a),
      color: const Color(0xFF6366F1),
      progress: p > 0 ? a / p : null,
      hint: '${r['scope']}\n\nTham khảo Thu − Chi: ${money(r['reference_income_minus_expense'])}',
      footer: Wrap(
        spacing: 10,
        children: [
          IconText(Icons.flag_rounded, 'Dự kiến ${p > 0 ? moneyShort(p) : '—'}'),
          IconText(Icons.calculate_rounded, moneyShort(r['reference_income_minus_expense'])),
        ],
      ),
    );
  }

  Widget _cashFlowTile(dynamic d) {
    final c = d['cash_flow'];
    final net = toNum(c['net']);
    return StatTile(
      icon: Icons.swap_vert_rounded,
      label: 'Dòng tiền',
      value: '${net > 0 ? '+' : ''}${money(net)}',
      color: const Color(0xFF0EA5E9),
      hint: c['scope'],
      footer: Wrap(
        spacing: 10,
        children: [
          IconText(Icons.arrow_downward_rounded, moneyShort(c['inflow']), color: AppColors.income),
          IconText(Icons.arrow_upward_rounded, moneyShort(c['outflow']), color: AppColors.expense),
        ],
      ),
    );
  }
}

class _NetWorthHero extends StatelessWidget {
  const _NetWorthHero(this.n);

  final dynamic n;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const white70 = Color(0xB3FFFFFF);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      child: Material(
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [cs.primary, Color.lerp(cs.primary, const Color(0xFF1E3A8A), .55)!],
            ),
          ),
          child: InkWell(
            onTap: () => _details(context),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.account_balance_rounded, color: white70, size: 18),
                      SizedBox(width: 8),
                      Text(
                        'Tài sản ròng',
                        style: TextStyle(color: white70, fontWeight: FontWeight.w600),
                      ),
                      Spacer(),
                      Icon(Icons.chevron_right_rounded, color: white70),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      money(n['net_worth']),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -.8,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(child: _pill(Icons.trending_up_rounded, moneyShort(n['total_assets']))),
                      const SizedBox(width: 10),
                      Expanded(child: _pill(Icons.credit_score_rounded, moneyShort(n['total_debt']))),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pill(IconData icon, String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .15), borderRadius: BorderRadius.circular(14)),
    child: Row(
      children: [
        Icon(icon, color: Colors.white, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );

  void _details(BuildContext context) {
    showModalBottomSheet(
      context: context,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              KV('Tiền trong tài khoản', money(n['cash_accounts']), icon: Icons.account_balance_wallet_rounded),
              KV('Tài sản / tích lũy', money(n['assets']), icon: Icons.diamond_rounded),
              KV('Tổng tài sản', money(n['total_assets']), bold: true, icon: Icons.trending_up_rounded),
              const Divider(height: 20),
              KV('Dư nợ thẻ', money(n['card_debt']), icon: Icons.credit_card_rounded),
              KV('Dư nợ vay', money(n['loan_debt']), icon: Icons.house_rounded),
              KV('Tổng nợ', money(n['total_debt']), bold: true, icon: Icons.credit_score_rounded),
              const Divider(height: 20),
              KV(
                'Tài sản ròng',
                money(n['net_worth']),
                bold: true,
                icon: Icons.account_balance_rounded,
                color: moneyColor(context, toNum(n['net_worth'])),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DueSoon extends StatelessWidget {
  const _DueSoon(this.data);

  final dynamic data;

  @override
  Widget build(BuildContext context) {
    final items = List.from(data['items']);
    if (items.isEmpty) return const SizedBox.shrink();
    final today = DateUtils.dateOnly(DateTime.now());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GroupHeader(
          'Sắp đến hạn',
          trailing: Text(
            money(data['total']),
            style: const TextStyle(color: AppColors.expense, fontWeight: FontWeight.w800),
          ),
        ),
        SizedBox(
          height: 128,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, i) {
              final it = items[i];
              final overdue = it['overdue'] == true;
              final days = DateTime.parse(it['due_date']).difference(today).inDays;
              final color = overdue ? AppColors.expense : AppColors.warning;
              return SizedBox(
                width: 168,
                child: Card(
                  child: InkWell(
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => it['type'] == 'loan'
                            ? LoanDetailScreen(id: it['parent_id'])
                            : CardDetailScreen(id: it['parent_id']),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              IconBubble(
                                it['type'] == 'loan' ? loanIcon(it['name']) : Icons.credit_card_rounded,
                                color: color,
                                size: 30,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  it['name'] ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                ),
                              ),
                            ],
                          ),
                          const Spacer(),
                          Text(money(it['amount']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                          const SizedBox(height: 4),
                          IconText(
                            overdue ? Icons.error_rounded : Icons.schedule_rounded,
                            overdue
                                ? 'Quá hạn · ${dateVn(it['due_date']).substring(0, 5)}'
                                : '$days ngày · ${dateVn(it['due_date']).substring(0, 5)}',
                            color: color,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _OverBudget extends StatelessWidget {
  const _OverBudget(this.items);

  final List items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return SectionCard(
      title: 'Vượt ngân sách',
      icon: Icons.warning_amber_rounded,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        children: [
          for (final i in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  IconBubble(categoryIcon(i['category_name']), color: colorFor(i['category_name']), size: 34),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(i['category_name'], style: const TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        LinearProgressIndicator(value: 1, color: AppColors.expense),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '+${moneyShort(i['difference'])}',
                    style: const TextStyle(color: AppColors.expense, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _TrendCard extends StatelessWidget {
  const _TrendCard(this.trend);

  final List trend;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final maxY = trend.fold<double>(0, (m, t) {
      final v = [toNum(t['income']), toNum(t['expense'])].reduce((a, b) => a > b ? a : b);
      return v > m ? v : m;
    });
    return SectionCard(
      title: '6 tháng',
      icon: Icons.bar_chart_rounded,
      trailing: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [_Dot(AppColors.income, 'Thu'), SizedBox(width: 12), _Dot(AppColors.expense, 'Chi')],
      ),
      child: SizedBox(
        height: 190,
        child: BarChart(
          BarChartData(
            maxY: maxY == 0 ? 1 : maxY * 1.15,
            gridData: FlGridData(
              drawVerticalLine: false,
              getDrawingHorizontalLine: (_) => FlLine(color: cs.outlineVariant.withValues(alpha: .4), strokeWidth: 1),
            ),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 42,
                  getTitlesWidget: (v, meta) =>
                      Text(moneyShort(v), style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant)),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  getTitlesWidget: (v, meta) => Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'T${trend[v.toInt()]['month']}',
                      style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
            ),
            barTouchData: BarTouchData(
              touchTooltipData: BarTouchTooltipData(
                getTooltipColor: (_) => cs.inverseSurface,
                getTooltipItem: (g, gi, rod, ri) => BarTooltipItem(
                  money(rod.toY),
                  TextStyle(color: cs.onInverseSurface, fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            barGroups: [
              for (var i = 0; i < trend.length; i++)
                BarChartGroupData(
                  x: i,
                  barsSpace: 4,
                  barRods: [
                    BarChartRodData(
                      toY: toNum(trend[i]['income']),
                      color: AppColors.income,
                      width: 10,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    BarChartRodData(
                      toY: toNum(trend[i]['expense']),
                      color: AppColors.expense,
                      width: 10,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color, this.label);

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 4),
      Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
    ],
  );
}
