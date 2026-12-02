import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import 'card_detail_screen.dart';
import 'loan_detail_screen.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(
        title: Text(context.watch<AppState>().family?['name'] ?? 'Tổng quan'),
        bottom: const PreferredSize(preferredSize: Size.fromHeight(44), child: MonthSelector()),
      ),
      body: AsyncView(
        load: () => s.api.get(s.api.f('dashboard'), query: {'year': s.year, 'month': s.monthNo}),
        builder: (context, d, reload) => ListView(
          padding: const EdgeInsets.only(bottom: 88),
          children: [
            _PlanActualCard(
              title: 'Thu nhập',
              icon: Icons.south_west,
              color: const Color(0xFF2E7D32),
              planned: d['income']['planned'],
              actual: d['income']['actual'],
              scope: d['income']['scope'],
            ),
            _PlanActualCard(
              title: 'Chi tiêu',
              icon: Icons.north_east,
              color: Theme.of(context).colorScheme.error,
              planned: d['expense']['planned'],
              actual: d['expense']['actual'],
              scope: d['expense']['scope'],
              extra: [
                KV('• Chi phí tiêu dùng', money(d['expense']['consumption'])),
                KV('• Chi phí tài chính (lãi, phí)', money(d['expense']['financial'])),
              ],
              higherIsBad: true,
            ),
            SectionCard(
              title: 'Còn lại',
              child: Column(
                children: [
                  KV('Dự kiến', money(d['remaining']['planned'])),
                  KV('Thực tế', money(d['remaining']['actual']), bold: true),
                  const Divider(),
                  KV(
                    'Tham khảo: Thu − Chi',
                    money(d['remaining']['reference_income_minus_expense']),
                    color: moneyColor(context, toNum(d['remaining']['reference_income_minus_expense'])),
                  ),
                  Text(d['remaining']['scope'], style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            _DueSoonCard(d['due_soon']),
            _OverBudgetCard(List.from(d['over_budget'])),
            SectionCard(
              title: 'Dòng tiền thực tế',
              child: Column(
                children: [
                  KV('Tiền vào', money(d['cash_flow']['inflow']), color: const Color(0xFF2E7D32)),
                  KV('Tiền ra', money(d['cash_flow']['outflow']), color: Theme.of(context).colorScheme.error),
                  KV(
                    'Dòng tiền thuần',
                    money(d['cash_flow']['net']),
                    bold: true,
                    color: moneyColor(context, toNum(d['cash_flow']['net'])),
                  ),
                  const SizedBox(height: 4),
                  Text(d['cash_flow']['scope'], style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            SectionCard(
              title: 'Tài sản ròng',
              child: Column(
                children: [
                  KV('Tiền trong tài khoản', money(d['net_worth']['cash_accounts'])),
                  KV('Tài sản/tích lũy', money(d['net_worth']['assets'])),
                  KV('Tổng tài sản', money(d['net_worth']['total_assets']), bold: true),
                  const Divider(),
                  KV('Dư nợ thẻ tín dụng', money(d['net_worth']['card_debt'])),
                  KV('Dư nợ khoản vay', money(d['net_worth']['loan_debt'])),
                  KV('Tổng dư nợ', money(d['net_worth']['total_debt']), bold: true),
                  const Divider(),
                  KV(
                    'Tài sản ròng',
                    money(d['net_worth']['net_worth']),
                    bold: true,
                    color: moneyColor(context, toNum(d['net_worth']['net_worth'])),
                  ),
                ],
              ),
            ),
            _TrendCard(List.from(d['trend'])),
          ],
        ),
      ),
    );
  }
}

class _PlanActualCard extends StatelessWidget {
  const _PlanActualCard({
    required this.title,
    required this.icon,
    required this.color,
    required this.planned,
    required this.actual,
    required this.scope,
    this.extra = const [],
    this.higherIsBad = false,
  });

  final String title;
  final IconData icon;
  final Color color;
  final dynamic planned;
  final dynamic actual;
  final String scope;
  final List<Widget> extra;
  final bool higherIsBad;

  @override
  Widget build(BuildContext context) {
    final p = toNum(planned);
    final a = toNum(actual);
    final ratio = p > 0 ? (a / p) : 0.0;
    final over = higherIsBad && p > 0 && a > p;
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: color.withValues(alpha: .15),
                child: Icon(icon, size: 18, color: color),
              ),
              const SizedBox(width: 10),
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              Text(money(a), style: Theme.of(context).textTheme.titleLarge?.copyWith(color: color)),
            ],
          ),
          const SizedBox(height: 8),
          if (p > 0) ...[
            LinearProgressIndicator(
              value: ratio.clamp(0, 1).toDouble(),
              color: over ? Theme.of(context).colorScheme.error : color,
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
            ),
            const SizedBox(height: 6),
          ],
          KV('Dự kiến', money(p)),
          KV(
            higherIsBad ? 'Chênh lệch (thực tế − dự kiến)' : 'Chênh lệch',
            money(a - p),
            color: over ? Theme.of(context).colorScheme.error : null,
          ),
          ...extra,
          Text(scope, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _DueSoonCard extends StatelessWidget {
  const _DueSoonCard(this.data);

  final dynamic data;

  @override
  Widget build(BuildContext context) {
    final items = List.from(data['items']);
    if (items.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return SectionCard(
      title: 'Khoản phải trả sắp đến hạn',
      trailing: Text(
        money(data['total']),
        style: TextStyle(color: cs.error, fontWeight: FontWeight.w600),
      ),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
      child: Column(
        children: [
          for (final i in items)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                i['type'] == 'loan' ? Icons.house : Icons.credit_card,
                color: i['overdue'] == true ? cs.error : null,
              ),
              title: Text(i['name'] ?? ''),
              subtitle: Text('${i['overdue'] == true ? 'QUÁ HẠN · ' : ''}Hạn ${dateVn(i['due_date'])}'),
              trailing: Text(money(i['amount'])),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      i['type'] == 'loan' ? LoanDetailScreen(id: i['parent_id']) : CardDetailScreen(id: i['parent_id']),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _OverBudgetCard extends StatelessWidget {
  const _OverBudgetCard(this.items);

  final List items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return SectionCard(
      title: 'Cảnh báo vượt ngân sách',
      child: Column(
        children: [
          for (final i in items)
            KV(i['category_name'], '+${money(i['difference'])}', color: Theme.of(context).colorScheme.error),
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
    const incomeColor = Color(0xFF2E7D32);
    final maxY = trend.fold<double>(
      0,
      (m, t) => [m, toNum(t['income']), toNum(t['expense'])].reduce((a, b) => a > b ? a : b),
    );
    return SectionCard(
      title: 'Thu chi 6 tháng',
      child: Column(
        children: [
          SizedBox(
            height: 200,
            child: BarChart(
              BarChartData(
                maxY: maxY == 0 ? 1 : maxY * 1.15,
                gridData: const FlGridData(show: false),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 44,
                      getTitlesWidget: (v, meta) => Text(moneyShort(v), style: const TextStyle(fontSize: 10)),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (v, meta) {
                        final t = trend[v.toInt()];
                        return Text('T${t['month']}', style: const TextStyle(fontSize: 11));
                      },
                    ),
                  ),
                ),
                barTouchData: BarTouchData(
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipItem: (g, gi, rod, ri) =>
                        BarTooltipItem(money(rod.toY), const TextStyle(color: Colors.white, fontSize: 12)),
                  ),
                ),
                barGroups: [
                  for (var i = 0; i < trend.length; i++)
                    BarChartGroupData(
                      x: i,
                      barsSpace: 3,
                      barRods: [
                        BarChartRodData(toY: toNum(trend[i]['income']), color: incomeColor, width: 9),
                        BarChartRodData(toY: toNum(trend[i]['expense']), color: cs.error, width: 9),
                      ],
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const _Legend(color: incomeColor, label: 'Thu'),
              const SizedBox(width: 16),
              _Legend(color: cs.error, label: 'Chi'),
            ],
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(width: 10, height: 10, color: color),
      const SizedBox(width: 4),
      Text(label),
    ],
  );
}
