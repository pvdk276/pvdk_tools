import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import 'common.dart';

/// Chỉ số có thể đặt mục tiêu năm (cùng khóa với timeline).
///  - flow: cộng dồn thực tế các tháng (Thu, Chi, Vay, Tích lũy trong tháng);
///  - còn lại: số thực tế của tháng gần nhất đã có số (Còn lại, Tích lũy, Tổng tài sản).
///  - lowerIsBetter: Chi, Vay — thực tế không vượt mục tiêu là đạt.
class GoalMetric {
  const GoalMetric(this.key, this.label, this.color, {this.flow = false, this.lowerIsBetter = false});

  final String key;
  final String label;
  final Color color;
  final bool flow;
  final bool lowerIsBetter;
}

const goalMetrics = [
  GoalMetric('income', 'Thu', AppColors.income, flow: true),
  GoalMetric('expense', 'Chi (gồm thẻ)', AppColors.expense, flow: true, lowerIsBetter: true),
  GoalMetric('loan', 'Vay', Color(0xFF7C3AED), flow: true, lowerIsBetter: true),
  GoalMetric('saving', 'Tích lũy trong tháng', Color(0xFFF59E0B), flow: true),
  GoalMetric('remaining', 'Còn lại', Color(0xFF2563EB)),
  GoalMetric('accumulation', 'Tích lũy', AppColors.warning),
  GoalMetric('total_assets', 'Tổng tài sản', Color(0xFF6366F1)),
];

/// Đánh giá một mục tiêu bằng số thực tế của năm (server tính: [actual] của gia đình hoặc của thành viên).
class GoalResult {
  GoalResult(this.metric, this.target, this.actual);

  final GoalMetric metric;
  final double target;

  /// null: năm chưa có tháng nào có số thực tế.
  final double? actual;

  double get progress => target == 0 ? (actual == null ? 0 : 1) : ((actual ?? 0) / target).clamp(0, 1).toDouble();

  bool get achieved {
    final a = actual;
    if (a == null) return false;
    return metric.lowerIsBetter ? a <= target : a >= target;
  }

  /// Chênh lệch theo hướng tốt (+ là tốt).
  double get gap => metric.lowerIsBetter ? target - (actual ?? 0) : (actual ?? 0) - target;
}

/// Kết quả các mục tiêu đã đặt, theo thứ tự [goalMetrics]. [d] = kết quả API plan/goal.
List<GoalResult> evaluateGoals(Map? d) {
  final g = (d?['goals'] as Map?) ?? const {};
  final actual = d?['actual'] as Map?;
  return [
    for (final m in goalMetrics)
      if (g[m.key] != null) GoalResult(m, toNum(g[m.key]), actual == null ? null : toNum(actual[m.key])),
  ];
}

/// Được sửa mục tiêu: chung (memberId null) → chủ hộ / quản trị; riêng → chính người đó hoặc chủ hộ / quản trị.
bool canEditGoal(AppState s, int? memberId) => !s.isMember || (memberId != null && memberId == s.myId);

/// Tải mục tiêu năm theo bộ lọc thành viên đang chọn (null = chung).
Future<Map> loadYearGoal(AppState s, int year) async =>
    Map.from(await s.api.get(s.api.f('plan/goal'), query: {'year': year, 'member_id': ?s.memberFilter}) as Map);

