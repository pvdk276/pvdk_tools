import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/icons.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/responsive.dart';
import 'planning_screens.dart';
import 'transaction_form_screen.dart';
import 'transactions_screen.dart';

const groupColor = Color(0xFF8B5CF6);

/// Khoản chi / khoản thu có chi tiết:
///  - Hạng mục {key, name, planned}: có hạng mục → Kế hoạch khoản = tổng Kế hoạch các hạng mục.
///  - Thực tế = giao dịch thật thuộc khoản (tính vào mọi thống kê như giao dịch độc lập);
///    giao dịch có thể gắn một hạng mục → Thực tế hạng mục = tổng giao dịch của hạng mục.
String groupWord(dynamic kind) => kind == 'income' ? 'thu' : 'chi';

/// Danh sách khoản chi / thu có chi tiết (vd: Đi về Tết, Sửa nhà, Bán hàng hội chợ...).
class ExpenseGroupsScreen extends StatelessWidget {
  const ExpenseGroupsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('Khoản có chi tiết')),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.create_new_folder_rounded),
        label: const Text('Khoản mới'),
        onPressed: () async {
          final g = await showGroupForm(context, chooseKind: true);
          if (g != null && context.mounted) {
            Navigator.push(context, MaterialPageRoute(builder: (_) => ExpenseGroupDetailScreen(id: g['id'])));
          }
        },
      ),
      body: ContentWidth(
        child: AsyncView(
          watchMonth: false,
          load: () => s.api.get(s.api.f('expense-groups'), query: {'kind': 'all'}),
          builder: (context, data, reload) {
            final list = List.from(data);
            if (list.isEmpty) {
              return ListView(
                children: const [
                  EmptyState(
                    'Gom nhiều khoản chi / thu con vào một khoản lớn.\n'
                    'VD: "Đi về Tết" gồm vé xe, quà, ăn uống…',
                    icon: Icons.folder_copy_rounded,
                  ),
                ],
              );
            }
            return ListView(
              padding: const EdgeInsets.only(top: 8, bottom: 120),
              children: [for (final g in list) GroupCard(g)],
            );
          },
        ),
      ),
    );
  }
}

class GroupCard extends StatelessWidget {
  const GroupCard(this.g, {super.key});

  final dynamic g;

