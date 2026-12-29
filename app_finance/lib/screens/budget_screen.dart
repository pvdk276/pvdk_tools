import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/habits.dart';
import '../core/icons.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/responsive.dart';
import '../widgets/details_editor.dart';
import '../widgets/pay_dialog.dart';
import '../widgets/year_goal.dart';
import 'expense_group_screens.dart';
import 'loan_detail_screen.dart';
import 'plan_timeline_screen.dart';
import 'planning_screens.dart';

class BudgetScreen extends StatelessWidget {
  const BudgetScreen({super.key});

  static const _remainingTab = _IconTab(Icons.dashboard_rounded, 'Tổng quan');
  static const _tabs = [
    _IconTab(Icons.north_east_rounded, 'Chi'),
    _IconTab(Icons.south_west_rounded, 'Thu'),
    _IconTab(Icons.credit_card_rounded, 'Thẻ'),
    _IconTab(Icons.account_balance_rounded, 'Vay'),
    _IconTab(Icons.diamond_rounded, 'Tích lũy'),
  ];
  static const _views = [
    _BudgetTab('expense'),
    _BudgetTab('income'),
    _ObligationTab('card'),
    _ObligationTab('loan'),
    _SavingTab(),
  ];

  @override
  Widget build(BuildContext context) {
    // Màn hình lớn: cột 1 luôn hiện Tổng quan, cột 2 là các tab còn lại.
    return LayoutBuilder(builder: (context, c) => _build(context, split: SplitView.isSplit(c)));
  }

  Widget _tabBar(BuildContext context, List<Widget> tabs) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: Container(
      height: 42,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(30),
      ),
      padding: const EdgeInsets.all(4),
      child: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: tabs),
    ),
  );

  Widget _build(BuildContext context, {required bool split}) {
    return DefaultTabController(
      key: ValueKey(split),
      length: split ? _tabs.length : _tabs.length + 1,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Kế hoạch'),
          actions: [
            // Lọc theo thành viên: tab Thu / Chi chỉ hiện kế hoạch được giao cho người đó.
            const MemberFilterButton(),
            IconButton(
              tooltip: 'Timeline theo năm',
              icon: const Icon(Icons.view_timeline_rounded),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => PlanTimelineScreen(focus: context.read<AppState>().month)),
              ),
            ),
          ],
          bottom: PreferredSize(
            preferredSize: Size.fromHeight(split ? 76 : 126),
            child: Column(
              children: [
                const MonthSelector(),
                const _YearPlanBadge(),
                if (!split) _tabBar(context, const [_remainingTab, ..._tabs]),
              ],
            ),
          ),
        ),
        body: split
            ? ContentWidth(
                maxWidth: Breakpoints.splitContent,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Expanded(child: _OverviewTab()),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: Column(
                        children: [
                          const SizedBox(height: 8),
                          _tabBar(context, _tabs),
                          const Expanded(child: TabBarView(children: _views)),
                        ],
                      ),
                    ),
                  ],
                ),
              )
            : const ContentWidth(child: TabBarView(children: [_OverviewTab(), ..._views])),
      ),
    );
  }
}

/// Badge kế hoạch cuối năm: Còn lại KH / Tổng tài sản KH (tháng 12 của năm đang chọn).
/// Tự tải lại khi kế hoạch thay đổi (revision) hoặc đổi năm.
class _YearPlanBadge extends StatefulWidget {
  const _YearPlanBadge();

  @override
  State<_YearPlanBadge> createState() => _YearPlanBadgeState();
}

class _YearPlanBadgeState extends State<_YearPlanBadge> {
  String? _key;
  Map? _data;
  bool _loading = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = context.watch<AppState>();
    final key = '${s.revision}-${s.year}-${s.api.familyId}';
    if (key != _key) {
      _key = key;
      _load(s);
    }
  }

  Future<void> _load(AppState s) async {
    final year = s.year;
    setState(() => _loading = true);
    try {
      final d = await s.api.get(s.api.f('plan/year'), query: {'year': year});
      if (mounted && year == context.read<AppState>().year) setState(() => _data = d as Map);
    } catch (_) {
      // Badge chỉ để tham khảo; lỗi thì giữ số cũ.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final year = context.read<AppState>().year;
    final d = _data;
    final muted = TextStyle(fontSize: 12, color: cs.onSurfaceVariant);
    final strong = TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: cs.onSurface);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Row(
        children: [
          Icon(Icons.flag_rounded, size: 14, color: cs.primary),
          const SizedBox(width: 6),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: d == null
                    ? [TextSpan(text: _loading ? 'Đang tính kế hoạch cuối năm $year…' : 'Kế hoạch cuối năm $year')]
                    : [
                        TextSpan(text: 'KH cuối năm $year: còn lại '),
                        TextSpan(text: moneyShort(d['remaining_planned']), style: strong),
                        const TextSpan(text: ' · tổng tài sản '),
                        TextSpan(text: moneyShort(d['total_assets_planned']), style: strong),
                      ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _IconTab extends StatelessWidget {
  const _IconTab(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Tab(
    height: 34,
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 16), const SizedBox(width: 6), Text(text)]),
  );
}

class _BudgetTab extends StatelessWidget {
  const _BudgetTab(this.type);

  final String type;

  bool get _expense => type == 'expense';

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final color = _expense ? AppColors.expense : AppColors.income;
    return AsyncView(
      load: () async {
        final q = {'year': s.year, 'month': s.monthNo};
        return [
          await s.api.get(s.api.f('budgets'), query: {...q, 'type': type}),
          await s.api.get(s.api.f('recurring-expenses'), query: {...q, 'kind': type}),
          // Khoản chi / thu có chi tiết áp dụng cho tháng này.
          await s.api.get(s.api.f('expense-groups'), query: {...q, 'kind': type}),
          // Kế hoạch phát sinh thêm theo từng khoản.
          await s.api.get(s.api.f('plan-items'), query: {...q, 'kind': type}),
        ];
      },
      builder: (context, data, reload) {
        // Lọc theo thành viên: chỉ khoản cố định / phát sinh / khoản chi có chi tiết được giao cho người đó
        // (bỏ kế hoạch theo danh mục — là kế hoạch chung).
        final filter = context.select<AppState, int?>((s) => s.memberFilter);
        final scoped = filter != null;
        bool assigned(dynamic r) => !scoped || r['assignee_id'] == filter;
        final lines = scoped ? const [] : List.from(data[0]);
        final groups = List.from(data[2]).where(assigned).toList();
        final groupPlanned = groups.fold<double>(0, (a, g) => a + toNum(g['planned_amount']));
        final items = List.from(data[3]['items'] ?? []).where(assigned).toList();
        final itemsPlanned = items.fold<double>(0, (a, i) => a + toNum(i['amount']));
        final itemsActual = items.fold<double>(0, (a, i) => a + toNum(i['actual_amount']));
        var recurring = data[1];
        if (scoped) {
          final rs = List.from(recurring['items']).where(assigned).toList();
          final paid = rs.where((r) => r['paid'] == true);
          recurring = {
            ...Map.from(recurring),
            'items': rs,
            'planned_total': rs.where((r) => r['is_skipped'] != true).fold<double>(0, (a, r) => a + toNum(r['amount'])),
            'paid_total': paid.fold<double>(0, (a, r) => a + toNum(r['confirmed_amount'])),
            'paid_count': paid.length,
          };
        }
        final planned = scoped
            ? toNum(recurring['planned_total']) + groupPlanned + itemsPlanned
            : lines.fold<double>(0, (a, l) => a + toNum(l['planned_amount'])) + groupPlanned + itemsPlanned;
        final actual = scoped
            ? toNum(recurring['paid_total']) +
                  groups.fold<double>(0, (a, g) => a + toNum(g['actual_amount'])) +
                  itemsActual
            : lines.fold<double>(0, (a, l) => a + toNum(l['actual_amount']));
        final extraPlanned = lines.fold<double>(0, (a, l) => a + toNum(l['extra_planned']));
        final extraActual = lines.fold<double>(0, (a, l) => a + toNum(l['extra_actual']));
        // Theo danh mục: kế hoạch cũ theo danh mục, hoặc phát sinh chưa gắn khoản kế hoạch nào.
        final shown = lines
            .where((l) => toNum(l['extra_planned']) > 0 || toNum(l['extra_actual'] ?? l['actual_amount']) > 0)
            .toList();
        return ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 120),
          children: [
            PlanSummary(
              planned: planned,
              actual: actual,
              color: color,
              mode: _expense ? 'expense' : 'income',
              hint: _expense
                  ? 'Kế hoạch chi = chi cố định + khoản chi có chi tiết + chi phát sinh thêm. '
                        'Thực tế gồm cả khoản đã nhập chưa thanh toán.'
                  : 'Kế hoạch thu = thu cố định + khoản thu có chi tiết + thu phát sinh thêm.',
            ),
            // Phía trên: cố định hàng tháng. Phía dưới: phát sinh thêm theo danh mục.
            RecurringChecklist(recurring),
            _GroupSection(groups, planned: groupPlanned, kind: type),
            PlanSection(
              title: '${_expense ? 'Chi' : 'Thu'} phát sinh thêm',
              icon: Icons.category_rounded,
              color: color,
              actual: extraActual + itemsActual,
              planned: extraPlanned + itemsPlanned,
              empty: 'Chưa có kế hoạch hay phát sinh thêm.',
              footer: TextButton.icon(
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(_expense ? 'Thêm kế hoạch chi' : 'Thêm kế hoạch thu'),
                onPressed: () => showPlanItemForm(context, type),
              ),
              children: [
                for (final i in items) planItemRow(context, i, type),
                for (final l in shown) _line(context, l),
              ],
            ),
          ],
        );
      },
    );
  }

  /// Dòng phát sinh thêm theo danh mục (không gồm khoản cố định).
  Widget _line(BuildContext context, dynamic l) {
    final p = toNum(l['extra_planned']);
    final a = toNum(l['extra_actual'] ?? l['actual_amount']);
    final over = _expense && a > p + 0.5;
    final name = l['category_name'] as String;
    final c = colorFor(name);
    final cs = Theme.of(context).colorScheme;
    final diff = p - a;
    final pending = toNum(l['pending_amount']);
    return InkWell(
      onTap: () => _edit(context, l),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 16, 10),
        child: Row(
          children: [
            IconBubble(categoryIcon(name, type: type), color: c, size: 30),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                        ),
                      ),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: money(a, symbol: false),
                              style: TextStyle(fontWeight: FontWeight.w800, color: over ? AppColors.expense : null),
                            ),
                            TextSpan(
                              text: ' / ${money(p, symbol: false)}',
                              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                        style: const TextStyle(fontSize: 13),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: p > 0 ? (a / p).clamp(0, 1).toDouble() : (a > 0 ? 1 : 0),
                      minHeight: 4,
                      color: over ? AppColors.expense : c,
                      backgroundColor: c.withValues(alpha: .12),
                    ),
                  ),
                  const SizedBox(height: 4),
                  planMeta(context, [
                    if (p <= 0)
                      ('Chưa có kế hoạch', null)
                    else if (over)
                      ('Vượt ${moneyShort(-diff)}', AppColors.expense)
                    else if (_expense)
                      (diff.abs() < 0.5 ? 'Đủ kế hoạch' : 'Còn ${moneyShort(diff)}', AppColors.income)
                    else
                      (
                        diff <= 0.5 ? 'Đạt kế hoạch' : 'Còn thiếu ${moneyShort(diff)}',
                        diff <= 0.5 ? AppColors.income : null,
                      ),
                    if (_expense && pending > 0) ('Chưa thanh toán ${moneyShort(pending)}', AppColors.warning),
                    if (l['note'] != null) (l['note'], null),
                  ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _edit(BuildContext context, dynamic l) async {
    final s = context.read<AppState>();
    final amount = TextEditingController(text: moneyInput(l['extra_planned'] ?? l['planned_amount']));
    final note = TextEditingController(text: l['note'] ?? '');
    final key = GlobalKey<FormState>();
    final name = l['category_name'] as String;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AppDialog(
        icon: IconBubble(categoryIcon(name, type: type), color: colorFor(name), size: 48),
        title: Text(name),
        content: Form(
          key: key,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              MoneyField(
                controller: amount,
                label: 'Kế hoạch phát sinh thêm',
                allowZero: true,
                icon: Icons.flag_rounded,
              ),
              TextFormField(
                controller: note,
                decoration: const InputDecoration(labelText: 'Ghi chú', prefixIcon: Icon(Icons.notes_rounded)),
              ),
              const SizedBox(height: 8),
              KV(
                'Thực tế phát sinh thêm',
                money(l['extra_actual'] ?? l['actual_amount']),
                icon: Icons.check_circle_rounded,
                bold: true,
              ),
              if (toNum(l['recurring_amount']) > 0 || toNum(l['recurring_actual']) > 0)
                KV(
                  _expense ? 'Chi cố định (KH / TT)' : 'Thu cố định (KH / TT)',
                  '${moneyShort(l['recurring_amount'])} / ${moneyShort(l['recurring_actual'])}',
                  icon: Icons.repeat_rounded,
                ),
            ],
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
    );
    if (ok != true || !context.mounted) return;
    await runAction(
      context,
      () => s.api.put(s.api.f('budgets'), {
        'year': s.year,
        'month': s.monthNo,
        'items': [
          {
            'category_id': l['category_id'],
            'planned_amount': parseMoney(amount.text) ?? 0,
            'note': note.text.trim().isEmpty ? null : note.text.trim(),
          },
        ],
      }),
    );
  }
}

/// Thêm / sửa một khoản kế hoạch chi/thu phát sinh thêm (mỗi khoản riêng):
/// loại (chỉ để thống kê), số tiền kế hoạch, tháng, nội dung (tên khoản).
Future<void> showPlanItemForm(BuildContext context, String type, {dynamic existing}) async {
  final s = context.read<AppState>();
  final expense = type == 'expense';
  List cats;
  try {
    cats = List.from(await s.api.get(s.api.f('categories')))
        .where((c) => c['type'] == type && (c['is_hidden'] != true || c['id'] == existing?['category_id']))
        .toList();
  } catch (e) {
    if (context.mounted) showError(context, e);
    return;
  }
  if (!context.mounted) return;
  int? catId = existing?['category_id'];
  // Mới thêm khi đang lọc theo một thành viên → mặc định giao cho người đó.
  int? assigneeId = existing != null ? existing['assignee_id'] : s.memberFilter;
  final p = existing?['period'] != null ? DateTime.parse(existing['period']) : null;
  var month = p != null ? DateTime(p.year, p.month) : DateTime(s.year, s.monthNo);
  final cur = s.currentPeriod;
  final months = {for (var i = -1; i <= 12; i++) DateTime(cur.year, cur.month + i), month}.toList()..sort();
  final amount = TextEditingController(text: moneyInput(existing?['amount']));
  final content = TextEditingController(text: existing?['name'] ?? '');
  // Ghi chú + chi tiết: chỉ để ghi chú, không ảnh hưởng số tiền kế hoạch.
  final note = TextEditingController(text: existing?['note'] ?? '');
  final details = DetailLines(existing?['details']);
  final key = GlobalKey<FormState>();
  final label = expense ? 'kế hoạch chi' : 'kế hoạch thu';
  final ok = await showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AppDialog(
        title: Text(existing == null ? 'Thêm $label' : 'Sửa $label'),
        content: Form(
          key: key,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int?>(
                  key: ValueKey('cat-$catId'),
                  initialValue: catId,
                  isExpanded: true,
                  menuMaxHeight: 360,
                  decoration: const InputDecoration(labelText: 'Loại', prefixIcon: Icon(Icons.category_rounded)),
                  items: [
                    const DropdownMenuItem<int?>(value: null, child: Text('— Không chọn —')),
                    for (final cat in cats)
                      DropdownMenuItem<int?>(
                        value: cat['id'] as int,
                        child: Row(
                          children: [
                            IconBubble(categoryIcon(cat['name'], type: type), color: colorFor(cat['name']), size: 24),
                            const SizedBox(width: 8),
                            Expanded(child: Text(cat['name'], overflow: TextOverflow.ellipsis)),
                          ],
                        ),
                      ),
                  ],
                  onChanged: (v) => set(() => catId = v),
                ),
                MoneyField(controller: amount, label: 'Số tiền kế hoạch', allowZero: true, icon: Icons.flag_rounded),
                DropdownButtonFormField<DateTime>(
                  initialValue: month,
                  menuMaxHeight: 320,
                  decoration: const InputDecoration(
                    labelText: 'Thời gian',
                    prefixIcon: Icon(Icons.calendar_month_rounded),
                  ),
                  items: [
                    for (final m in months) DropdownMenuItem(value: m, child: Text('Tháng ${m.month}/${m.year}')),
                  ],
                  onChanged: (v) => set(() => month = v!),
                ),
                Focus(
                  // Thêm mới: rời ô nội dung mà chưa chọn loại → chọn sẵn loại quen dùng cho nội dung này.
                  onFocusChange: (f) async {
                    if (f || existing != null || catId != null || content.text.trim().isEmpty) return;
                    final h = await fetchHabits(s.api, type, text: content.text);
                    final cat = h['category_id'];
                    if (c.mounted && catId == null && cats.any((x) => x['id'] == cat)) set(() => catId = cat as int);
                  },
                  child: TextFormField(
                    controller: content,
                    decoration: InputDecoration(
                      labelText: expense ? 'Nội dung chi' : 'Nội dung thu',
                      prefixIcon: const Icon(Icons.notes_rounded),
                    ),
                    validator: (v) => (v ?? '').trim().isEmpty ? 'Nhập nội dung' : null,
                  ),
                ),
                AssigneeField(value: assigneeId, onChanged: (v) => set(() => assigneeId = v)),
                TextFormField(
                  controller: note,
                  maxLines: 2,
                  minLines: 1,
                  decoration: const InputDecoration(
                    labelText: 'Ghi chú',
                    prefixIcon: Icon(Icons.sticky_note_2_outlined),
                  ),
                ),
                DetailsEditor(details, hint: 'không ảnh hưởng số tiền kế hoạch'),
              ],
            ),
          ),
        ),
        actions: [
          if (existing != null)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: AppColors.expense),
              onPressed: () => Navigator.pop(c, 'delete'),
              child: const Text('Xóa'),
            ),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
          FilledButton(
            onPressed: () => key.currentState!.validate() ? Navigator.pop(c, 'save') : null,
            child: Text(existing == null ? 'Thêm' : 'Lưu'),
          ),
        ],
      ),
    ),
  );
  if (ok == null || !context.mounted) return;
  if (ok == 'delete') {
    await runAction(context, () async {
      await s.api.delete(s.api.f('plan-items/${existing['id']}'));
      return true;
    }, success: 'Đã xóa');
    return;
  }
  final body = {
    'kind': type,
    'year': month.year,
    'month': month.month,
    'name': content.text.trim(),
    'amount': parseMoney(amount.text) ?? 0,
    'category_id': catId,
    'assignee_id': assigneeId,
    'note': note.text.trim().isEmpty ? null : note.text.trim(),
    'details': details.body,
  };
  await runAction(
    context,
    () => existing == null
        ? s.api.post(s.api.f('plan-items'), body)
        : s.api.put(s.api.f('plan-items/${existing['id']}'), body),
    success: existing == null ? 'Đã thêm kế hoạch' : null,
  );
}

