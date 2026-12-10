import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/icons.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/responsive.dart';

/// Chỉ số trong báo cáo năm: key trong JSON, nhãn, màu, và chênh lệch dương có phải là tốt không.
class _Metric {
  const _Metric(this.key, this.label, this.color, {this.overIsBad = false, this.cumulative = false});

  final String key;
  final String label;
  final Color color;
  final bool overIsBad;

  /// Số lũy kế cuối kỳ (Còn lại, Tích lũy) — không cộng dồn các tháng.
  final bool cumulative;
}

const _metrics = [
  _Metric('income', 'Thu', AppColors.income),
  _Metric('expense', 'Chi', AppColors.expense, overIsBad: true),
  _Metric('net', 'Thu − Chi', Color(0xFF0EA5E9)),
  _Metric('remaining', 'Còn lại', Color(0xFF6366F1), cumulative: true),
  _Metric('accumulation', 'Tích lũy', Color(0xFFF59E0B), cumulative: true),
  _Metric('total_assets', 'Tài sản tổng', Color(0xFF8B5CF6), cumulative: true),
];

Color _diffColor(BuildContext context, dynamic diff, bool overIsBad) {
  final d = toNum(diff);
  if (diff == null || d == 0) return Theme.of(context).colorScheme.onSurfaceVariant;
  return (d > 0) != overIsBad ? AppColors.income : AppColors.expense;
}

String _signed(dynamic v) {
  if (v == null) return '—';
  final n = toNum(v);
  return '${n > 0 ? '+' : ''}${money(n, symbol: false)}';
}

String _plain(dynamic v) => v == null ? '—' : money(v, symbol: false);

/// Báo cáo theo năm: kế hoạch – thực tế – chênh lệch; chọn năm quá khứ hoặc tương lai.
class YearReportScreen extends StatefulWidget {
  const YearReportScreen({super.key, this.year});

  final int? year;

  @override
  State<YearReportScreen> createState() => _YearReportScreenState();
}