/// Sửa mục tiêu + ghi chú năm. Trả về true khi đã lưu.
Future<bool> editYearGoal(BuildContext context, int year, Map? goal) async {
  final memberId = goal?['member_id'] as int?;
  final s = context.read<AppState>();
  final goals = Map.from(goal?['goals'] ?? const {});
  final ctrls = {
    for (final m in goalMetrics)
      m.key: TextEditingController(text: goals[m.key] == null ? '' : moneyInput(goals[m.key])),
  };
  final enabled = {for (final m in goalMetrics) m.key: goals[m.key] != null};
  final note = TextEditingController(text: goal?['note'] ?? '');
  final key = GlobalKey<FormState>();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        icon: const Icon(Icons.emoji_events_rounded, color: AppColors.warning),
        title: Text('Mục tiêu năm $year${goalOwnerLabel(s, memberId)}'),
        content: Form(
          key: key,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: note,
                  minLines: 2,
                  maxLines: 6,
                  decoration: const InputDecoration(
                    labelText: 'Ghi chú năm',
                    prefixIcon: Icon(Icons.sticky_note_2_outlined),
                  ),
                ),
                const SizedBox(height: 8),
                for (final m in goalMetrics) ...[
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: enabled[m.key],
                    title: Text(m.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      m.flow ? 'Tổng thực tế cả năm' : 'Thực tế tháng gần nhất',
                      style: const TextStyle(fontSize: 11),
                    ),
                    onChanged: (v) => set(() => enabled[m.key] = v ?? false),
                  ),
                  if (enabled[m.key]!)
                    MoneyField(
                      controller: ctrls[m.key]!,
                      label: m.lowerIsBetter ? 'Tối đa' : 'Mục tiêu',
                      allowZero: true,
                      icon: Icons.flag_rounded,
                    ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
          FilledButton(
            onPressed: () => key.currentState!.validate() ? Navigator.pop(c, true) : null,
            child: const Text('Lưu'),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return false;
  final r = await runAction(
    context,
    () => s.api.put(s.api.f('plan/goal'), {
      'year': year,
      'member_id': memberId,
      'note': note.text.trim(),
      'goals': {
        for (final m in goalMetrics)
          if (enabled[m.key]!) m.key: parseMoney(ctrls[m.key]!.text) ?? 0,
      },
    }),
    success: 'Đã lưu mục tiêu năm $year',
  );
  return r != null;
}

/// Một dòng mục tiêu: tên, thực tế / mục tiêu, thanh tiến độ, trạng thái.
class GoalRow extends StatelessWidget {
  const GoalRow(this.r, {super.key, this.compact = false});

  final GoalResult r;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final actual = r.actual;
    final statusColor = actual == null
        ? cs.outline
        : r.achieved
        ? AppColors.income
        : (r.metric.lowerIsBetter ? AppColors.expense : AppColors.warning);
    final status = actual == null
        ? 'Chưa có số thực tế'
        : r.achieved
        ? (r.metric.lowerIsBetter ? 'Trong mục tiêu · còn ${moneyShort(r.gap)}' : 'Đạt · vượt ${moneyShort(r.gap)}')
        : (r.metric.lowerIsBetter ? 'Vượt ${moneyShort(-r.gap)}' : 'Còn thiếu ${moneyShort(-r.gap)}');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              width: 4,
              height: 14,
              decoration: BoxDecoration(color: r.metric.color, borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                r.metric.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: compact ? 12 : 14),
              ),
            ),
            if (r.achieved) const Icon(Icons.check_circle_rounded, size: 16, color: AppColors.income),
          ],
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: actual == null ? '—' : (compact ? moneyShort(actual) : money(actual, symbol: false)),
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: compact ? 13 : 15),
                ),
                TextSpan(
                  text: ' / ${compact ? moneyShort(r.target) : money(r.target, symbol: false)}',
                  style: TextStyle(fontSize: compact ? 11 : 12, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: r.progress,
            minHeight: compact ? 4 : 6,
            color: r.metric.lowerIsBetter && actual != null && !r.achieved ? AppColors.expense : r.metric.color,
            backgroundColor: r.metric.color.withValues(alpha: .12),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          status,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: compact ? 10.5 : 12, color: statusColor, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

/// " · Tôi" / " · tên thành viên" cho mục tiêu riêng; rỗng cho mục tiêu chung.
String goalOwnerLabel(AppState s, int? memberId) => memberId == null ? '' : ' · ${s.memberName(memberId) ?? ''}';

/// Thẻ mục tiêu + ghi chú năm (theo bộ lọc thành viên): tiêu đề, ghi chú 1 dòng, các mục tiêu cuộn ngang.
/// Chiều cao cố định (dùng được trong timeline). Bấm để thêm / sửa nếu có quyền.
class YearGoalCard extends StatefulWidget {
  const YearGoalCard({super.key, required this.year, this.hideWhenEmpty = false, this.margin});

  final int year;

  /// Không có mục tiêu, ghi chú và không có quyền thêm → ẩn (dashboard).
  final bool hideWhenEmpty;
  final EdgeInsetsGeometry? margin;

  @override
  State<YearGoalCard> createState() => _YearGoalCardState();
}

class _YearGoalCardState extends State<YearGoalCard> {
  String? _key;
  Map? _data;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reloadIfNeeded(context.watch<AppState>());
  }

  @override
  void didUpdateWidget(YearGoalCard old) {
    super.didUpdateWidget(old);
    _reloadIfNeeded(context.read<AppState>());
  }

  void _reloadIfNeeded(AppState s) {
    final key = '${s.revision}-${widget.year}-${s.memberFilter}-${s.api.familyId}';
    if (key == _key) return;
    _key = key;
    loadYearGoal(s, widget.year)
        .then((d) {
          if (mounted && key == _key) setState(() => _data = d);
        })
        .catchError((_) {
          // Không xem được (VD thành viên bị giới hạn) → giữ trống.
          if (mounted && key == _key) setState(() => _data = {'error': true});
        });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final s = context.watch<AppState>();
    final d = _data;
    final loading = d == null || d['year'] != widget.year && d['error'] != true;
    final memberId = s.memberFilter;
    final canEdit = d?['error'] != true && canEditGoal(s, memberId);
    final note = (d?['note'] ?? '').toString();
    final results = loading ? <GoalResult>[] : evaluateGoals(d);
    if (widget.hideWhenEmpty && !loading && results.isEmpty && note.isEmpty && !canEdit) {
      return const SizedBox.shrink();
    }
    final done = results.where((r) => r.achieved).length;
    final through = d?['through'];
    return Padding(
      padding: widget.margin ?? const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Card(
        color: Color.alphaBlend(
          AppColors.warning.withValues(alpha: .06),
          Theme.of(context).cardTheme.color ?? cs.surface,
        ),
        child: InkWell(
          onTap: canEdit && !loading ? () => editYearGoal(context, widget.year, d) : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: 26,
                  child: Row(
                    children: [
                      const Icon(Icons.emoji_events_rounded, size: 18, color: AppColors.warning),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Mục tiêu năm ${widget.year}${goalOwnerLabel(s, memberId)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (results.isNotEmpty)
                        Text(
                          'Đạt $done/${results.length}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: done == results.length ? AppColors.income : cs.onSurfaceVariant,
                          ),
                        ),
                      const Spacer(),
                      if (through != null)
                        Text('đến T${through['month']}', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                      if (canEdit && !loading) ...[
                        const SizedBox(width: 6),
                        Icon(results.isEmpty ? Icons.add_rounded : Icons.edit_rounded, size: 16, color: cs.outline),
                      ],
                      const SizedBox(width: 6),
                    ],
                  ),
                ),
                SizedBox(
                  height: 18,
                  child: note.isEmpty
                      ? null
                      : Row(
                          children: [
                            const Icon(Icons.sticky_note_2_rounded, size: 14, color: noteColor),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                note,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12, color: noteColor, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 76,
                  child: loading
                      ? const Center(
                          child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                        )
                      : results.isEmpty
                      ? Center(
                          child: Text(
                            canEdit ? 'Chưa đặt mục tiêu — bấm để thêm' : 'Chưa đặt mục tiêu',
                            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                          ),
                        )
                      : ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: results.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 14),
                          itemBuilder: (_, i) => SizedBox(width: 140, child: GoalRow(results[i], compact: true)),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