/// Khoản kế hoạch phát sinh thêm — giống dòng khoản cố định: ô tích Đã thanh toán / Đã nhận,
/// tên = nội dung, loại phụ, thực tế / kế hoạch; menu ⋮ để sửa / xóa.
Widget planItemRow(BuildContext context, dynamic i, String type) {
  final cs = Theme.of(context).colorScheme;
  final income = type == 'income';
  final paid = i['paid'] == true;
  final cat = i['category']?['name'] as String?;
  return InkWell(
    onTap: () => togglePlanItem(context, i, type),
    onLongPress: () => showPlanItemForm(context, type, existing: i),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(6, 8, 0, 8),
      child: Row(
        children: [
          PlanCheck(done: paid, onTap: () => togglePlanItem(context, i, type)),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NameWithAssignee(
                  i['name'] ?? '',
                  assigneeId: i['assignee_id'],
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                ),
                const SizedBox(height: 2),
                planMeta(context, [
                  if (cat != null) (cat, null),
                  if ((i['details'] as List?)?.isNotEmpty ?? false) ('${(i['details'] as List).length} chi tiết', null),
                  if ((i['note'] ?? '').toString().isNotEmpty) (i['note'], null),
                  if (!paid && i['entered'] == true)
                    (income ? 'Đã ghi nhận, chưa nhận' : 'Đã ghi nhận, chưa trả', AppColors.warning),
                  if ((i['entries_count'] ?? 0) > 1) ('${i['entries_count']} giao dịch', null),
                ]),
              ],
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => editPlanAmounts(context, i, kind: type, recurring: false),
            child: PlanActualAmounts(
              planned: i['amount'],
              actual: i['entered'] == true ? i['actual'] : null,
              done: paid,
              expense: !income,
            ),
          ),
          // Rộng cố định (= lề 10 + ô 32 của các dòng khác) để số tiền thẳng cột.
          SizedBox(
            width: 42,
            child: PopupMenuButton<String>(
              tooltip: 'Tuỳ chọn',
              icon: Icon(Icons.more_vert_rounded, size: 20, color: cs.onSurfaceVariant),
              padding: EdgeInsets.zero,
              onSelected: (v) => v == 'amounts'
                  ? editPlanAmounts(context, i, kind: type, recurring: false)
                  : showPlanItemForm(context, type, existing: i),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'amounts',
                  child: ListTile(leading: Icon(Icons.payments_rounded), title: Text('Sửa kế hoạch / thực tế')),
                ),
                PopupMenuItem(
                  value: 'edit',
                  child: ListTile(leading: Icon(Icons.edit_rounded), title: Text('Sửa / xóa')),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Tích / bỏ tích khoản kế hoạch (như khoản cố định):
///  - chưa có số thực tế: nhập số + ngày, chọn "Đã thanh toán/Đã nhận" hoặc "Chỉ ghi nhận";
///  - đã ghi nhận: tích → thanh toán / xác nhận các giao dịch chờ;
///  - đã tích: bỏ tích → hoàn tiền ví, số đã ghi nhận vẫn giữ.
Future<void> togglePlanItem(BuildContext context, dynamic i, String type) async {
  final s = context.read<AppState>();
  final income = type == 'income';
  final done = income ? 'Đã nhận' : 'Đã thanh toán';
  final id = i['id'];
  if (i['paid'] == true) {
    final ok = await confirm(
      context,
      'Bỏ đánh dấu ${done.toLowerCase()}?',
      income
          ? 'Bỏ xác nhận đã nhận, số dư ví giảm lại. Số đã ghi nhận vẫn giữ.'
          : 'Hoàn lại số dư ví và Còn lại. Số đã ghi nhận vẫn giữ.',
      ok: 'Bỏ đánh dấu',
    );
    if (!ok || !context.mounted) return;
    await runAction(context, () => s.api.post(s.api.f('plan-items/$id/unpay')));
    return;
  }
  if (i['entered'] == true && (i['pending_count'] ?? 0) == 0) {
    final ok = await confirm(
      context,
      'Hoàn tất "${i['name']}"?',
      'Các giao dịch đã ghi nhận (${money(i['actual'])}) đều đã ${income ? 'nhận' : 'thanh toán'}.',
      ok: done,
    );
    if (!ok || !context.mounted) return;
    await runAction(context, () => s.api.post(s.api.f('plan-items/$id/pay')));
    return;
  }
  final entered = i['transaction'];
  final amount = TextEditingController(text: moneyInput(entered?['amount'] ?? i['amount']));
  // Ngày mặc định: hôm nay nếu thuộc tháng của khoản, không thì ngày đầu tháng đó.
  final (start, end) = s.periodRange;
  final today = DateUtils.dateOnly(DateTime.now());
  var date = entered != null
      ? DateTime.parse(entered['transaction_date'])
      : (today.isBefore(start) || today.isAfter(end) ? start : today);
  final pay = await askPaid(
    context,
    title: i['name'] ?? '',
    category: i['category']?['name'],
    income: income,
    recordOption: entered == null,
    fields: (set) => [
      if (entered != null)
        KV('Thực tế đã ghi nhận', money(i['actual']), icon: Icons.functions_rounded, bold: true)
      else ...[
        MoneyField(controller: amount, label: 'Số tiền thực tế', icon: Icons.payments_rounded),
        DateField(label: income ? 'Ngày nhận' : 'Ngày chi', value: date, onChanged: (d) => set(() => date = d)),
      ],
    ],
  );
  if (pay == null || !context.mounted) return;
  await runAction(
    context,
    () => s.api.post(s.api.f('plan-items/$id/pay'), {
      if (entered == null) 'amount': parseMoney(amount.text),
      if (entered == null) 'transaction_date': dateIso(date),
      if (!pay) 'record_only': true,
    }),
    success: pay ? '$done ${i['name']}' : 'Đã ghi nhận ${i['name']}',
  );
}

/// Khoản chi / thu có chi tiết của tháng: KH = tổng hạng mục (hoặc dự kiến), TT = các giao dịch;
/// tích "Đã thanh toán" / "Đã nhận" như khoản cố định.
class _GroupSection extends StatelessWidget {
  const _GroupSection(this.groups, {required this.planned, required this.kind});

  final List groups;
  final double planned;
  final String kind;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return PlanSection(
      title: 'Khoản ${groupWord(kind)} có chi tiết',
      icon: Icons.folder_open_rounded,
      color: kind == 'income' ? AppColors.income : groupColor,
      planned: planned,
      actual: groups.fold<double>(0, (a, g) => a + toNum(g['actual_amount'])),
      empty: 'Chưa có khoản ${groupWord(kind)} có chi tiết trong tháng.',
      footer: TextButton.icon(
        icon: const Icon(Icons.add_rounded, size: 18),
        label: Text('Thêm khoản ${groupWord(kind)} có chi tiết'),
        onPressed: () => showGroupForm(context, kind: kind),
      ),
      children: [
        for (final g in groups)
          InkWell(
            onTap: () =>
                Navigator.push(context, MaterialPageRoute(builder: (_) => ExpenseGroupDetailScreen(id: g['id']))),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 16, 6),
              child: Row(
                children: [
                  GroupPaidCheck(g, compact: true),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        NameWithAssignee(
                          g['name'] ?? '',
                          assigneeId: g['assignee_id'],
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                        ),
                        planMeta(context, [
                          if (List.from(g['details'] ?? []).isNotEmpty)
                            ('${List.from(g['details']).length} hạng mục', null),
                          ('${g['items_count']} giao dịch', null),
                          if (toNum(g['pending_amount']) > 0)
                            (
                              '${kind == 'income' ? 'Chưa nhận' : 'Chưa thanh toán'} ${moneyShort(g['pending_amount'])}',
                              AppColors.warning,
                            ),
                        ]),
                      ],
                    ),
                  ),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: money(g['actual_amount'], symbol: false),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        TextSpan(
                          text: ' / ${money(g['planned_amount'] ?? 0, symbol: false)}',
                          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                    style: const TextStyle(fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Thẻ / Vay: kế hoạch tự tính.
///  - Thẻ: chi tiêu thực tế của kỳ sao kê đến hạn thanh toán trong tháng.
///  - Vay: gốc + lãi các kỳ đến hạn trong tháng theo lịch trả nợ.
/// Tích "Đã thanh toán" ghi thanh toán thật và trừ vào Còn lại.
class _ObligationTab extends StatelessWidget {
  const _ObligationTab(this.kind);

  final String kind; // card | loan

  bool get _card => kind == 'card';

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final color = _card ? const Color(0xFFF59E0B) : const Color(0xFFEF4444);
    // Lọc thành viên: thẻ do người đó tạo / khoản vay giao cho người đó.
    final filter = context.select<AppState, int?>((s) => s.memberFilter);
    return AsyncView(
      key: ValueKey(filter),
      load: () => s.api.get(
        s.api.f(_card ? 'plan/cards' : 'plan/loans'),
        query: {'year': s.year, 'month': s.monthNo, 'member_id': ?filter},
      ),
      builder: (context, data, reload) {
        final all = List.from(data['items']);
        // Vay: kỳ theo lịch trả nợ + kế hoạch trả vay thêm (khoản lẻ của tháng, có plan_item_id).
        final items = all.where((i) => i['plan_item_id'] == null).toList();
        final planItems = all.where((i) => i['plan_item_id'] != null).toList();
        final paidItems = items.where((i) => i['paid'] == true);
        final extra = data['extra'];
        final extraItems = List.from(extra['items']);
        final planned = toNum(data['planned_total']);
        // Thẻ: thực tế = số đã trả (thẻ không có khoản cố định: số sao kê); vay: thực tế = số đã trả.
        final actual = _card ? toNum(data['actual_total']) : toNum(data['paid_total']) + toNum(extra['total']);
        return ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 120),
          children: [
            PlanSummary(
              planned: planned,
              actual: actual,
              color: color,
              mode: 'pay',
              hint: _card
                  ? 'Kế hoạch = tổng các khoản cố định trả bằng thẻ của tháng (chi tiêu thẻ, trả góp, kế hoạch thẻ ở nút +); '
                        'thẻ không có khoản cố định thì lấy chi tiêu của kỳ sao kê đến hạn. '
                        'Tích khoản đó ở màn Thu chi: tự động trả thẻ từ ví tiền mặt và tự tích ở đây.'
                  : 'Kế hoạch = gốc + lãi các kỳ đến hạn trong tháng theo lịch trả nợ + kế hoạch trả vay thêm. '
                        'Tích "Đã thanh toán" ghi trả kỳ vay (lãi, phí tính vào Chi); kế hoạch trả vay thêm ghi một khoản Chi. '
                        'Menu ⋮ của từng kỳ: lập kế hoạch trả trước thêm (xem lịch dự kiến trước khi áp dụng) hoặc xem lịch trả.',
            ),
            if (!_card && List.from(data['balances'] ?? []).isNotEmpty)
              PlanSection(
                title: 'Tình trạng khoản vay',
                icon: Icons.account_balance_wallet_rounded,
                color: color,
                actions: [
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Text(
                      money(data['balance_total'], symbol: false),
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                  ),
                ],
                children: [
                  for (final b in List.from(data['balances']))
                    PlanLine(
                      b['name'] ?? '',
                      money(b['principal'], symbol: false),
                      hint: [
                        'Gốc còn lại cuối tháng',
                        'Lãi ${_rate(b['rate'])}%/năm · ${b['interest_type'] == 'floating' ? 'Thả nổi' : 'Cố định'}',
                        if ((b['rate_note'] ?? '').toString().isNotEmpty) b['rate_note'],
                      ].join(' · '),
                      onTap: s.isMember ? null : () => _editRate(context, b),
                    ),
                ],
              ),
            PlanSection(
              title: _card ? 'Thanh toán thẻ' : 'Trả vay',
              icon: _card ? Icons.credit_card_rounded : Icons.account_balance_rounded,
              color: color,
              badge: items.isEmpty ? null : '${paidItems.length}/${items.length}',
              actual: items.isEmpty
                  ? null
                  : (_card
                        ? actual
                        : paidItems.fold<double>(0, (a, i) => a + toNum(i['payment']?['amount'] ?? i['amount']))),
              planned: items.isEmpty
                  ? null
                  : (_card ? planned : items.fold<double>(0, (a, i) => a + toNum(i['amount']))),
              actions: [
                if (_card) ...[
                  IconButton(
                    tooltip: 'Thêm kế hoạch thẻ hàng tháng',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.add_rounded, size: 22),
                    onPressed: () => showRecurringForm(context, kind: 'card'),
                  ),
                  IconButton(
                    tooltip: 'Quản lý kế hoạch thẻ cố định',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.settings_rounded, size: 20),
                    onPressed: () =>
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const RecurringScreen(kind: 'card'))),
                  ),
                ],
              ],
              empty: _card
                  ? 'Không có kỳ thẻ nào đến hạn thanh toán trong tháng.'
                  : 'Không có kỳ vay nào đến hạn trong tháng.',
              footer: _card
                  ? null
                  : TextButton.icon(
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Thêm trả trước'),
                      onPressed: () => _addPrepay(context, items),
                    ),
              children: [for (final i in items) _item(context, i)],
            ),
            if (!_card) _LoanPlanItems(planItems, color: color),
            if (extraItems.isNotEmpty)
              PlanSection(
                title: _card ? 'Thanh toán thẻ thêm' : 'Trả vay thêm',
                icon: Icons.add_circle_outline_rounded,
                color: color,
                actual: extra['total'],
                planned: 0,
                children: [for (final e in extraItems) extraRow(context, e)],
              ),
          ],
        );
      },
    );
  }

  /// Sửa lãi suất đang áp dụng của khoản vay ngay tại tháng đang xem: chỉ tháng này hoặc cả các tháng tới.
  /// Lưu xong máy chủ tính lại lịch trả nợ (giữ ngày đáo hạn) và áp dụng ngay.
  Future<void> _editRate(BuildContext context, dynamic b) async {
    final s = context.read<AppState>();
    final rate = TextEditingController(text: _rate(b['rate']));
    final note = TextEditingController(text: b['rate_note'] ?? '');
    var type = (b['interest_type'] ?? 'fixed') as String;
    var scope = 'forward';
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AppDialog(
          title: Text('Lãi suất · ${b['name']}'),
          content: Form(
            key: key,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: rate,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Lãi suất',
                      suffixText: '%/năm',
                      prefixIcon: Icon(Icons.percent_rounded),
                    ),
                    validator: (v) {
                      final n = double.tryParse((v ?? '').trim().replaceAll(',', '.'));
                      return n == null || n < 0 || n > 100 ? 'Nhập lãi suất 0 – 100' : null;
                    },
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'fixed', label: Text('Cố định')),
                      ButtonSegment(value: 'floating', label: Text('Thả nổi')),
                    ],
                    selected: {type},
                    showSelectedIcon: false,
                    onSelectionChanged: (v) => set(() => type = v.first),
                  ),
                  TextFormField(
                    controller: note,
                    decoration: const InputDecoration(
                      labelText: 'Ghi chú (vd ưu đãi 12 tháng)',
                      prefixIcon: Icon(Icons.notes_rounded),
                    ),
                  ),
                  const SizedBox(height: 8),
                  RadioGroup<String>(
                    groupValue: scope,
                    onChanged: (v) => set(() => scope = v!),
                    child: Column(
                      children: [
                        RadioListTile(
                          contentPadding: EdgeInsets.zero,
                          value: 'forward',
                          title: Text('Áp dụng từ tháng ${s.monthNo}/${s.year} cho các tháng tới'),
                        ),
                        RadioListTile(
                          contentPadding: EdgeInsets.zero,
                          value: 'month',
                          title: Text('Chỉ tháng ${s.monthNo}/${s.year}'),
                          subtitle: const Text('Tháng sau trở lại lãi suất cũ'),
                        ),
                      ],
                    ),
                  ),
                  const InfoNote(
                    'Lịch trả nợ được tính lại theo lãi suất mới (giữ ngày đáo hạn) và áp dụng ngay. '
                    'Kỳ đã thanh toán giữ nguyên; kế hoạch trả trước ở kỳ chưa trả sẽ bị bỏ.',
                  ),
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
    if (ok != true || !context.mounted) return;
    await runAction(
      context,
      () => s.api.post(s.api.f('plan/loans/${b['liability_id']}/rate'), {
        'year': s.year,
        'month': s.monthNo,
        'annual_rate': double.parse(rate.text.trim().replaceAll(',', '.')),
        'interest_type': type,
        'note': note.text.trim().isEmpty ? null : note.text.trim(),
        'scope': scope,
      }),
      success: 'Đã cập nhật lãi suất ${b['name']}',
    );
  }

  /// Lãi suất dạng 8,5 (bỏ số 0 thừa).
  static String _rate(dynamic v) {
    final t = toNum(v).toStringAsFixed(2).replaceAll(RegExp(r'\.?0+$'), '');
    return t.replaceAll('.', ',');
  }

  /// Một mục con của kế hoạch thẻ: tên (+ trạng thái, chi tiết ghi chú) và số tiền.
  Widget _planLine(BuildContext context, dynamic l) {
    final cs = Theme.of(context).colorScheme;
    final type = l['type'];
    final details = List.from(l['details'] ?? []);
    final (icon, tag, tagColor) = switch (type) {
      'expense' => (
        Icons.event_repeat_rounded,
        l['entered'] == true ? 'đã trả' : 'chưa trả',
        l['entered'] == true ? AppColors.income : AppColors.warning,
      ),
      'card' => (Icons.credit_card_rounded, 'KH thẻ', cs.primary),
      _ => (Icons.shopping_bag_outlined, null, null),
    };
    final sub = TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 14, color: cs.onSurfaceVariant),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: l['name'] ?? ''),
                      if (tag != null)
                        TextSpan(
                          text: ' · $tag',
                          style: TextStyle(color: tagColor, fontWeight: FontWeight.w600),
                        ),
                    ],
                  ),
                  style: const TextStyle(fontSize: 12.5),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (details.isNotEmpty)
                  Text(
                    details.map((d) => '${d['name']} ${moneyShort(d['amount'])}').join(' · '),
                    style: sub,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(money(l['amount'], symbol: false), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _item(BuildContext context, dynamic i) {
    final cs = Theme.of(context).colorScheme;
    final paid = i['paid'] == true;
    final noCycle = i['no_cycle'] == true; // thẻ có kế hoạch nhưng tháng này không có kỳ thanh toán
    final outside = i['paid_outside'] == true || noCycle;
    final overdue = !paid && !noCycle && DateTime.parse(i['due_date']).isBefore(DateUtils.dateOnly(DateTime.now()));
    // Thẻ: mục con của kế hoạch (chi cố định trả bằng thẻ như chi tiêu thẻ, trả góp; kế hoạch thẻ cố định).
    final lines = _card ? List.from(i['plan_lines'] ?? []) : const [];
    return InkWell(
      onTap: outside ? null : () => _toggle(context, i),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
        child: Row(
          children: [
            PlanCheck(done: paid, overdue: overdue, onTap: outside ? null : () => _toggle(context, i)),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _card ? i['name'] : '${i['name']} · kỳ ${i['period_no']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  const SizedBox(height: 2),
                  planMeta(context, [
                    if (noCycle)
                      ('Không có kỳ thanh toán trong tháng', null)
                    else
                      (
                        overdue ? 'Quá hạn ${dateVn(i['due_date'])}' : 'Hạn ${dateVn(i['due_date'])}',
                        overdue ? AppColors.expense : null,
                      ),
                    if (_card && !noCycle)
                      (
                        'Kỳ ${dateVn(i['period_start']).substring(0, 5)}–${dateVn(i['statement_date']).substring(0, 5)}'
                            '${i['estimated'] == true ? ' (tạm tính)' : ''}',
                        null,
                      ),
                    if (!_card)
                      (
                        'Gốc ${moneyShort(toNum(i['principal']) - toNum(i['prepay_principal']))}'
                            ' · Lãi ${moneyShort(i['interest'])}'
                            '${toNum(i['fee']) - toNum(i['prepay_fee']) > 0 ? ' · Phí ${moneyShort(toNum(i['fee']) - toNum(i['prepay_fee']))}' : ''}',
                        null,
                      ),
                    if (!_card && toNum(i['prepay_principal']) > 0)
                      (
                        '+ Trả trước ${moneyShort(i['prepay_principal'])}'
                            '${toNum(i['prepay_fee']) > 0 ? ' (phí ${moneyShort(i['prepay_fee'])})' : ''}',
                        AppColors.income,
                      ),
                    if (i['settled'] == true)
                      (_card ? 'Đã thanh toán' : 'Đã tích hết, không còn nợ trong tháng', AppColors.income)
                    else if (i['paid_outside'] == true)
                      ('Đã trả ngoài kế hoạch', AppColors.income),
                    if (_card && toNum(i['other_spent']) > 0)
                      ('Quẹt ngoài kế hoạch ${moneyShort(i['other_spent'])}', null),
                    if (_card && !paid && toNum(i['left']) > 0)
                      ('Còn phải trả ${moneyShort(i['left'])}', AppColors.warning),
                    if (_card && paid && i['payment'] != null)
                      ('Đã trả ${moneyShort(i['payment']['amount'])}', AppColors.income),
                  ]),
                  if (lines.any((l) => l['type'] != 'spent'))
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Column(children: [for (final l in lines) _planLine(context, l)]),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (_card)
              // Thẻ: Thực tế (đã trả) / Kế hoạch.
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: money(i['actual'], symbol: false),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: toNum(i['actual']) > toNum(i['planned']) + 0.5 ? AppColors.expense : null,
                      ),
                    ),
                    TextSpan(
                      text: ' / ${money(i['planned'], symbol: false)}',
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
                style: const TextStyle(fontSize: 13),
              )
            else
              Text(
                money(i['payment']?['amount'] ?? i['amount'], symbol: false),
                style: TextStyle(fontWeight: FontWeight.w800, color: paid ? AppColors.income : null),
              ),
            if (!_card)
              PopupMenuButton<String>(
                tooltip: 'Thêm',
                icon: const Icon(Icons.more_vert_rounded, size: 20),
                padding: EdgeInsets.zero,
                onSelected: (v) => switch (v) {
                  'prepay' => _planPrepay(context, i),
                  'cancel_prepay' => _cancelPrepay(context, i),
                  _ => _schedule(context, i),
                },
                itemBuilder: (_) => [
                  if (!paid && toNum(i['prepay_principal']) == 0)
                    const PopupMenuItem(
                      value: 'prepay',
                      child: ListTile(leading: Icon(Icons.fast_forward_rounded), title: Text('Trả trước thêm kỳ này')),
                    ),
                  if (!paid && toNum(i['prepay_principal']) > 0)
                    const PopupMenuItem(
                      value: 'cancel_prepay',
                      child: ListTile(leading: Icon(Icons.undo_rounded), title: Text('Hủy kế hoạch trả trước')),
                    ),
                  const PopupMenuItem(
                    value: 'schedule',
                    child: ListTile(leading: Icon(Icons.calendar_month_rounded), title: Text('Xem lịch trả dự kiến')),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  /// Kế hoạch trả trước ở kỳ này: trả thêm gốc cùng gốc + lãi của tháng → xem trước lịch mới rồi áp dụng.
  Future<void> _planPrepay(BuildContext context, dynamic i) async {
    final s = context.read<AppState>();
    final extra = TextEditingController();
    final fee = TextEditingController();
    var mode = 'reduce_payment';
    final key = GlobalKey<FormState>();
    final closing = toNum(i['closing_principal']);
    // Người dùng đã chọn không trả hết gốc → số trả thêm phải nhỏ hơn gốc còn lại.
    var partialOnly = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AppDialog(
          icon: const Icon(Icons.fast_forward_rounded),
          title: Text('Trả trước thêm · ${i['name']}'),
          content: SingleChildScrollView(
            child: Form(
              key: key,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  KV('Kỳ ${i['period_no']} · hạn ${dateVn(i['due_date'])}', money(i['amount'])),
                  KV('Gốc + lãi của tháng', '${moneyShort(i['principal'])} + ${moneyShort(i['interest'])}'),
                  KV('Dư nợ sau kỳ', money(i['closing_principal'])),
                  Row(
                    children: [
                      Expanded(
                        child: MoneyField(
                          controller: extra,
                          label: 'Số gốc trả thêm',
                          icon: Icons.fast_forward_rounded,
                          validate: (v) => partialOnly && v != null && v >= closing - 0.5
                              ? 'Nhập số nhỏ hơn gốc còn lại (${money(closing)})'
                              : null,
                        ),
                      ),
                      TextButton(
                        onPressed: () => set(() {
                          partialOnly = false;
                          extra.text = moneyInput(closing);
                        }),
                        child: const Text('Tất toán'),
                      ),
                    ],
                  ),
                  MoneyField(
                    controller: fee,
                    label: 'Phí trả trước hạn',
                    required: false,
                    helper: 'Để trống để tính theo tỷ lệ phí đã cấu hình ở khoản vay',
                  ),
                  const SizedBox(height: 8),
                  Text('Sau khi trả trước', style: Theme.of(c).textTheme.labelLarge),
                  RadioGroup<String>(
                    groupValue: mode,
                    onChanged: (v) => set(() => mode = v!),
                    child: const Column(
                      children: [
                        RadioListTile(
                          value: 'reduce_payment',
                          title: Text('Giảm số tiền trả hàng tháng'),
                          subtitle: Text('Giữ nguyên ngày đáo hạn'),
                        ),
                        RadioListTile(
                          value: 'reduce_term',
                          title: Text('Rút ngắn thời hạn vay'),
                          subtitle: Text('Giữ mức trả hàng tháng'),
                        ),
                      ],
                    ),
                  ),
                  const InfoNote(
                    'Kỳ này sẽ trả: gốc + lãi của tháng + gốc trả thêm (+ phí). Xem trước lịch mới rồi áp dụng; '
                    'tiền chỉ bị trừ khi tích "Đã thanh toán" ở kế hoạch.',
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
            FilledButton(
              onPressed: () async {
                if (!key.currentState!.validate()) return;
                final v = parseMoney(extra.text) ?? 0;
                if (v >= closing - 0.5) {
                  // Trả thêm ≥ gốc còn lại: hỏi có trả hết gốc (tất toán) không.
                  final settle = await confirm(
                    c,
                    'Trả hết gốc còn lại?',
                    'Số trả thêm ${money(v)} ≥ gốc còn lại sau kỳ ${money(closing)}. '
                        'Đồng ý: trả ${money(closing)} và tất toán "${i['name']}" ở kỳ này — '
                        'các tháng sau không còn kế hoạch trả khoản vay này. '
                        'Không: nhập số nhỏ hơn gốc còn lại.',
                    ok: 'Tất toán',
                  );
                  if (!c.mounted) return;
                  if (!settle) {
                    set(() => partialOnly = true);
                    key.currentState!.validate();
                    return;
                  }
                  extra.text = moneyInput(closing);
                }
                Navigator.pop(c, true);
              },
              child: const Text('Xem lịch trả dự kiến'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    final res = await runAction(
      context,
      () => s.api.post(s.api.f(_path(i, 'prepay-plan')), {
        // Tất toán: gửi đúng gốc còn lại (không làm tròn theo ô nhập).
        'extra_principal': (parseMoney(extra.text) ?? 0) >= closing - 0.5 ? closing : parseMoney(extra.text),
        if (fee.text.isNotEmpty) 'fee_amount': parseMoney(fee.text),
        'mode': mode,
      }),
    );
    if (res != null && context.mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => LoanPreviewScreen(loanId: i['liability_id'], versionId: res['version']['id'], result: res),
        ),
      );
    }
  }

  /// "+ Thêm trả trước": chọn khoản vay → kỳ của tháng này (nếu có), không thì kỳ chưa trả gần nhất.
  Future<void> _addPrepay(BuildContext context, List items) async {
    final s = context.read<AppState>();
    List loans = [];
    try {
      loans = List.from(await s.api.get(s.api.f('loans'))).where((l) => l['status'] == 'active').toList();
    } catch (_) {}
    if (!context.mounted) return;
    dynamic candidate(dynamic l) {
      final here = items.where((i) => i['liability_id'] == l['id'] && i['paid'] != true).toList();
      if (here.isNotEmpty) return here.first;
      final n = l['next_due'];
      if (n == null) return null;
      return {
        'liability_id': l['id'],
        'schedule_id': n['id'],
        'version_id': n['schedule_version_id'],
        'name': l['name'],
        'period_no': n['period_no'],
        'due_date': n['due_date'],
        'principal': n['planned_principal'],
        'interest': n['planned_interest'],
        'fee': n['planned_fee'],
        'amount': n['planned_total'],
        'prepay_principal': n['prepay_principal'] ?? 0,
        'prepay_fee': n['prepay_fee'] ?? 0,
        'closing_principal': n['closing_principal'],
      };
    }

    final options = [for (final l in loans) ?candidate(l)];
    if (options.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Không có khoản vay nào còn kỳ chưa trả.')));
      return;
    }
    final picked = options.length == 1
        ? options.first
        : await showModalBottomSheet<dynamic>(
            context: context,
            builder: (c) => SafeArea(
              child: ListView(
                shrinkWrap: true,
                children: [
                  const ListTile(
                    title: Text('Trả trước cho khoản vay', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  for (final o in options)
                    ListTile(
                      leading: const Icon(Icons.account_balance_rounded),
                      title: Text(o['name']),
                      subtitle: Text(
                        'Kỳ ${o['period_no']} · hạn ${dateVn(o['due_date'])}'
                        '${toNum(o['prepay_principal']) > 0 ? ' · đã có trả trước ${moneyShort(o['prepay_principal'])}' : ''}',
                      ),
                      trailing: Text(money(o['amount'], symbol: false)),
                      onTap: () => Navigator.pop(c, o),
                    ),
                ],
              ),
            ),
          );
    if (picked == null || !context.mounted) return;
    if (toNum(picked['prepay_principal']) > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Kỳ này đã có kế hoạch trả trước. Hủy kế hoạch cũ (menu ⋮) rồi lập lại.')),
      );
      return;
    }
    await _planPrepay(context, picked);
  }

  Future<void> _cancelPrepay(BuildContext context, dynamic i) async {
    final s = context.read<AppState>();
    final ok = await confirm(
      context,
      'Hủy kế hoạch trả trước?',
      'Kỳ ${i['period_no']} và các kỳ sau của "${i['name']}" trở lại như lịch trước khi lập kế hoạch.',
      ok: 'Hủy kế hoạch',
    );
    if (!ok || !context.mounted) return;
    await runAction(
      context,
      () => s.api.post(s.api.f(_path(i, 'prepay-plan/cancel'))),
      success: 'Đã hủy kế hoạch trả trước',
    );
  }

  void _schedule(BuildContext context, dynamic i) => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => LoanPreviewScreen(loanId: i['liability_id'], versionId: i['version_id']),
    ),
  );

  String _path(dynamic i, String action) => _card
      ? 'plan/cards/${i['credit_card_id']}/$action'
      : 'plan/loans/${i['liability_id']}/schedules/${i['schedule_id']}/$action';

  Future<void> _toggle(BuildContext context, dynamic i) async {
    final s = context.read<AppState>();
    final period = {'year': s.year, 'month': s.monthNo};
    if (i['paid'] == true) {
      final ok = await confirm(
        context,
        'Bỏ đánh dấu đã thanh toán?',
        'Khoản ${_card ? 'thanh toán thẻ' : 'trả vay'} "${i['name']}" sẽ bị hủy, tài khoản và Còn lại được hoàn lại.',
        ok: 'Bỏ đánh dấu',
      );
      if (!ok || !context.mounted) return;
      await runAction(context, () => s.api.post(s.api.f(_path(i, 'unpay')), period));
      return;
    }
    List accounts = [];
    try {
      accounts = List.from(await s.api.get(s.api.f('accounts')));
    } catch (_) {}
    if (!context.mounted) return;
    int? accountId = accounts.isNotEmpty ? accounts.first['id'] : null;
    final amount = TextEditingController(text: moneyInput(i['amount']));
    var date = DateTime.parse(i['due_date']);
    final now = DateUtils.dateOnly(DateTime.now());
    if (date.isAfter(now)) date = now;
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AppDialog(
          icon: Icon(kindIcon(kind)),
          title: Text('Đã thanh toán ${i['name']}?'),
          content: Form(
            key: key,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!_card)
                    KV(
                      'Gốc + lãi',
                      '${money(i['principal'])} + ${money(toNum(i['interest']) + toNum(i['fee']))}',
                      icon: Icons.pie_chart_rounded,
                    ),
                  MoneyField(controller: amount, label: 'Số tiền thanh toán', icon: Icons.payments_rounded),
                  DateField(label: 'Ngày thanh toán', value: date, onChanged: (d) => set(() => date = d)),
                  DropdownButtonFormField<int>(
                    initialValue: accountId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Trả từ tài khoản',
                      prefixIcon: Icon(Icons.account_balance_wallet_rounded),
                    ),
                    items: [for (final a in accounts) DropdownMenuItem(value: a['id'] as int, child: Text(a['name']))],
                    onChanged: (v) => set(() => accountId = v),
                    validator: (v) => v == null ? 'Chọn tài khoản' : null,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
            FilledButton(
              onPressed: () => key.currentState!.validate() ? Navigator.pop(c, true) : null,
              child: const Text('Đã thanh toán'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    await runAction(
      context,
      () => s.api.post(s.api.f(_path(i, 'pay')), {
        ...period,
        'amount': parseMoney(amount.text),
        'transaction_date': dateIso(date),
        'financial_account_id': accountId,
      }),
      success: 'Đã thanh toán ${i['name']}',
    );
  }
}

/// Kế hoạch trả vay thêm của tháng (khoản lẻ ngoài lịch trả nợ): như các khoản khác, có ô "Đã thanh toán";
/// tích → ghi khoản chi "Trả nợ vay" (trừ tài khoản, Còn lại), bỏ tích → hủy khoản chi đó.
class _LoanPlanItems extends StatelessWidget {
  const _LoanPlanItems(this.items, {required this.color});

  final List items;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final paid = items.where((i) => i['paid'] == true);
    return PlanSection(
      title: 'Kế hoạch trả vay thêm',
      icon: Icons.playlist_add_rounded,
      color: color,
      badge: items.isEmpty ? null : '${paid.length}/${items.length}',
      actual: items.isEmpty ? null : paid.fold<double>(0, (a, i) => a + toNum(i['payment']?['amount'] ?? i['amount'])),
      planned: items.isEmpty ? null : items.fold<double>(0, (a, i) => a + toNum(i['amount'])),
      actions: [
        IconButton(
          tooltip: 'Thêm kế hoạch trả vay',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.add_rounded, size: 22),
          onPressed: () => _edit(context, null),
        ),
      ],
      empty: 'Chưa có. Bấm + để thêm khoản trả vay ngoài lịch (vd trả nợ người quen).',
      children: [for (final i in items) _row(context, i)],
    );
  }

  Widget _row(BuildContext context, dynamic i) {
    final paid = i['paid'] == true;
    final view = {...Map.from(i), 'id': i['plan_item_id'], 'record': i['payment']};
    return InkWell(
      onTap: () => _edit(context, i),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
        child: Row(
          children: [
            PlanCheck(
              done: paid,
              onTap: () => togglePlanRecord(context, view, kind: 'loan'),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    i['name'] ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  const SizedBox(height: 2),
                  planMeta(context, [
                    if (i['liability'] != null) (i['liability']['name'], null),
                    if ((i['note'] ?? '').toString().isNotEmpty) (i['note'], null),
                    ...recordMeta(view),
                  ]),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              money(i['payment']?['amount'] ?? i['amount'], symbol: false),
              style: TextStyle(fontWeight: FontWeight.w800, color: paid ? AppColors.income : null),
            ),
          ],
        ),
      ),
    );
  }

  /// Thêm / sửa / xóa kế hoạch trả vay thêm (tên, số tiền, khoản vay liên quan, ghi chú).
  Future<void> _edit(BuildContext context, dynamic i) async {
    final s = context.read<AppState>();
    List loans = [];
    try {
      loans = List.from(await s.api.get(s.api.f('loans'))).where((l) => l['status'] != 'settled').toList();
    } catch (_) {}
    if (!context.mounted) return;
    final paid = i?['paid'] == true;
    final name = TextEditingController(text: i?['name'] ?? '');
    final amount = TextEditingController(text: i == null ? '' : moneyInput(i['amount']));
    final note = TextEditingController(text: i?['note'] ?? '');
    int? loanId = i?['liability_id'];
    if (loanId != null && !loans.any((l) => l['id'] == loanId)) {
      loans = [
        ...loans,
        if (i['liability'] != null) {'id': loanId, 'name': i['liability']['name']},
      ];
    }
    final key = GlobalKey<FormState>();
    final res = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AppDialog(
          icon: const Icon(Icons.account_balance_rounded),
          title: Text(i == null ? 'Thêm kế hoạch trả vay' : 'Sửa kế hoạch trả vay'),
          content: SingleChildScrollView(
            child: Form(
              key: key,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: name,
                    decoration: const InputDecoration(labelText: 'Tên khoản', prefixIcon: Icon(Icons.label_rounded)),
                    validator: (v) => (v ?? '').trim().isEmpty ? 'Nhập tên' : null,
                  ),
                  IgnorePointer(
                    ignoring: paid,
                    child: MoneyField(controller: amount, label: 'Số tiền dự kiến trả'),
                  ),
                  DropdownButtonFormField<int?>(
                    initialValue: loanId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Khoản vay (không bắt buộc)',
                      prefixIcon: Icon(Icons.account_balance_rounded),
                    ),
                    items: [
                      const DropdownMenuItem<int?>(value: null, child: Text('— Không chọn —')),
                      for (final l in loans) DropdownMenuItem<int?>(value: l['id'] as int, child: Text(l['name'])),
                    ],
                    onChanged: (v) => set(() => loanId = v),
                  ),
                  TextFormField(
                    controller: note,
                    decoration: const InputDecoration(labelText: 'Ghi chú', prefixIcon: Icon(Icons.notes_rounded)),
                  ),
                  const SizedBox(height: 8),
                  InfoNote(
                    paid ? 'Đã thanh toán: bỏ tích trước khi sửa số tiền.' : 'Cộng vào kế hoạch Vay và trừ Còn lại kế hoạch. Tích "Đã thanh toán" để ghi khoản chi vào Giao dịch.',
                  ),
                ],
              ),
            ),
          ),
          actions: [
            if (i != null)
              TextButton(
                style: TextButton.styleFrom(foregroundColor: AppColors.expense),
                onPressed: () => Navigator.pop(c, 'delete'),
                child: const Text('Xóa'),
              ),
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
            FilledButton(
              onPressed: () => key.currentState!.validate() ? Navigator.pop(c, 'save') : null,
              child: const Text('Lưu'),
            ),
          ],
        ),
      ),
    );
    if (res == null || !context.mounted) return;
    if (res == 'delete') {
      if (paid) {
        final ok = await confirm(
          context,
          'Xóa khoản đã thanh toán?',
          'Khoản chi đã ghi cho "${i['name']}" sẽ bị hủy, tài khoản và Còn lại được hoàn lại.',
          ok: 'Xóa',
        );
        if (!ok || !context.mounted) return;
      }
      await runAction(context, () => s.api.delete(s.api.f('plan-items/${i['plan_item_id']}')), success: 'Đã xóa');
      return;
    }
    final body = {
      'name': name.text.trim(),
      'amount': parseMoney(amount.text) ?? 0,
      'liability_id': loanId,
      'note': note.text.trim().isEmpty ? null : note.text.trim(),
    };
    await runAction(
      context,
      () => i == null
          ? s.api.post(s.api.f('plan-items'), {...body, 'kind': 'loan', 'year': s.year, 'month': s.monthNo})
          : s.api.put(s.api.f('plan-items/${i['plan_item_id']}'), body),
      success: 'Đã lưu kế hoạch trả vay',
    );
  }
}

/// Tích lũy: phía trên là khoản cố định hàng tháng (tích ✓ ghi giao dịch thật),
/// phía dưới là các khoản thực hiện thêm trong tháng.
/// Tích lũy: thẻ tổng + kế hoạch tích lũy thêm (±) + gửi tích lũy cố định + gửi thêm ngoài kế hoạch.
class _SavingTab extends StatelessWidget {
  const _SavingTab();

  static const _color = Color(0xFF8B5CF6);

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    // Lọc thành viên: tài sản, khoản gửi cố định và kế hoạch tích lũy giao cho người đó.
    final filter = context.select<AppState, int?>((s) => s.memberFilter);
    return AsyncView(
      key: ValueKey(filter),
      load: () {
        final q = {'year': s.year, 'month': s.monthNo};
        return Future.wait([
          s.api.get(s.api.f('recurring-expenses'), query: {...q, 'kind': 'saving'}),
          s.api.get(s.api.f('accumulation'), query: {...q, 'member_id': ?filter}),
          s.api.get(s.api.f('plan-items'), query: {...q, 'kind': 'saving'}),
        ]);
      },
      builder: (context, all, reload) {
        var data = all[0];
        var planItems = all[2];
        if (filter != null) {
          bool mine(dynamic r) => r['assignee_id'] == filter;
          final rs = List.from(data['items']).where(mine).toList();
          final paid = rs.where((r) => r['paid'] == true);
          data = {
            ...Map.from(data),
            'items': rs,
            'planned_total': rs.where((r) => r['is_skipped'] != true).fold<double>(0, (a, r) => a + toNum(r['amount'])),
            'paid_total': paid.fold<double>(0, (a, r) => a + toNum(r['confirmed_amount'])),
            'paid_count': paid.length,
            // Gửi thêm lẻ không gắn thành viên → ẩn khi lọc.
            'extra': null,
          };
          final pis = List.from(planItems['items'] ?? []).where(mine).toList();
          planItems = {
            ...Map.from(planItems),
            'items': pis,
            'total': pis.fold<double>(0, (a, i) => a + toNum(i['amount'])),
          };
        }
        final extra = data['extra'] ?? {'items': [], 'total': 0};
        final items = List.from(extra['items']);
        return ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 120),
          children: [
            _AccumulationCard(all[1], color: _color),
            _AccumulationBreakdown(acc: all[1], color: _color),
            _SavingPlanItems(planItems, acc: all[1], color: _color),
            RecurringChecklist(data),
            if (items.isNotEmpty)
              PlanSection(
                title: 'Gửi tích lũy thêm',
                icon: Icons.add_circle_outline_rounded,
                color: _color,
                actual: extra['total'],
                planned: 0,
                children: [for (final e in items) extraRow(context, e)],
              ),
          ],
        );
      },
    );
  }
}