  @override
  Widget build(BuildContext context) {
    final income = g['kind'] == 'income';
    final planned = toNum(g['planned_amount']);
    final actual = toNum(g['actual_amount']);
    final over = !income && planned > 0 && actual > planned;
    final closed = g['status'] == 'closed';
    final cs = Theme.of(context).colorScheme;
    final items = List.from(g['details'] ?? []);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Card(
        child: InkWell(
          onTap: () =>
              Navigator.push(context, MaterialPageRoute(builder: (_) => ExpenseGroupDetailScreen(id: g['id']))),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconBubble(
                      closed ? Icons.folder_rounded : Icons.folder_open_rounded,
                      color: closed ? cs.outline : (income ? AppColors.income : groupColor),
                      size: 42,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(g['name'], style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                          Wrap(
                            spacing: 10,
                            children: [
                              IconText(
                                income ? Icons.south_west_rounded : Icons.north_east_rounded,
                                'Khoản ${groupWord(g['kind'])}',
                              ),
                              if (items.isNotEmpty) IconText(Icons.list_alt_rounded, '${items.length} hạng mục'),
                              IconText(Icons.receipt_long_rounded, '${g['items_count']} giao dịch'),
                              if (g['year'] != null)
                                IconText(Icons.calendar_month_rounded, 'Tháng ${g['month']}/${g['year']}'),
                              if (g['paid'] == true)
                                IconText(Icons.check_circle_rounded, income ? 'Đã nhận' : 'Đã thanh toán'),
                              if (closed) const IconText(Icons.lock_rounded, 'Đã đóng'),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Text(
                      money(actual),
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: over ? AppColors.expense : null),
                    ),
                  ],
                ),
                if (planned > 0) ...[
                  const SizedBox(height: 12),
                  _Progress(planned: planned, actual: actual, income: income),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Thanh tiến độ KH / TT + "Còn / Vượt" (thu: vượt kế hoạch là tốt).
class _Progress extends StatelessWidget {
  const _Progress({required this.planned, required this.actual, required this.income, this.compact = false});

  final double planned;
  final double actual;
  final bool income;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final over = actual > planned;
    final bad = over != income; // chi vượt = xấu; thu chưa đủ = xấu
    final color = income ? AppColors.income : groupColor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LinearProgressIndicator(
          value: planned > 0 ? (actual / planned).clamp(0, 1).toDouble() : 0,
          color: over && !income ? AppColors.expense : color,
          minHeight: compact ? 3 : 4,
        ),
        if (!compact) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              IconText(Icons.flag_rounded, 'Kế hoạch ${money(planned)}'),
              const Spacer(),
              IconText(
                bad ? Icons.warning_amber_rounded : Icons.savings_rounded,
                over
                    ? 'Vượt ${moneyShort(actual - planned)}'
                    : (income ? 'Còn thiếu ${moneyShort(planned - actual)}' : 'Còn ${moneyShort(planned - actual)}'),
                color: bad ? AppColors.expense : AppColors.income,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class ExpenseGroupDetailScreen extends StatelessWidget {
  const ExpenseGroupDetailScreen({super.key, required this.id});

  final int id;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return AsyncView(
      watchMonth: false,
      load: () => s.api.get(s.api.f('expense-groups/$id')),
      builder: (context, g, reload) {
        final income = g['kind'] == 'income';
        final word = groupWord(g['kind']);
        final color = income ? AppColors.income : groupColor;
        final txs = List.from(g['transactions']);
        final byCat = List.from(g['by_category']);
        final items = List.from(g['details'] ?? []);
        final planned = toNum(g['planned_amount']);
        final actual = toNum(g['actual_amount']);
        final keys = items.map((i) => i['key']).toSet();
        final loose = txs
            .where((t) => t['expense_group_item'] == null || !keys.contains(t['expense_group_item']))
            .toList();
        return Scaffold(
          appBar: AppBar(title: Text('Khoản $word')),
          floatingActionButton: FloatingActionButton.extended(
            icon: const Icon(Icons.add_rounded),
            label: Text('Ghi $word'),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => TransactionFormScreen(initialKind: g['kind'] ?? 'expense', initialGroupId: id),
              ),
            ),
          ),
          body: ContentWidth(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 120),
              children: [
                _Header(g, planned: planned, actual: actual, color: color),
                _ItemsSection(g, txs: txs, loose: loose),
                if (byCat.isNotEmpty)
                  SectionCard(
                    title: 'Theo danh mục',
                    icon: Icons.pie_chart_rounded,
                    child: Column(
                      children: [
                        for (final c in byCat)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                IconBubble(categoryIcon(c['name']), color: colorFor(c['name']), size: 30),
                                const SizedBox(width: 10),
                                Expanded(child: Text(c['name'])),
                                Text(money(c['total']), style: const TextStyle(fontWeight: FontWeight.w700)),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.g, {required this.planned, required this.actual, required this.color});

  final dynamic g;
  final double planned;
  final double actual;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final income = g['kind'] == 'income';
    final hasItems = List.from(g['details'] ?? []).isNotEmpty;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    Widget metric(String label, String value, IconData icon, Color? c, {String? hint}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconText(icon, label, color: c),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: c)),
        ),
        if (hint != null) Text(hint, style: TextStyle(fontSize: 11, color: muted)),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      child: Card(
        color: color.withValues(alpha: .1),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconBubble(Icons.folder_open_rounded, color: color, size: 48, filled: true),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(g['name'], style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  ),
                  IconButton(
                    tooltip: 'Sửa',
                    icon: const Icon(Icons.edit_rounded),
                    onPressed: () => showGroupForm(context, existing: g),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: metric(
                      'Kế hoạch',
                      planned > 0 ? money(planned) : '—',
                      Icons.flag_rounded,
                      null,
                      hint: hasItems ? 'Tổng các hạng mục' : null,
                    ),
                  ),
                  Expanded(
                    child: metric(
                      'Thực tế',
                      money(actual),
                      Icons.check_circle_rounded,
                      !income && planned > 0 && actual > planned ? AppColors.expense : color,
                      hint: toNum(g['pending_amount']) > 0
                          ? '${income ? 'Chưa nhận' : 'Chưa thanh toán'} ${moneyShort(g['pending_amount'])}'
                          : null,
                    ),
                  ),
                ],
              ),
              if (planned > 0) ...[
                const SizedBox(height: 10),
                _Progress(planned: planned, actual: actual, income: income),
              ],
              if (g['note'] != null) ...[
                const SizedBox(height: 8),
                IconText(Icons.notes_rounded, g['note']),
              ],
              if (g['year'] != null) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    IconText(Icons.calendar_month_rounded, 'Kế hoạch tháng ${g['month']}/${g['year']}'),
                    const Spacer(),
                    GroupPaidCheck(g),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Hạng mục và giao dịch của từng hạng mục; giao dịch chưa gắn hạng mục ở nhóm "Chưa phân hạng mục".
class _ItemsSection extends StatelessWidget {
  const _ItemsSection(this.g, {required this.txs, required this.loose});

  final dynamic g;
  final List txs;
  final List loose;

  List<Map<String, dynamic>> get _items => [
    for (final d in List.from(g['details'] ?? [])) {'key': d['key'], 'name': d['name'], 'planned': d['planned']},
  ];

  Future<void> _editItem(BuildContext context, [int? index]) async {
    final s = context.read<AppState>();
    final items = _items;
    final cur = index == null ? null : items[index];
    final name = TextEditingController(text: cur?['name'] ?? '');
    final planned = TextEditingController(text: moneyInput(cur?['planned']));
    final key = GlobalKey<FormState>();
    final linked = cur == null ? 0 : txs.where((t) => t['expense_group_item'] == cur['key']).length;
    final r = await showDialog<String>(
      context: context,
      builder: (c) => AppDialog(
        wide: false,
        icon: const IconBubble(Icons.list_alt_rounded, color: groupColor, size: 48),
        title: Text(cur == null ? 'Thêm hạng mục' : 'Sửa hạng mục'),
        content: Form(
          key: key,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: name,
                autofocus: cur == null,
                decoration: const InputDecoration(labelText: 'Tên (vd: Vé xe)', prefixIcon: Icon(Icons.label_rounded)),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Bắt buộc' : null,
              ),
              MoneyField(
                controller: planned,
                label: 'Kế hoạch',
                required: false,
                allowZero: true,
                icon: Icons.flag_rounded,
              ),
              const SizedBox(height: 8),
              const InfoNote(
                'Kế hoạch khoản = tổng Kế hoạch các hạng mục. Thực tế hạng mục = các giao dịch gắn hạng mục '
                '(bấm + ở hạng mục để ghi).',
              ),
            ],
          ),
        ),
        actions: [
          if (cur != null)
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
    );
    if (r == null || !context.mounted) return;
    if (r == 'delete') {
      if (linked > 0 &&
          !await confirm(
            context,
            'Xóa hạng mục "${cur!['name']}"?',
            '$linked giao dịch của hạng mục sẽ chuyển về "Chưa phân hạng mục" (vẫn thuộc khoản này).',
          )) {
        return;
      }
      items.removeAt(index!);
    } else {
      final item = {'key': cur?['key'], 'name': name.text.trim(), 'planned': parseMoney(planned.text)};
      index == null ? items.add(item) : items[index] = item;
    }
    if (!context.mounted) return;
    await runAction(
      context,
      () => s.api.put(s.api.f('expense-groups/${g['id']}'), {'details': items.isEmpty ? null : items}),
    );
  }

  void _record(BuildContext context, String? itemKey) => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => TransactionFormScreen(
        initialKind: g['kind'] ?? 'expense',
        initialGroupId: g['id'],
        initialGroupItem: itemKey,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final income = g['kind'] == 'income';
    final items = List.from(g['details'] ?? []);
    final children = <Widget>[];

    Widget txList(List list) => Column(
      children: [
        for (var i = 0; i < list.length; i++) ...[
          if (i > 0) const Divider(indent: 68, height: 1),
          TransactionTile(list[i], showDate: true),
        ],
      ],
    );

    for (var i = 0; i < items.length; i++) {
      final it = items[i];
      final planned = toNum(it['planned']);
      final actual = toNum(it['actual']);
      final mine = txs.where((t) => t['expense_group_item'] == it['key']).toList();
      final over = !income && planned > 0 && actual > planned;
      children.add(
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              InkWell(
                onTap: () => _editItem(context, i),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(it['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
                                Text(
                                  [
                                    '${mine.length} giao dịch',
                                    if (toNum(it['pending']) > 0)
                                      '${income ? 'chưa nhận' : 'chưa thanh toán'} ${moneyShort(it['pending'])}',
                                  ].join(' · '),
                                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                          Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: money(actual, symbol: false),
                                  style: TextStyle(fontWeight: FontWeight.w800, color: over ? AppColors.expense : null),
                                ),
                                TextSpan(
                                  text: ' / ${it['planned'] == null ? '—' : money(planned, symbol: false)}',
                                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Ghi ${groupWord(g['kind'])} cho hạng mục',
                            icon: const Icon(Icons.add_circle_outline_rounded),
                            onPressed: () => _record(context, it['key']),
                          ),
                        ],
                      ),
                      if (planned > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 6, right: 10),
                          child: _Progress(planned: planned, actual: actual, income: income, compact: true),
                        ),
                    ],
                  ),
                ),
              ),
              if (mine.isNotEmpty) ...[const Divider(height: 1), txList(mine)],
            ],
          ),
        ),
      );
    }

    if (loose.isNotEmpty || items.isEmpty) {
      children.add(
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              ListTile(
                dense: true,
                title: Text(
                  items.isEmpty ? 'Giao dịch (${loose.length})' : 'Chưa phân hạng mục (${loose.length})',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                trailing: Text(
                  money(items.isEmpty ? g['actual_amount'] : g['unassigned_actual'], symbol: false),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              if (loose.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Text(
                    'Chưa có giao dịch. Bấm "Ghi ${groupWord(g['kind'])}" để thêm, '
                    'hoặc thêm hạng mục để lập kế hoạch chi tiết.',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                )
              else ...[
                const Divider(height: 1),
                txList(loose),
              ],
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            'Hạng mục (${items.length})',
            icon: Icons.list_alt_rounded,
            trailing: TextButton.icon(
              onPressed: () => _editItem(context),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Thêm hạng mục'),
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}

/// Tạo/sửa khoản chi / thu có chi tiết (thông tin chung). Trả về khoản đã lưu.
/// Tháng áp dụng: khoản là kế hoạch chi/thu của tháng tài chính đó (như khoản cố định, chỉ trong tháng này).
/// Có hạng mục → Kế hoạch = tổng hạng mục (không sửa ở đây).
Future<dynamic> showGroupForm(
  BuildContext context, {
  dynamic existing,
  String kind = 'expense',
  bool chooseKind = false,
}) async {
  final s = context.read<AppState>();
  String groupKind = existing?['kind'] ?? kind;
  // Mặc định: tháng đang chọn. null = không gắn tháng.
  DateTime? period = existing == null
      ? DateTime(s.year, s.monthNo)
      : (existing['year'] != null ? DateTime(existing['year'], existing['month']) : null);
  final cur = s.currentPeriod;
  final months = {for (var i = -3; i <= 12; i++) DateTime(cur.year, cur.month + i), ?period}.toList()..sort();
  final name = TextEditingController(text: existing?['name'] ?? '');
  final planned = TextEditingController(text: moneyInput(existing?['planned_amount']));
  final note = TextEditingController(text: existing?['note'] ?? '');
  final hasItems = List.from(existing?['details'] ?? const []).isNotEmpty;
  var closed = existing?['status'] == 'closed';
  // Giao cho thành viên (chủ hộ / quản trị). Mới thêm khi đang lọc theo một thành viên → mặc định người đó.
  final canAssign = !s.isMember;
  int? assigneeId = existing != null ? existing['assignee_id'] : s.memberFilter;
  final key = GlobalKey<FormState>();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AppDialog(
        icon: IconBubble(
          Icons.folder_open_rounded,
          color: groupKind == 'income' ? AppColors.income : groupColor,
          size: 48,
        ),
        title: Text(existing == null ? 'Khoản ${groupWord(groupKind)} mới' : 'Sửa khoản ${groupWord(groupKind)}'),
        content: Form(
          key: key,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (existing == null && chooseKind)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'expense', label: Text('Khoản chi'), icon: Icon(Icons.north_east_rounded)),
                        ButtonSegment(value: 'income', label: Text('Khoản thu'), icon: Icon(Icons.south_west_rounded)),
                      ],
                      selected: {groupKind},
                      onSelectionChanged: (v) => set(() => groupKind = v.first),
                    ),
                  ),
                TextFormField(
                  controller: name,
                  decoration: InputDecoration(
                    labelText: groupKind == 'income' ? 'Tên (vd: Bán hàng hội chợ)' : 'Tên (vd: Đi về Tết)',
                    prefixIcon: const Icon(Icons.label_rounded),
                  ),
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Bắt buộc' : null,
                ),
                DropdownButtonFormField<DateTime?>(
                  initialValue: period,
                  decoration: const InputDecoration(
                    labelText: 'Tháng áp dụng',
                    prefixIcon: Icon(Icons.calendar_month_rounded),
                  ),
                  menuMaxHeight: 320,
                  items: [
                    const DropdownMenuItem(value: null, child: Text('Không gắn tháng')),
                    for (final m in months) DropdownMenuItem(value: m, child: Text('Tháng ${m.month}/${m.year}')),
                  ],
                  onChanged: (v) => set(() => period = v),
                ),
                if (canAssign) AssigneeField(value: assigneeId, onChanged: (v) => set(() => assigneeId = v)),
                if (hasItems)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: KV('Kế hoạch (tổng hạng mục)', money(existing['planned_amount']), icon: Icons.flag_rounded),
                  )
                else
                  MoneyField(
                    controller: planned,
                    label: period != null ? 'Kế hoạch' : 'Dự kiến (không bắt buộc)',
                    required: false,
                    icon: Icons.flag_rounded,
                    helper: 'Thêm hạng mục ở màn chi tiết → Kế hoạch tự bằng tổng hạng mục',
                  ),
                TextFormField(
                  controller: note,
                  decoration: const InputDecoration(labelText: 'Ghi chú', prefixIcon: Icon(Icons.notes_rounded)),
                ),
                if (existing != null)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.lock_rounded),
                    title: const Text('Đã đóng'),
                    value: closed,
                    onChanged: (v) => set(() => closed = v),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          if (existing != null && toNum(existing['items_count']) == 0)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: AppColors.expense),
              onPressed: () async {
                try {
                  await s.api.delete(s.api.f('expense-groups/${existing['id']}'));
                  s.changed();
                  if (c.mounted) Navigator.pop(c, false);
                  if (context.mounted) Navigator.pop(context); // rời màn chi tiết
                } catch (e) {
                  if (c.mounted) showError(c, e);
                }
              },
              child: const Text('Xóa'),
            ),
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
          FilledButton(
            onPressed: () => key.currentState!.validate() ? Navigator.pop(c, true) : null,
            child: const Text('Lưu'),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return null;
  final body = {
    'name': name.text.trim(),
    if (!hasItems) 'planned_amount': parseMoney(planned.text),
    'note': note.text.trim().isEmpty ? null : note.text.trim(),
    'year': period?.year,
    'month': period?.month,
    if (canAssign) 'assignee_id': assigneeId,
    if (existing == null) 'kind': groupKind,
    if (existing != null) 'status': closed ? 'closed' : 'open',
  };
  return runAction(
    context,
    () => existing == null
        ? s.api.post(s.api.f('expense-groups'), body)
        : s.api.put(s.api.f('expense-groups/${existing['id']}'), body),
  );
}

/// Tích "Đã thanh toán" / "Đã nhận" cho cả khoản có chi tiết (như khoản cố định):
/// đã tích → Còn lại kế hoạch không tính thêm phần chưa chi / chưa thu.
class GroupPaidCheck extends StatelessWidget {
  const GroupPaidCheck(this.g, {super.key, this.compact = false});

  final dynamic g;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final paid = g['paid'] == true;
    final income = g['kind'] == 'income';
    final check = PlanCheck(
      done: paid,
      onTap: () => runAction(
        context,
        () => context.read<AppState>().api.put(context.read<AppState>().api.f('expense-groups/${g['id']}'), {
          'paid': !paid,
        }),
        success: paid ? null : (income ? 'Đã nhận' : 'Đã thanh toán'),
      ),
    );
    if (compact) return check;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(paid ? (income ? 'Đã nhận' : 'Đã thanh toán') : (income ? 'Chưa nhận' : 'Chưa thanh toán')),
        check,
      ],
    );
  }
}
