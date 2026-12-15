import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/icons.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/responsive.dart';
import '../widgets/details_editor.dart';
import 'planning_screens.dart';
import 'transaction_form_screen.dart';
import 'transactions_screen.dart';

const groupColor = Color(0xFF8B5CF6);

/// Danh sách khoản chi có chi tiết (vd: Đi về Tết, Sửa nhà...).
class ExpenseGroupsScreen extends StatelessWidget {
  const ExpenseGroupsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('Khoản chi có chi tiết')),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.create_new_folder_rounded),
        label: const Text('Khoản chi mới'),
        onPressed: () async {
          final g = await showGroupForm(context);
          if (g != null && context.mounted) {
            Navigator.push(context, MaterialPageRoute(builder: (_) => ExpenseGroupDetailScreen(id: g['id'])));
          }
        },
      ),
      body: ContentWidth(
        child: AsyncView(
          watchMonth: false,
          load: () => s.api.get(s.api.f('expense-groups')),
          builder: (context, data, reload) {
            final list = List.from(data);
            if (list.isEmpty) {
              return ListView(
                children: const [
                  EmptyState(
                    'Gom nhiều khoản chi con vào một khoản lớn.\nVD: "Đi về Tết" gồm vé xe, quà, ăn uống…',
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
    final planned = toNum(g['planned_amount']);
    final actual = toNum(g['actual_amount']);
    final over = planned > 0 && actual > planned;
    final closed = g['status'] == 'closed';
    final cs = Theme.of(context).colorScheme;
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
                      color: closed ? cs.outline : groupColor,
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
                              IconText(Icons.list_alt_rounded, '${g['items_count']} chi tiết'),
                              if (g['year'] != null)
                                IconText(Icons.calendar_month_rounded, 'Tháng ${g['month']}/${g['year']}'),
                              if (g['paid'] == true) const IconText(Icons.check_circle_rounded, 'Đã thanh toán'),
                              if (g['first_date'] != null)
                                IconText(Icons.event_rounded, dateVn(g['first_date']).substring(0, 5)),
                              if (closed) const IconText(Icons.lock_rounded, 'Đã đóng'),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Text(
                      money(actual),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        color: over ? AppColors.expense : null,
                      ),
                    ),
                  ],
                ),
                if (planned > 0) ...[
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                    value: (actual / planned).clamp(0, 1).toDouble(),
                    color: over ? AppColors.expense : groupColor,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      IconText(Icons.flag_rounded, 'Dự kiến ${money(planned)}'),
                      const Spacer(),
                      IconText(
                        over ? Icons.warning_amber_rounded : Icons.savings_rounded,
                        over ? 'Vượt ${moneyShort(actual - planned)}' : 'Còn ${moneyShort(planned - actual)}',
                        color: over ? AppColors.expense : AppColors.income,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ExpenseGroupDetailScreen extends StatelessWidget {
  const ExpenseGroupDetailScreen({super.key, required this.id});

  final int id;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('Khoản chi')),
      body: ContentWidth(
        child: AsyncView(
          watchMonth: false,
          load: () => s.api.get(s.api.f('expense-groups/$id')),
          builder: (context, g, reload) {
            final txs = List.from(g['transactions']);
            final byCat = List.from(g['by_category']);
            final planned = toNum(g['planned_amount']);
            final actual = toNum(g['actual_amount']);
            final over = planned > 0 && actual > planned;
            return ListView(
              padding: const EdgeInsets.only(bottom: 120),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                  child: Card(
                    color: groupColor.withValues(alpha: .1),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const IconBubble(Icons.folder_open_rounded, color: groupColor, size: 48, filled: true),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  g['name'],
                                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                                ),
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
                                child: _metric('Dự kiến', planned > 0 ? money(planned) : '—', Icons.flag_rounded, null),
                              ),
                              Expanded(
                                child: _metric(
                                  'Thực tế',
                                  money(actual),
                                  Icons.check_circle_rounded,
                                  over ? AppColors.expense : groupColor,
                                ),
                              ),
                            ],
                          ),
                          if (planned > 0) ...[
                            const SizedBox(height: 10),
                            LinearProgressIndicator(
                              value: (actual / planned).clamp(0, 1).toDouble(),
                              color: over ? AppColors.expense : groupColor,
                            ),
                            const SizedBox(height: 6),
                            IconText(
                              over ? Icons.warning_amber_rounded : Icons.savings_rounded,
                              over ? 'Vượt ${money(actual - planned)}' : 'Còn ${money(planned - actual)}',
                              color: over ? AppColors.expense : AppColors.income,
                            ),
                          ],
                          if (g['note'] != null) ...[
                            const SizedBox(height: 8),
                            IconText(Icons.notes_rounded, g['note']),
                          ],
                          // Chi tiết ghi chú (không ảnh hưởng số tiền).
                          for (final d in List.from(g['details'] ?? []))
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Row(
                                children: [
                                  const Icon(Icons.list_alt_rounded, size: 14),
                                  const SizedBox(width: 6),
                                  Expanded(child: Text(d['name'] ?? '', style: const TextStyle(fontSize: 12))),
                                  Text(
                                    money(d['amount']),
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                            ),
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
                ),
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
                GroupHeader('Chi tiết (${txs.length})'),
                if (txs.isEmpty)
                  const EmptyState('Chưa có chi tiết. Bấm "+ Chi tiết" để thêm.', icon: Icons.playlist_add_rounded),
                if (txs.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Card(
                      child: Column(
                        children: [
                          for (var i = 0; i < txs.length; i++) ...[
                            if (i > 0) const Divider(indent: 68),
                            TransactionTile(txs[i], showDate: true),
                          ],
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.playlist_add_rounded),
        label: const Text('Chi tiết'),
        onPressed: () =>
            Navigator.push(context, MaterialPageRoute(builder: (_) => TransactionFormScreen(initialGroupId: id))),
      ),
    );
  }

  Widget _metric(String label, String value, IconData icon, Color? color) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      IconText(icon, label, color: color),
      const SizedBox(height: 2),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          value,
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color),
        ),
      ),
    ],
  );
}

/// Tạo/sửa khoản chi có chi tiết. Trả về khoản chi đã lưu.
/// Tháng áp dụng: khoản chi là kế hoạch chi của tháng tài chính đó (như khoản cố định, chỉ trong tháng này).
Future<dynamic> showGroupForm(BuildContext context, {dynamic existing}) async {
  final s = context.read<AppState>();
  // Mặc định: tháng đang chọn. null = không gắn tháng.
  DateTime? period = existing == null
      ? DateTime(s.year, s.monthNo)
      : (existing['year'] != null ? DateTime(existing['year'], existing['month']) : null);
  final cur = s.currentPeriod;
  final months = {for (var i = -3; i <= 12; i++) DateTime(cur.year, cur.month + i), ?period}.toList()..sort();
  final name = TextEditingController(text: existing?['name'] ?? '');
  final planned = TextEditingController(text: moneyInput(existing?['planned_amount']));
  final note = TextEditingController(text: existing?['note'] ?? '');
  // Chi tiết ghi chú: không ảnh hưởng số tiền kế hoạch / thực tế.
  final details = DetailLines(existing?['details']);
  var closed = existing?['status'] == 'closed';
  // Giao cho thành viên (chủ hộ / quản trị). Mới thêm khi đang lọc theo một thành viên → mặc định người đó.
  final canAssign = !s.isMember;
  int? assigneeId = existing != null ? existing['assignee_id'] : s.memberFilter;
  final key = GlobalKey<FormState>();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AppDialog(
        icon: const IconBubble(Icons.folder_open_rounded, color: groupColor, size: 48),
        title: Text(existing == null ? 'Khoản chi mới' : 'Sửa khoản chi'),
        content: Form(
          key: key,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: name,
                  decoration: const InputDecoration(
                    labelText: 'Tên (vd: Đi về Tết)',
                    prefixIcon: Icon(Icons.label_rounded),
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
                MoneyField(
                  controller: planned,
                  label: period != null ? 'Kế hoạch' : 'Dự kiến (không bắt buộc)',
                  required: false,
                  icon: Icons.flag_rounded,
                ),
                TextFormField(
                  controller: note,
                  decoration: const InputDecoration(labelText: 'Ghi chú', prefixIcon: Icon(Icons.notes_rounded)),
                ),
                DetailsEditor(details, hint: 'chỉ ghi chú, không ảnh hưởng số tiền'),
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
    'planned_amount': parseMoney(planned.text),
    'note': note.text.trim().isEmpty ? null : note.text.trim(),
    'details': details.body,
    'year': period?.year,
    'month': period?.month,
    if (canAssign) 'assignee_id': assigneeId,
    if (existing != null) 'status': closed ? 'closed' : 'open',
  };
  return runAction(
    context,
    () => existing == null
        ? s.api.post(s.api.f('expense-groups'), body)
        : s.api.put(s.api.f('expense-groups/${existing['id']}'), body),
  );
}

/// Tích "Đã thanh toán" cho cả khoản chi có chi tiết (như khoản cố định): đã tích → Còn lại kế hoạch không trừ thêm.
class GroupPaidCheck extends StatelessWidget {
  const GroupPaidCheck(this.g, {super.key, this.compact = false});

  final dynamic g;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final paid = g['paid'] == true;
    final check = PlanCheck(
      done: paid,
      onTap: () => runAction(
        context,
        () => context.read<AppState>().api.put(context.read<AppState>().api.f('expense-groups/${g['id']}'), {
          'paid': !paid,
        }),
        success: paid ? null : 'Đã thanh toán',
      ),
    );
    if (compact) return check;
    return Row(mainAxisSize: MainAxisSize.min, children: [Text(paid ? 'Đã thanh toán' : 'Chưa thanh toán'), check]);
  }
}