/// Nhãn số đầu kỳ của kế hoạch tích lũy: tháng hiện tại = thực tế hiện tại (kế hoạch chỉ còn phần chưa gửi).
String openingLabel(dynamic acc) => switch (acc['opening_source']) {
  'actual_now' => 'Thực tế hiện tại',
  'actual' => 'Thực tế tháng trước',
  _ => 'Kế hoạch tháng trước',
};

/// Tổng kế hoạch tích lũy tách theo từng khoản (tài sản), số liệu tính sẵn ở server (accumulation.items).
class _AccumulationBreakdown extends StatelessWidget {
  const _AccumulationBreakdown({required this.acc, required this.color});

  final dynamic acc;
  final Color color;

  @override
  Widget build(BuildContext context) {
    // Mỗi khoản (theo tài sản): tháng hiện tại = thực tế tháng trước + kế hoạch tháng này;
    // tháng sau = kế hoạch lũy kế tháng trước + kế hoạch tháng này.
    final rows = List.from(acc['items'] ?? []);
    final from = openingLabel(acc);
    String m(dynamic v) => money(v, symbol: false);
    return PlanSection(
      title: 'Tổng kế hoạch tích lũy',
      icon: Icons.stacked_line_chart_rounded,
      color: color,
      empty: 'Chưa có khoản tích lũy.',
      children: [
        for (final r in rows)
          PlanLine(
            r['name'],
            m(r['value']),
            hint: toNum(r['add']) == 0
                ? null
                : '$from ${m(r['opening'])} '
                      '${_SavingPlanItems._signed(r['add'])}',
          ),
        if (rows.isNotEmpty)
          PlanLine('Tổng kế hoạch tích lũy đến hiện tại', m(acc['planned']), bold: true, color: color),
      ],
    );
  }
}