class _YearReportScreenState extends State<YearReportScreen> {
  late int _year = widget.year ?? context.read<AppState>().year;
  _Metric _metric = _metrics[1];
  bool _expenseCats = true;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final thisYear = DateTime.now().year;
    final tag = _year < thisYear ? 'Quá khứ' : (_year == thisYear ? 'Năm nay' : 'Kế hoạch tương lai');
    return Scaffold(
      appBar: AppBar(
        title: const Text('Báo cáo năm'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(64),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton.filledTonal(
                  tooltip: 'Năm trước',
                  onPressed: () => setState(() => _year--),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                const SizedBox(width: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _pickYear,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                    child: Column(
                      children: [
                        Text('$_year', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                        Text(tag, style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.primary)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: 'Năm sau',
                  onPressed: () => setState(() => _year++),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ),
        ),
      ),
      body: ContentWidth(
        child: AsyncView(
          key: ValueKey(_year),
          watchMonth: false,
          load: () => s.api.get(s.api.f('reports/year'), query: {'year': _year}),
          builder: (context, d, reload) => ListView(
            padding: const EdgeInsets.only(top: 8, bottom: 32),
            children: [
              _summary(context, d),
              _chart(context, d),
              _FiveYearChart(year: _year),
              _monthly(context, d),
              _categories(context, d),
              if (d['by_member'] != null) _members(context, d['by_member']),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickYear() async {
    final y = await showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Chọn năm'),
        children: [
          SizedBox(
            height: 320,
            width: 280,
            child: YearPicker(
              firstDate: DateTime(2000),
              lastDate: DateTime(2100),
              selectedDate: DateTime(_year),
              onChanged: (d) => Navigator.pop(c, d.year),
            ),
          ),
        ],
      ),
    );
    if (y != null) setState(() => _year = y);
  }

  /// Bảng tổng năm: Kế hoạch | Thực tế | Chênh lệch.
  Widget _summary(BuildContext context, dynamic d) {
    final t = d['totals'];
    final cs = Theme.of(context).colorScheme;
    final head = TextStyle(fontSize: 12, color: cs.onSurfaceVariant, fontWeight: FontWeight.w600);
    final until = d['actual_until'];
    return SectionCard(
      title: 'Tổng năm ${d['year']}',
      icon: Icons.summarize_rounded,
      trailing: HintButton('Báo cáo năm', d['scope'] ?? ''),
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(flex: 7, child: SizedBox()),
              Expanded(
                flex: 6,
                child: Text('Kế hoạch', textAlign: TextAlign.right, style: head),
              ),
              Expanded(
                flex: 6,
                child: Text('Thực tế', textAlign: TextAlign.right, style: head),
              ),
              Expanded(
                flex: 6,
                child: Text('Chênh lệch', textAlign: TextAlign.right, style: head),
              ),
            ],
          ),
          const Divider(height: 12),
          for (final m in _metrics) ...[
            if (m.key == 'remaining') const Divider(height: 12),
            _summaryRow(context, m, t[m.key]),
          ],
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              until == null
                  ? 'Năm tương lai: chỉ có kế hoạch.'
                  : 'Thực tế tính đến ${dateVn(until)}. Còn lại, Tích lũy, Tài sản tổng: số cuối kỳ.',
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryRow(BuildContext context, _Metric m, dynamic v) {
    Widget num(String text, {Color? color, bool bold = false}) => Expanded(
      flex: 6,
      child: Padding(
        padding: const EdgeInsets.only(left: 8),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(
            text,
            style: TextStyle(fontSize: 13, color: color, fontWeight: bold ? FontWeight.w800 : FontWeight.w600),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            flex: 7,
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: m.color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    m.label,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
          num(_plain(v['planned'])),
          num(_plain(v['actual']), color: m.color, bold: true),
          num(_signed(v['difference']), color: _diffColor(context, v['difference'], m.overIsBad)),
        ],
      ),
    );
  }

  Widget _metricChips() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final m in _metrics)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ChoiceChip(
              label: Text(m.label),
              selected: _metric == m,
              onSelected: (_) => setState(() => _metric = m),
            ),
          ),
      ],
    ),
  );

  /// Biểu đồ theo tháng: cột nhạt = kế hoạch, cột đậm = thực tế.
  Widget _chart(BuildContext context, dynamic d) {
    final cs = Theme.of(context).colorScheme;
    final months = List.from(d['months']);
    final m = _metric;
    double maxY = 0, minY = 0;
    for (final r in months) {
      for (final v in [toNum(r[m.key]['planned']), toNum(r[m.key]['actual'])]) {
        if (v > maxY) maxY = v;
        if (v < minY) minY = v;
      }
    }
    if (maxY == 0 && minY == 0) maxY = 1;
    return SectionCard(
      title: 'Theo tháng',
      icon: Icons.bar_chart_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _metricChips(),
          const SizedBox(height: 8),
          Row(
            children: [
              _legend(m.color.withValues(alpha: .3), 'Kế hoạch'),
              const SizedBox(width: 12),
              _legend(m.color, 'Thực tế'),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 200,
            child: BarChart(
              BarChartData(
                maxY: maxY * 1.15,
                minY: minY * 1.15,
                gridData: FlGridData(
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) =>
                      FlLine(color: cs.outlineVariant.withValues(alpha: .4), strokeWidth: 1),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(),
                  rightTitles: const AxisTitles(),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 52,
                      getTitlesWidget: (v, meta) => Text(moneyShort(v), style: const TextStyle(fontSize: 10)),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (v, meta) => Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('T${v.toInt()}', style: const TextStyle(fontSize: 10)),
                      ),
                    ),
                  ),
                ),
                barTouchData: BarTouchData(
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipItem: (group, gi, rod, ri) => BarTooltipItem(
                      '${ri == 0 ? 'KH' : 'TT'} ${moneyShort(rod.toY)}',
                      const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                  ),
                ),
                barGroups: [
                  for (final r in months)
                    BarChartGroupData(
                      x: r['month'],
                      barsSpace: 2,
                      barRods: [
                        BarChartRodData(
                          toY: toNum(r[m.key]['planned']),
                          width: 7,
                          color: m.color.withValues(alpha: .3),
                          borderRadius: BorderRadius.circular(2),
                        ),
                        BarChartRodData(
                          toY: toNum(r[m.key]['actual']),
                          width: 7,
                          color: m.color,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _legend(Color c, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)),
      ),
      const SizedBox(width: 4),
      Text(label, style: const TextStyle(fontSize: 12)),
    ],
  );

  /// Bảng từng tháng của chỉ số đang chọn; bấm một tháng để mở tổng quan tháng đó.
  Widget _monthly(BuildContext context, dynamic d) {
    final cs = Theme.of(context).colorScheme;
    final m = _metric;
    final head = TextStyle(fontSize: 12, color: cs.onSurfaceVariant, fontWeight: FontWeight.w600);
    return SectionCard(
      title: '${m.label} từng tháng',
      icon: Icons.table_rows_rounded,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        children: [
          _metricChips(),
          const SizedBox(height: 8),
          Row(
            children: [
              SizedBox(width: 56, child: Text('Tháng', style: head)),
              Expanded(
                child: Text('Kế hoạch', textAlign: TextAlign.right, style: head),
              ),
              Expanded(
                child: Text('Thực tế', textAlign: TextAlign.right, style: head),
              ),
              Expanded(
                child: Text('Chênh lệch', textAlign: TextAlign.right, style: head),
              ),
            ],
          ),
          const Divider(height: 10),
          for (final r in List.from(d['months'])) _monthRow(context, d['year'], r),
          if (!m.cumulative) ...[
            const Divider(height: 10),
            _cells(
              context,
              const Text('Cả năm', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
              d['totals'][m.key],
              bold: true,
            ),
          ],
        ],
      ),
    );
  }

  Widget _monthRow(BuildContext context, int year, dynamic r) {
    final cs = Theme.of(context).colorScheme;
    final status = r['status'];
    final current = status == 'current';
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () {
        context.read<AppState>().setMonth(DateTime(year, r['month']));
        Navigator.pop(context);
      },
      child: Container(
        decoration: current
            ? BoxDecoration(color: AppColors.income.withValues(alpha: .14), borderRadius: BorderRadius.circular(8))
            : null,
        child: _cells(
          context,
          Text(
            'T${r['month']}',
            style: TextStyle(
              fontWeight: current ? FontWeight.w800 : FontWeight.w600,
              color: current ? AppColors.income : (status == 'future' ? cs.outline : null),
            ),
          ),
          r[_metric.key],
          future: status == 'future',
        ),
      ),
    );
  }

  Widget _cells(BuildContext context, Widget label, dynamic v, {bool bold = false, bool future = false}) {
    final cs = Theme.of(context).colorScheme;
    Widget cell(String text, Color? color) => Expanded(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: Text(
          text,
          style: TextStyle(fontSize: 12, color: color, fontWeight: bold ? FontWeight.w800 : FontWeight.w600),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
      child: Row(
        children: [
          SizedBox(
            width: 52,
            child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: label),
          ),
          cell(_plain(v['planned']), future ? cs.onSurfaceVariant : null),
          cell(_plain(v['actual']), _metric.color),
          cell(_signed(v['difference']), _diffColor(context, v['difference'], _metric.overIsBad)),
        ],
      ),
    );
  }

  /// Theo danh mục: thanh tiến độ thực tế / kế hoạch + 3 số.
  Widget _categories(BuildContext context, dynamic d) {
    final cs = Theme.of(context).colorScheme;
    final list = List.from(_expenseCats ? d['expense_categories'] : d['income_categories']);
    final color = _expenseCats ? AppColors.expense : AppColors.income;
    return SectionCard(
      title: 'Theo danh mục',
      icon: Icons.category_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('Chi')),
              ButtonSegment(value: false, label: Text('Thu')),
            ],
            selected: {_expenseCats},
            onSelectionChanged: (v) => setState(() => _expenseCats = v.first),
          ),
          const SizedBox(height: 8),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text('Chưa có số liệu', style: TextStyle(color: cs.onSurfaceVariant)),
            ),
          for (final c in list) _categoryRow(context, c, color),
        ],
      ),
    );
  }

  Widget _categoryRow(BuildContext context, dynamic c, Color color) {
    final cs = Theme.of(context).colorScheme;
    final p = toNum(c['planned']);
    final a = toNum(c['actual']);
    final over = _expenseCats && p > 0 && a > p;
    Widget kv(String k, String v, {Color? col}) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k, style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant)),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              v,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: col),
            ),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconBubble(categoryIcon(c['name']), color: colorFor(c['name']), size: 34),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(c['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    if (p > 0)
                      Text(
                        '${(a / p * 100).round()}%',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: over ? AppColors.expense : null,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                LinearProgressIndicator(
                  value: p > 0 ? (a / p).clamp(0, 1).toDouble() : (a > 0 ? 1 : 0),
                  color: over ? AppColors.expense : color,
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    kv('Kế hoạch', money(p, symbol: false)),
                    kv('Thực tế', money(a, symbol: false), col: color),
                    kv('Chênh lệch', _signed(c['difference']), col: _diffColor(context, c['difference'], _expenseCats)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _members(BuildContext context, dynamic data) {
    final items = List.from(data['items']);
    if (items.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final head = TextStyle(fontSize: 12, color: cs.onSurfaceVariant, fontWeight: FontWeight.w600);
    Widget row(Widget leading, String name, dynamic v, {bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          leading,
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              name,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600),
            ),
          ),
          SizedBox(
            width: 80,
            child: Text(
              moneyShort(v['income']),
              textAlign: TextAlign.right,
              style: const TextStyle(color: AppColors.income, fontWeight: FontWeight.w700),
            ),
          ),
          SizedBox(
            width: 80,
            child: Text(
              moneyShort(v['expense']),
              textAlign: TextAlign.right,
              style: const TextStyle(color: AppColors.expense, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    return SectionCard(
      title: 'Theo thành viên (thực tế)',
      icon: Icons.groups_rounded,
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(child: SizedBox()),
              SizedBox(
                width: 80,
                child: Text('Thu', textAlign: TextAlign.right, style: head),
              ),
              SizedBox(
                width: 80,
                child: Text('Chi', textAlign: TextAlign.right, style: head),
              ),
            ],
          ),
          for (final m in items) row(MemberAvatar(m['id'] == null ? null : m['name'], size: 28), m['name'], m),
          const Divider(height: 14),
          row(IconBubble(Icons.functions_rounded, size: 28, color: cs.primary), 'Tổng', data['total'], bold: true),
        ],
      ),
    );
  }
}

/// Thu chi 5 năm (năm đang xem ± 2) theo từng tháng tài chính, biểu đồ đường:
/// nét liền = thực tế (tháng đã qua / hiện tại), nét đứt = kế hoạch. Dùng timeline (cache theo năm).
class _FiveYearChart extends StatelessWidget {
  const _FiveYearChart({required this.year});

  final int year;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final years = [for (var y = year - 2; y <= year + 2; y++) y];
    return AsyncView(
      key: ValueKey('five-$year'),
      watchMonth: false,
      load: () => Future.wait([
        for (final y in years) s.api.get(s.api.f('reports/timeline'), query: {'year': y}),
      ]),
      builder: (context, data, reload) {
        final cs = Theme.of(context).colorScheme;
        final months = [for (final d in data as List) ...List.from((d as Map)['months'] ?? const [])];
        double v(dynamic m, String side, String key) => m[side] == null ? 0 : toNum(m[side][key]).toDouble();
        // Đường thực tế chỉ tới tháng có số liệu; kế hoạch phủ cả 5 năm.
        List<FlSpot> spots(String side, String key) => [
          for (var i = 0; i < months.length; i++)
            if (months[i][side] != null) FlSpot(i.toDouble(), v(months[i], side, key)),
        ];
        final lines = [
          ('Thu KH', spots('planned', 'income'), AppColors.income.withValues(alpha: .45), true),
          ('Chi KH', spots('planned', 'expense'), AppColors.expense.withValues(alpha: .45), true),
          ('Thu TT', spots('actual', 'income'), AppColors.income, false),
          ('Chi TT', spots('actual', 'expense'), AppColors.expense, false),
        ];
        var maxY = 0.0, minY = 0.0;
        for (final l in lines) {
          for (final p in l.$2) {
            if (p.y > maxY) maxY = p.y;
            if (p.y < minY) minY = p.y;
          }
        }
        if (maxY == 0 && minY == 0) maxY = 1;
        // Tổng từng năm: thực tế nếu đã có, không thì kế hoạch.
        final totals = [
          for (var i = 0; i < years.length; i++)
            () {
              final ms = List.from((data[i] as Map)['months'] ?? const []);
              final hasActual = ms.any((m) => m['actual'] != null);
              double sum(String side, String key) => ms.fold(0.0, (a, m) => a + v(m, side, key));
              return (
                years[i],
                hasActual ? sum('actual', 'income') : sum('planned', 'income'),
                hasActual ? sum('actual', 'expense') : sum('planned', 'expense'),
                hasActual,
              );
            }(),
        ];
        return SectionCard(
          title: 'Thu chi 5 năm (${years.first}–${years.last})',
          icon: Icons.show_chart_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  _lineLegend(AppColors.income, 'Thu thực tế'),
                  _lineLegend(AppColors.expense, 'Chi thực tế'),
                  _lineLegend(AppColors.income.withValues(alpha: .45), 'Thu KH', dashed: true),
                  _lineLegend(AppColors.expense.withValues(alpha: .45), 'Chi KH', dashed: true),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 220,
                child: LineChart(
                  LineChartData(
                    minX: 0,
                    maxX: (months.length - 1).toDouble(),
                    maxY: maxY * 1.1,
                    minY: minY * 1.1,
                    gridData: FlGridData(
                      verticalInterval: 12,
                      getDrawingHorizontalLine: (_) =>
                          FlLine(color: cs.outlineVariant.withValues(alpha: .4), strokeWidth: 1),
                      getDrawingVerticalLine: (_) =>
                          FlLine(color: cs.outlineVariant.withValues(alpha: .6), strokeWidth: 1),
                    ),
                    borderData: FlBorderData(show: false),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(),
                      rightTitles: const AxisTitles(),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 52,
                          getTitlesWidget: (v, meta) => Text(moneyShort(v), style: const TextStyle(fontSize: 10)),
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          interval: 1,
                          getTitlesWidget: (v, meta) {
                            final i = v.toInt();
                            // Nhãn năm ở giữa mỗi năm (tháng 6).
                            if (v != i || i % 12 != 5 || i >= months.length) return const SizedBox.shrink();
                            final y = months[i]['year'];
                            return Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                '$y',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: y == year ? FontWeight.w800 : FontWeight.w500,
                                  color: y == year ? cs.primary : null,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    lineTouchData: LineTouchData(
                      touchTooltipData: LineTouchTooltipData(
                        fitInsideHorizontally: true,
                        fitInsideVertically: true,
                        getTooltipItems: (spots) => [
                          for (final (k, sp) in spots.indexed)
                            LineTooltipItem(
                              '${k == 0 ? 'T${months[sp.x.toInt()]['month']}/${months[sp.x.toInt()]['year']}\n' : ''}'
                              '${lines[sp.barIndex].$1} ${moneyShort(sp.y)}',
                              TextStyle(
                                color: lines[sp.barIndex].$3.withValues(alpha: 1),
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                    ),
                    lineBarsData: [
                      for (final l in lines)
                        LineChartBarData(
                          spots: l.$2,
                          color: l.$3,
                          barWidth: l.$4 ? 1.5 : 2.2,
                          isCurved: true,
                          preventCurveOverShooting: true,
                          dashArray: l.$4 ? [5, 4] : null,
                          dotData: const FlDotData(show: false),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              for (final t in totals)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 64,
                        child: Text(
                          '${t.$1}',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: t.$1 == year ? cs.primary : null,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          '+${moneyShort(t.$2)}',
                          textAlign: TextAlign.right,
                          style: const TextStyle(color: AppColors.income, fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          '−${moneyShort(t.$3)}',
                          textAlign: TextAlign.right,
                          style: const TextStyle(color: AppColors.expense, fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          moneyShort(t.$2 - t.$3),
                          textAlign: TextAlign.right,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                        ),
                      ),
                      SizedBox(
                        width: 28,
                        child: Text(
                          t.$4 ? 'TT' : 'KH',
                          textAlign: TextAlign.right,
                          style: TextStyle(fontSize: 10.5, color: cs.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 4),
              Text(
                'Theo tháng tài chính. Chi = chi đã thanh toán (không bằng thẻ) + thanh toán thẻ. '
                'Tổng năm: TT = thực tế các tháng đã qua, KH = năm chưa có số thực tế.',
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _lineLegend(Color c, String label, {bool dashed = false}) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(
        width: 18,
        child: dashed
            ? Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [for (var i = 0; i < 3; i++) Container(width: 4, height: 2, color: c)],
              )
            : Container(
                height: 3,
                decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2)),
              ),
      ),
      const SizedBox(width: 4),
      Text(label, style: const TextStyle(fontSize: 12)),
    ],
  );
}