/// Kế hoạch tích lũy lẻ của tháng: + gửi thêm / − rút, giảm. Cộng vào kế hoạch Tích lũy và trừ vào Còn lại kế hoạch.
class _SavingPlanItems extends StatelessWidget {
  const _SavingPlanItems(this.data, {required this.acc, required this.color});

  final dynamic data;
  final dynamic acc;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final items = List.from(data['items']);
    return PlanSection(
      title: 'Kế hoạch tích lũy thêm',
      icon: Icons.playlist_add_rounded,
      color: color,
      badge: items.isEmpty ? null : '${items.where((i) => i['paid'] == true).length}/${items.length}',
      actions: [
        IconButton(
          tooltip: 'Thêm kế hoạch tích lũy',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.add_rounded, size: 22),
          onPressed: () => _edit(context, null),
        ),
      ],
      empty: 'Chưa có. Bấm + để thêm kế hoạch gửi thêm hoặc giảm (rút) tích lũy trong tháng.',
      // Lũy kế = tích lũy đầu tháng (thực tế) + gửi cố định ± kế hoạch thêm của tháng.
      footer: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
        child: Column(
          children: [
            PlanLine(openingLabel(acc), money(acc['opening_planned'], symbol: false)),
            // Tháng hiện tại: chỉ phần chưa gửi (đã gửi nằm trong thực tế hiện tại).
            PlanLine(
              acc['opening_source'] == 'actual_now' ? '+ Gửi cố định chưa gửi' : '+ Gửi tích lũy cố định',
              money(acc['saving_fixed_planned'] ?? 0, symbol: false),
            ),
            PlanLine(
              acc['opening_source'] == 'actual_now' ? '± Kế hoạch thêm chưa gửi' : '± Kế hoạch thêm tháng này',
              _signed(acc['saving_items_planned'] ?? data['total']),
            ),
            const Divider(height: 12),
            PlanLine('Tổng lũy kế', money(acc['computed'] ?? acc['planned'], symbol: false), bold: true),
            if (acc['planned_input'] != null)
              PlanLine('Kế hoạch đã sửa tay', money(acc['planned_input'], symbol: false)),
          ],
        ),
      ),
      children: [for (final i in items) _row(context, i)],
    );
  }

  static String _signed(dynamic v) =>
      '${toNum(v) > 0
          ? '+'
          : toNum(v) < 0
          ? '−'
          : ''}${money(toNum(v).abs(), symbol: false)}';

  Widget _row(BuildContext context, dynamic i) {
    final up = toNum(i['amount']) >= 0;
    final paid = i['paid'] == true;
    return InkWell(
      onTap: () => _edit(context, i),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
        child: Row(
          children: [
            // Như các khoản khác: tích "Đã thanh toán" → ghi khoản chi (gửi) / thu (rút) và đổi giá trị tài sản.
            PlanCheck(
              done: paid,
              onTap: () => togglePlanRecord(context, i, kind: 'saving'),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        up ? Icons.trending_up_rounded : Icons.trending_down_rounded,
                        size: 16,
                        color: up ? AppColors.income : AppColors.expense,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          i['name'] ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  planMeta(context, [
                    (up ? 'Gửi thêm' : 'Rút / giảm', null),
                    if (i['asset'] != null) (i['asset']['name'], null) else ('Chưa chọn tài sản', AppColors.warning),
                    if ((i['note'] ?? '').toString().isNotEmpty) (i['note'], null),
                    ...recordMeta(i, income: !up),
                  ]),
                ],
              ),
            ),
            Text(
              _signed(i['amount']),
              style: TextStyle(fontWeight: FontWeight.w800, color: up ? AppColors.income : AppColors.expense),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _edit(BuildContext context, dynamic i) async {
    final s = context.read<AppState>();
    List assets = [];
    try {
      final r = await s.api.get(s.api.f('assets'), query: {'status': 'holding'});
      assets = List.from(r['data'] ?? []);
    } catch (_) {}
    if (!context.mounted) return;
    final name = TextEditingController(text: i?['name'] ?? '');
    final amount = TextEditingController(text: i == null ? '' : moneyInput(toNum(i['amount']).abs()));
    final note = TextEditingController(text: i?['note'] ?? '');
    var up = i == null || toNum(i['amount']) >= 0;
    int? assetId = i?['asset_id'];
    if (assetId != null && !assets.any((a) => a['id'] == assetId)) assetId = null;
    final key = GlobalKey<FormState>();
    final res = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AppDialog(
          icon: const Icon(Icons.diamond_rounded, color: Color(0xFFF59E0B)),
          title: Text(i == null ? 'Thêm kế hoạch tích lũy' : 'Sửa kế hoạch tích lũy'),
          content: SingleChildScrollView(
            child: Form(
              key: key,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: true, icon: Icon(Icons.add_rounded), label: Text('Gửi thêm')),
                      ButtonSegment(value: false, icon: Icon(Icons.remove_rounded), label: Text('Rút / giảm')),
                    ],
                    selected: {up},
                    onSelectionChanged: (v) => set(() => up = v.first),
                  ),
                  TextFormField(
                    controller: name,
                    decoration: const InputDecoration(labelText: 'Tên khoản', prefixIcon: Icon(Icons.label_rounded)),
                    validator: (v) => (v ?? '').trim().isEmpty ? 'Nhập tên' : null,
                  ),
                  Builder(
                    builder: (_) {
                      // Rút / giảm có chọn tài sản: bấm để điền giá trị hiện có của tài sản.
                      final asset = assets.cast<dynamic>().firstWhere((x) => x['id'] == assetId, orElse: () => null);
                      final have = asset == null ? 0.0 : toNum(asset['current_value']).toDouble();
                      return MoneyField(
                        controller: amount,
                        label: up ? 'Số tiền gửi thêm' : 'Số tiền rút / giảm',
                        allowZero: true,
                        quick: [if (!up && have > 0) QuickAmount('Hiện có', have, icon: Icons.diamond_rounded)],
                      );
                    },
                  ),
                  DropdownButtonFormField<int?>(
                    initialValue: assetId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Tài sản (không bắt buộc)',
                      prefixIcon: Icon(Icons.diamond_rounded),
                    ),
                    items: [
                      const DropdownMenuItem<int?>(value: null, child: Text('— Không chọn —')),
                      for (final a in assets) DropdownMenuItem<int?>(value: a['id'] as int, child: Text(a['name'])),
                    ],
                    onChanged: (v) => set(() => assetId = v),
                  ),
                  TextFormField(
                    controller: note,
                    decoration: const InputDecoration(labelText: 'Ghi chú', prefixIcon: Icon(Icons.notes_rounded)),
                  ),
                  const SizedBox(height: 8),
                  InfoNote(
                    '${up ? 'Tăng kế hoạch Tích lũy cuối tháng và giảm Còn lại kế hoạch.' : 'Giảm kế hoạch Tích lũy cuối tháng và tăng Còn lại kế hoạch (tiền rút về).'} '
                    'Tích "Đã thanh toán" để ghi khoản ${up ? 'chi' : 'thu'} vào Giao dịch và '
                    '${up ? 'cộng vào' : 'trừ khỏi'} giá trị tài sản (cần chọn tài sản).',
                  ),
                ],
              ),
            ),
          ),
          actions: [
            if (i != null)
              TextButton(
                style: TextButton.styleFrom(foregroundColor: AppColors.expense),
                onPressed: () => Navigator.pop(c, 'delete'),
                child: const Text('Xóa'),
              ),
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
            FilledButton(
              onPressed: () => key.currentState!.validate() ? Navigator.pop(c, 'save') : null,
              child: const Text('Lưu'),
            ),
          ],
        ),
      ),
    );
    if (res == null || !context.mounted) return;
    if (res == 'delete') {
      if (i['paid'] == true) {
        final ok = await confirm(
          context,
          'Xóa khoản đã thanh toán?',
          'Khoản ${up ? 'chi' : 'thu'} đã ghi và phần ${up ? 'gửi vào' : 'rút từ'} tài sản sẽ được hoàn tác.',
          ok: 'Xóa',
        );
        if (!ok || !context.mounted) return;
      }
      await runAction(context, () => s.api.delete(s.api.f('plan-items/${i['id']}')), success: 'Đã xóa');
      return;
    }
    final body = {
      'name': name.text.trim(),
      'amount': (parseMoney(amount.text) ?? 0) * (up ? 1 : -1),
      'asset_id': assetId,
      'note': note.text.trim().isEmpty ? null : note.text.trim(),
    };
    await runAction(
      context,
      () => i == null
          ? s.api.post(s.api.f('plan-items'), {...body, 'year': s.year, 'month': s.monthNo})
          : s.api.put(s.api.f('plan-items/${i['id']}'), body),
      success: 'Đã lưu kế hoạch tích lũy',
    );
  }
}

/// Thông tin đã ghi của khoản kế hoạch tích lũy / vay đã tích: "Đã chi 05/01 · Vietcombank".
List<(String, Color?)> recordMeta(dynamic i, {bool income = false}) {
  final r = i['record'];
  if (i['paid'] != true || r == null) return const [];
  return [
    (
      '${income ? 'Đã thu' : 'Đã chi'} ${dateVn(r['transaction_date']).substring(0, 5)}'
          '${(r['account'] ?? '').toString().isNotEmpty ? ' · ${r['account']}' : ''}',
      AppColors.income,
    ),
  ];
}

/// Tích / bỏ tích khoản kế hoạch tích lũy / vay thêm:
///  - tích: nhập số tiền, ngày, tài khoản → ghi khoản chi (gửi tích lũy, trả vay) hoặc thu (rút tích lũy)
///    vào Giao dịch; tích lũy còn cộng / trừ giá trị tài sản;
///  - bỏ tích: hủy khoản thu/chi đã ghi (hoàn tài khoản, Còn lại) và hoàn tác phần gửi/rút tài sản.
Future<void> togglePlanRecord(BuildContext context, dynamic i, {required String kind}) async {
  final s = context.read<AppState>();
  final saving = kind == 'saving';
  final income = saving && toNum(i['amount']) < 0; // rút tích lũy về → khoản thu
  final what = income ? 'thu' : 'chi';
  final id = i['id'];
  if (i['paid'] == true) {
    final ok = await confirm(
      context,
      'Bỏ đánh dấu đã thanh toán?',
      'Khoản $what "${i['name']}" đã ghi sẽ bị hủy, tài khoản và Còn lại được hoàn lại'
          '${saving ? '; giá trị tài sản trở lại như trước' : ''}.',
      ok: 'Bỏ đánh dấu',
    );
    if (!ok || !context.mounted) return;
    await runAction(context, () => s.api.post(s.api.f('plan-items/$id/unpay')));
    return;
  }
  if (saving && i['asset_id'] == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Chọn tài sản cho khoản tích lũy này (bấm vào khoản để sửa) trước khi tích.')),
    );
    return;
  }
  List accounts = [];
  try {
    accounts = List.from(await s.api.get(s.api.f('accounts'))).where((a) => a['status'] != 'closed').toList();
  } catch (_) {}
  if (!context.mounted) return;
  int? accountId = accounts.isNotEmpty ? accounts.first['id'] : null;
  final amount = TextEditingController(text: moneyInput(toNum(i['amount']).abs()));
  // Ngày mặc định: hôm nay nếu thuộc tháng đang xem, không thì ngày đầu tháng đó.
  final (start, end) = s.periodRange;
  final today = DateUtils.dateOnly(DateTime.now());
  var date = today.isBefore(start) || today.isAfter(end) ? start : today;
  final key = GlobalKey<FormState>();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AppDialog(
        icon: Icon(saving ? Icons.diamond_rounded : Icons.account_balance_rounded),
        title: Text('${income ? 'Đã nhận' : 'Đã thanh toán'} ${i['name']}?'),
        content: Form(
          key: key,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (saving)
                  KV(income ? 'Rút từ' : 'Gửi vào', i['asset']?['name'] ?? '', icon: Icons.diamond_rounded)
                else if (i['liability'] != null)
                  KV('Khoản vay', i['liability']['name'] ?? '', icon: Icons.account_balance_rounded),
                MoneyField(
                  controller: amount,
                  label: income ? 'Số tiền rút về' : 'Số tiền',
                  icon: Icons.payments_rounded,
                ),
                DateField(label: income ? 'Ngày nhận' : 'Ngày chi', value: date, onChanged: (d) => set(() => date = d)),
                DropdownButtonFormField<int>(
                  initialValue: accountId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: income ? 'Nhận vào tài khoản' : 'Trả từ tài khoản',
                    prefixIcon: const Icon(Icons.account_balance_wallet_rounded),
                  ),
                  items: [for (final a in accounts) DropdownMenuItem(value: a['id'] as int, child: Text(a['name']))],
                  onChanged: (v) => set(() => accountId = v),
                  validator: (v) => v == null ? 'Chọn tài khoản' : null,
                ),
                const SizedBox(height: 8),
                InfoNote(
                  saving
                      ? (income
                            ? 'Ghi khoản thu "Bán/rút tích lũy" (tài khoản tăng) và trừ giá trị tài sản.'
                            : 'Ghi khoản chi "Gửi tích lũy" (trừ tài khoản và Còn lại) và cộng vào giá trị tài sản.')
                      : 'Ghi khoản chi "Trả nợ vay" (trừ tài khoản và Còn lại). '
                            'Trả gốc trước hạn có tính lại lịch trả nợ: dùng "Thêm trả trước".',
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
          FilledButton(
            onPressed: () => key.currentState!.validate() ? Navigator.pop(c, true) : null,
            child: Text(income ? 'Đã nhận' : 'Đã thanh toán'),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  await runAction(
    context,
    () => s.api.post(s.api.f('plan-items/$id/pay'), {
      'amount': parseMoney(amount.text),
      'transaction_date': dateIso(date),
      'financial_account_id': accountId,
    }),
    success: '${income ? 'Đã nhận' : 'Đã thanh toán'} ${i['name']}',
  );
}

/// Dòng khoản thực hiện thêm ngoài kế hoạch (thẻ, vay, tích lũy).
Widget extraRow(BuildContext context, dynamic e) => Padding(
  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
  child: Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(e['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
            const SizedBox(height: 2),
            planMeta(context, [(dateVn(e['transaction_date']), null)]),
          ],
        ),
      ),
      Text(money(e['amount'], symbol: false), style: const TextStyle(fontWeight: FontWeight.w800)),
    ],
  ),
);

/// Tích lũy: thẻ tổng (Thực tế / Kế hoạch cuối tháng) giống các tab khác.
class _AccumulationCard extends StatelessWidget {
  const _AccumulationCard(this.a, {required this.color});

  final dynamic a;
  final Color color;

  @override
  Widget build(BuildContext context) => PlanSummary(
    planned: toNum(a['planned']),
    actual: toNum(a['actual']),
    color: color,
    mode: 'income',
    hint:
        'Tích lũy cuối tháng (lũy kế). Kế hoạch = ${openingLabel(a).toLowerCase()} ${moneyShort(a['opening_planned'])} '
        '+ gửi tích lũy cố định ${moneyShort(a['saving_fixed_planned'] ?? a['saving_planned'])} '
        '± kế hoạch tích lũy thêm ${moneyShort(a['saving_items_planned'] ?? 0)}. '
        'Thực tế = tổng giá trị tài sản tích lũy (đầu tháng ${moneyShort(a['opening_actual'])}, '
        'gửi thêm ${moneyShort(a['contributed_actual'])}, biến động giá trị ${moneyShort(a['value_change_actual'])}).',
  );
}

/// Tổng quan tháng tài chính đang chọn:
///  1. thẻ Còn lại Thực tế / Kế hoạch;
///  2. mục tiêu tháng này (suy ra từ mục tiêu năm);
///  3. Còn lại: cách tính Kế hoạch và Thực tế;
///  4. thống kê theo loại (Chi gồm cả giao dịch thẻ, Trả vay, Tích lũy, Còn dư) tính % trên Thu — Kế hoạch và Thực tế.
class _OverviewTab extends StatelessWidget {
  const _OverviewTab();

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    // Lọc thành viên: Còn lại của riêng người đó (không sửa / nhập tay, không mở chi tiết của cả nhà).
    final filter = context.select<AppState, int?>((s) => s.memberFilter);
    final scoped = filter != null;
    return AsyncView(
      key: ValueKey(filter),
      load: () async {
        final year = s.year;
        final results = await Future.wait<dynamic>([
          s.api.get(s.api.f('remaining/plan'), query: {'year': year, 'month': s.monthNo, 'member_id': ?filter}),
          s.api.get(s.api.f('reports/timeline'), query: {'year': year, 'member_id': ?filter}),
          s.api.get(
            s.api.f('reports/category-breakdown'),
            query: {'year': year, 'month': s.monthNo, 'member_id': ?filter},
          ),
          // Mục tiêu có thể không xem được (thành viên bị giới hạn) → bỏ qua.
          loadYearGoal(s, year).then<Map?>((g) => g).catchError((_) => null),
        ]);
        return results;
      },
      builder: (context, data, reload) {
        final plan = data[0] as Map;
        final months = List.from((data[1] as Map)['months'] ?? const []);
        final month = months.firstWhere((m) => m['month'] == s.monthNo, orElse: () => null) as Map?;
        final categories = data[2] as Map?;
        final goal = data[3] as Map?;
        final act = Map.from(plan['actual'] ?? {});
        final actual = toNum(act['actual']);
        final cs = Theme.of(context).colorScheme;
        String m(dynamic v) => money(v, symbol: false);
        return ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 120),
          children: [
            PlanSummary(
              planned: toNum(plan['planned']),
              actual: actual,
              color: cs.primary,
              mode: 'income',
              hint:
                  'Đầu tháng + thu − chi − thẻ − trả vay − gửi tích lũy. '
                  'Tháng hiện tại: KH = ví + thu chưa nhận − phần chưa thanh toán của chi, thẻ, vay, tích lũy. '
                  'Chi bằng thẻ chỉ trừ khi trả sao kê.',
            ),
            if (goal != null) _MonthGoals(goal: goal, month: month),
            const _OverviewHeader('Còn lại', Icons.savings_rounded),
            PlanSection(
              title: plan['planned_input'] != null ? 'Kế hoạch (sửa tay)' : 'Kế hoạch (tự tính)',
              icon: Icons.flag_rounded,
              actions: [
                if (!scoped)
                  IconButton(
                    tooltip: 'Sửa kế hoạch cuối tháng',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.edit_rounded, size: 20),
                    onPressed: () => editRemainingPlan(context, plan),
                  ),
              ],
              children: plan['mode'] == 'forecast'
                  ? [
                      // Tháng hiện tại: dự báo từ thực tế.
                      PlanLine('Còn lại thực tế', m(plan['actual_now']), hint: 'Số dư ví, đã gồm thu đã nhận'),
                      PlanLine(
                        '+ Thu',
                        m(plan['income_left']),
                        color: AppColors.income,
                        hint: 'Kế hoạch chưa nhận',
                        onTap: scoped ? null : () => showRemainingDetail(context, 'income'),
                      ),
                      PlanLine(
                        '− Chi',
                        m(plan['expense_left']),
                        color: AppColors.expense,
                        hint: 'Chưa thanh toán, không gồm thẻ',
                        onTap: scoped ? null : () => showRemainingDetail(context, 'expense'),
                      ),
                      if (toNum(plan['card_left']) != 0)
                        PlanLine('− Thẻ', m(plan['card_left']), color: AppColors.expense, hint: 'Chưa thanh toán'),
                      if (toNum(plan['loan_left']) != 0)
                        PlanLine('− Trả vay', m(plan['loan_left']), color: AppColors.expense, hint: 'Chưa thanh toán'),
                      PlanLine(
                        '− Tích lũy',
                        m(plan['saving_left']),
                        color: AppColors.expense,
                        hint: 'Chưa gửi',
                        onTap: scoped ? null : () => showRemainingDetail(context, 'saving'),
                      ),
                      PlanLine(
                        '= Còn lại kế hoạch',
                        m(plan['planned']),
                        bold: true,
                        color: cs.primary,
                        hint: plan['planned_input'] != null
                            ? 'Sửa tay (tự tính ${moneyShort(plan['computed'])})'
                            : null,
                      ),
                    ]
                  : [
                      PlanLine(
                        'Đầu tháng',
                        m(plan['opening']),
                        hint: switch (plan['opening_source']) {
                          'actual' => 'Theo thực tế tháng trước',
                          'planned_input' => 'Theo KH tháng trước đã sửa',
                          _ => 'Theo KH tháng trước',
                        },
                      ),
                      PlanLine(
                        '+ Thu',
                        m(plan['income_planned']),
                        color: AppColors.income,
                        onTap: scoped ? null : () => showRemainingDetail(context, 'income'),
                      ),
                      PlanLine(
                        '− Chi',
                        m(plan['expense_planned']),
                        color: AppColors.expense,
                        hint: toNum(plan['expense_by_card']) > 0
                            ? 'Không gồm ${moneyShort(plan['expense_by_card'])} chi bằng thẻ'
                            : null,
                        onTap: scoped ? null : () => showRemainingDetail(context, 'expense'),
                      ),
                      if (toNum(plan['card_planned']) > 0)
                        PlanLine(
                          '− Thẻ',
                          m(plan['card_planned']),
                          color: AppColors.expense,
                          hint: 'Kế hoạch thanh toán thẻ',
                        ),
                      if (toNum(plan['loan_planned']) > 0)
                        PlanLine('− Trả vay', m(plan['loan_planned']), color: AppColors.expense, hint: 'Gốc + lãi'),
                      if (toNum(plan['saving_planned']) != 0)
                        PlanLine(
                          '− Gửi tích lũy',
                          m(plan['saving_planned']),
                          color: AppColors.expense,
                          onTap: scoped ? null : () => showRemainingDetail(context, 'saving'),
                        ),
                      PlanLine(
                        '= Còn lại kế hoạch',
                        m(plan['planned']),
                        bold: true,
                        color: cs.primary,
                        hint: plan['planned_input'] != null
                            ? 'Sửa tay (tự tính ${moneyShort(plan['computed'])})'
                            : null,
                      ),
                    ],
            ),
            PlanSection(
              title: 'Thực tế (theo số dư ví)',
              icon: Icons.savings_rounded,
              actions: [
                // Lọc thành viên: chính người đó hoặc chủ hộ sửa được Còn lại thực tế của thành viên.
                if (!scoped || s.canEditRemaining(filter))
                  IconButton(
                    tooltip: 'Nhập Còn lại thực tế',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.edit_rounded, size: 20),
                    onPressed: () => editRemainingActual(context, act, memberId: filter),
                  ),
              ],
              children: [
                PlanLine(
                  'Đầu tháng',
                  m(act['opening']),
                  hint: act['opening_source'] == 'actual' ? 'Theo thực tế tháng trước' : 'Chưa có dữ liệu tháng trước',
                ),
                PlanLine(
                  '+ Thu',
                  m(act['income']),
                  color: AppColors.income,
                  onTap: scoped ? null : () => showRemainingDetail(context, 'income'),
                ),
                PlanLine(
                  '− Chi',
                  m(act['expense']),
                  color: AppColors.expense,
                  hint: 'Đã trừ ví, không gồm chi bằng thẻ',
                  onTap: scoped ? null : () => showRemainingDetail(context, 'expense'),
                ),
                if (toNum(act['card']) > 0)
                  PlanLine('− Thẻ', m(act['card']), color: AppColors.expense, hint: 'Đã thanh toán sao kê'),
                if (toNum(act['loan']) > 0)
                  PlanLine('− Trả vay', m(act['loan']), color: AppColors.expense, hint: 'Gốc + lãi + phí đã trả'),
                if (toNum(act['saving']) != 0)
                  PlanLine(
                    '− Gửi tích lũy',
                    m(act['saving']),
                    color: AppColors.expense,
                    onTap: scoped ? null : () => showRemainingDetail(context, 'saving'),
                  ),
                if (toNum(act['other']) != 0)
                  PlanLine('± Khác', m(act['other']), hint: 'Số dư đầu ví mới, giải ngân vay, chuyển ví…'),
                PlanLine('= Còn lại thực tế', m(actual), bold: true, color: cs.primary, hint: 'Tổng số dư ví'),
              ],
            ),
            const _OverviewHeader('Thống kê theo loại danh mục', Icons.pie_chart_rounded),
            _CategoryShareSection(
              title: 'Kế hoạch',
              icon: Icons.flag_rounded,
              values: categories,
              amountKey: 'planned',
            ),
            _CategoryShareSection(
              title: 'Thực tế',
              icon: Icons.task_alt_rounded,
              values: categories,
              amountKey: 'actual',
              empty: 'Tháng tương lai, chưa có số thực tế',
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Text(
                'Thống kê theo từng danh mục Chi và Thu; tỷ lệ tính trên tổng của từng loại. '
                'Không gồm khoản vay, thanh toán thẻ và tích lũy.',
                style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Tiêu đề nhóm lớn trong Tổng quan.
class _OverviewHeader extends StatelessWidget {
  const _OverviewHeader(this.title, this.icon);

  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
    child: SectionHeader(title, icon: icon),
  );
}

/// Mục tiêu tháng này, suy ra từ mục tiêu năm:
///  - Thu, Chi, Vay, Tích lũy trong tháng: mục tiêu năm / 12, so với thực tế của tháng;
///  - Còn lại, Tích lũy, Tổng tài sản: mục tiêu năm, so với thực tế cuối tháng.
class _MonthGoals extends StatelessWidget {
  const _MonthGoals({required this.goal, required this.month});

  final Map goal;
  final Map? month;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final cs = Theme.of(context).colorScheme;
    final g = (goal['goals'] as Map?) ?? const {};
    final actual = month?['actual'] as Map?;
    final results = [
      for (final m in goalMetrics)
        if (g[m.key] != null)
          GoalResult(m, toNum(g[m.key]) / (m.flow ? 12 : 1), actual == null ? null : toNum(actual[m.key])),
    ];
    final note = (goal['note'] ?? '').toString();
    final canEdit = canEditGoal(s, goal['member_id'] as int?);
    final done = results.where((r) => r.achieved).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
          child: SectionHeader(
            'Mục tiêu tháng này${goalOwnerLabel(s, goal['member_id'] as int?)}',
            icon: Icons.emoji_events_rounded,
            trailing: canEdit
                ? IconButton(
                    tooltip: 'Sửa mục tiêu năm ${s.year}',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(results.isEmpty ? Icons.add_rounded : Icons.edit_rounded, size: 20),
                    onPressed: () => editYearGoal(context, s.year, goal),
                  )
                : null,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (note.isNotEmpty) ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.sticky_note_2_rounded, size: 16, color: noteColor),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            note,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13, color: noteColor, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (results.isEmpty)
                    Text(
                      canEdit ? 'Chưa đặt mục tiêu năm ${s.year} — bấm + để thêm.' : 'Chưa đặt mục tiêu năm ${s.year}.',
                      style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                    )
                  else ...[
                    Text(
                      actual == null
                          ? 'Tháng tương lai, chưa có số thực tế để đánh giá.'
                          : 'Đạt $done/${results.length} mục tiêu trong tháng',
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    ),
                    const SizedBox(height: 12),
                    for (var i = 0; i < results.length; i++) ...[
                      if (i > 0) const Divider(height: 22),
                      GoalRow(results[i]),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
        if (results.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Text(
              'Thu, Chi, Vay, Tích lũy trong tháng: mục tiêu năm / 12. Còn lại, Tích lũy, Tổng tài sản: '
              'mục tiêu năm, so với số thực tế cuối tháng.',
              style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

/// Kế hoạch / thực tế theo danh mục Thu và Chi của tháng.
class _CategoryShareSection extends StatelessWidget {
  const _CategoryShareSection({
    required this.title,
    required this.icon,
    required this.values,
    required this.amountKey,
    this.empty,
  });

  final String title;
  final IconData icon;
  final Map? values;
  final String amountKey;
  final String? empty;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    for (final (type, label, color, typeIcon) in [
      ('expense', 'Chi', AppColors.expense, Icons.north_east_rounded),
      ('income', 'Thu', AppColors.income, Icons.south_west_rounded),
    ]) {
      final categories = List<Map>.from(values?[type] ?? const []);
      final total = categories.fold<double>(0, (sum, category) => sum + toNum(category[amountKey]));
      if (categories.isEmpty) continue;
      children.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
          child: Row(
            children: [
              Icon(typeIcon, size: 16, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(fontWeight: FontWeight.w700, color: color),
                ),
              ),
              Text(
                money(total, symbol: false),
                style: TextStyle(fontWeight: FontWeight.w700, color: color),
              ),
            ],
          ),
        ),
      );
      children.addAll(
        categories.map((category) {
          final name = category['name'].toString();
          return _ShareLine(
            name,
            toNum(category[amountKey]).toDouble(),
            total,
            colorFor(name),
            categoryIcon(name, type: type),
          );
        }),
      );
    }
    return PlanSection(title: title, icon: icon, empty: empty ?? 'Chưa có số liệu theo danh mục', children: children);
  }
}

class _ShareLine extends StatelessWidget {
  const _ShareLine(this.label, this.amount, this.total, this.color, this.icon);

  final String label;
  final double amount;
  final double total;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pct = total > 0 ? amount / total * 100 : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Row(
        children: [
          IconBubble(icon, color: color, size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                    ),
                    Text(
                      money(amount, symbol: false),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        color: amount < 0 ? AppColors.expense : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: pct == null ? 0 : (pct / 100).clamp(0, 1).toDouble(),
                          minHeight: 6,
                          color: color,
                          backgroundColor: color.withValues(alpha: .12),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 56,
                      child: Text(
                        pct == null ? '—' : '${pct.toStringAsFixed(1)}%',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: pct != null && pct < 0 ? AppColors.expense : cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Chi tiết một dòng của Còn lại ([kind] = expense | income | saving): từng khoản, Còn lại = KH − TT.
Future<void> showRemainingDetail(BuildContext context, String kind) {
  final s = context.read<AppState>();
  final future = s.api.get(s.api.f('remaining/detail'), query: {'year': s.year, 'month': s.monthNo, 'kind': kind});
  final (title, doneLabel, leftLabel) = switch (kind) {
    'income' => ('Thu', 'đã nhận', 'Còn chờ nhận'),
    'saving' => ('Tích lũy', 'đã gửi', 'Còn phải gửi'),
    _ => ('Chi (không gồm thẻ)', 'đã trả', 'Còn phải chi'),
  };
  // Khoản đã thanh toán / đã nhận / đã gửi: còn lại = 0.
  final doneTitle = '${doneLabel[0].toUpperCase()}${doneLabel.substring(1)}';
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: .7,
      maxChildSize: .95,
      builder: (c, scroll) => FutureBuilder(
        future: future,
        builder: (c, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final d = snap.data as Map;
          final items = List.from(d['items'] ?? []);
          final cs = Theme.of(c).colorScheme;
          Color leftColor(dynamic v) => toNum(v) < 0 ? AppColors.expense : (toNum(v) == 0 ? cs.outline : cs.onSurface);
          return ListView(
            controller: scroll,
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              ListTile(
                title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                subtitle: Text(
                  'KH ${money(d['planned'], symbol: false)} − TT $doneLabel ${money(d['actual'], symbol: false)}',
                ),
                trailing: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(leftLabel, style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                    Text(
                      money(d['left'], symbol: false),
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: leftColor(d['left'])),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              if (items.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('Không có khoản nào')),
                ),
              for (final i in items)
                ListTile(
                  dense: true,
                  leading: IconBubble(
                    categoryIcon(i['category'] ?? i['name']),
                    color: colorFor(i['category'] ?? i['name']),
                    size: 34,
                  ),
                  title: Text('${i['name'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                    [
                      'KH ${money(i['planned'], symbol: false)} − TT ${money(i['actual'], symbol: false)}',
                      if (i['type'] == 'unplanned')
                        'Ngoài KH'
                      else if (i['paid'] == true)
                        doneTitle
                      else if (i['type'] == 'extra')
                        'Dự kiến thêm',
                      if (i['note'] != null) i['note'],
                    ].join(' · '),
                  ),
                  trailing: Text(
                    money(i['left'], symbol: false),
                    style: TextStyle(fontWeight: FontWeight.w700, color: leftColor(i['left'])),
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );
}
