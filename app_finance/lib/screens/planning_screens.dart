import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/icons.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/pay_dialog.dart';

/// Lập kế hoạch tháng: nhập số dự kiến cho tất cả danh mục trên một màn hình.
class PlanScreen extends StatefulWidget {
  const PlanScreen({super.key, required this.type});

  final String type; // expense | income

  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  List _lines = [];
  final Map<int, TextEditingController> _ctrls = {};
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = context.read<AppState>();
    setState(() => _loading = true);
    try {
      final lines = List.from(
        await s.api.get(s.api.f('budgets'), query: {'type': widget.type, 'year': s.year, 'month': s.monthNo}),
      );
      for (final c in _ctrls.values) {
        c.dispose();
      }
      _ctrls.clear();
      for (final l in lines) {
        _ctrls[l['category_id']] = TextEditingController(
          text: toNum(l['extra_planned'] ?? l['planned_amount']) > 0
              ? moneyInput(l['extra_planned'] ?? l['planned_amount'])
              : '',
        );
      }
      setState(() {
        _lines = lines;
        _loading = false;
      });
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  double get _total => _lines.fold<double>(
    0,
    (t, l) => t + toNum(l['recurring_amount']) + (parseMoney(_ctrls[l['category_id']]!.text) ?? 0),
  );

  Future<void> _save() async {
    final s = context.read<AppState>();
    setState(() => _saving = true);
    final r = await runAction(
      context,
      () => s.api.put(s.api.f('budgets'), {
        'year': s.year,
        'month': s.monthNo,
        'items': [
          for (final l in _lines)
            {'category_id': l['category_id'], 'planned_amount': parseMoney(_ctrls[l['category_id']]!.text) ?? 0},
        ],
      }),
      success: 'Đã lưu kế hoạch tháng ${s.monthNo}/${s.year}',
    );
    if (mounted) setState(() => _saving = false);
    if (r != null && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final expense = widget.type == 'expense';
    final color = expense ? AppColors.expense : AppColors.income;
    return Scaffold(
      appBar: AppBar(
        title: Text(expense ? 'Kế hoạch chi' : 'Kế hoạch thu'),
        actions: [
          IconButton(
            tooltip: 'Sao chép từ tháng trước',
            icon: const Icon(Icons.content_copy_rounded),
            onPressed: () async {
              final r = await runAction(
                context,
                () => s.api.post(s.api.f('budgets/copy-previous'), {'year': s.year, 'month': s.monthNo}),
              );
              if (r != null) {
                if (context.mounted) showOk(context, 'Đã sao chép ${r['copied']} dòng');
                _load();
              }
            },
          ),
        ],
        bottom: const PreferredSize(preferredSize: Size.fromHeight(56), child: MonthSelector()),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Tổng dự kiến', style: TextStyle(fontSize: 12)),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        money(_total),
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color),
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: _loading || _saving ? null : _save,
                icon: const Icon(Icons.check_rounded),
                label: const Text('Lưu kế hoạch'),
              ),
            ],
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: InfoNote(
                    expense
                        ? 'Nhập số dự kiến cho từng danh mục. Khoản chi cố định (🔁) đã tự cộng sẵn — chỉ nhập phần dự kiến thêm.'
                        : 'Nhập số thu dự kiến cho từng danh mục. Khoản thu cố định (🔁, vd Lương) đã tự cộng sẵn — chỉ nhập phần thu thêm.',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Card(
                    child: Column(
                      children: [
                        for (var i = 0; i < _lines.length; i++) ...[
                          if (i > 0) const Divider(indent: 68),
                          _row(_lines[i]),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _row(dynamic l) {
    final name = l['category_name'] as String;
    final rec = toNum(l['recurring_amount']);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Row(
        children: [
          IconBubble(categoryIcon(name, type: widget.type), color: colorFor(name), size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
                Wrap(
                  spacing: 8,
                  children: [
                    if (rec > 0) IconText(Icons.repeat_rounded, '${moneyShort(rec)} cố định', size: 11),
                    IconText(Icons.check_circle_outline_rounded, 'Thực tế ${moneyShort(l['actual_amount'])}', size: 11),
                  ],
                ),
              ],
            ),
          ),
          SizedBox(
            width: 130,
            child: MoneyField(
              controller: _ctrls[l['category_id']]!,
              label: rec > 0 ? '+ Dự kiến thêm' : 'Dự kiến',
              required: false,
            ),
          ),
        ],
      ),
    );
  }
}

/// Checklist thu/chi cố định của tháng (tab Kế hoạch → Chi / Thu, phần trên).
class RecurringChecklist extends StatelessWidget {
  const RecurringChecklist(this.data, {super.key});

  final dynamic data;

  bool get _income => data['kind'] == 'income';

  @override
  Widget build(BuildContext context) {
    final items = List.from(data['items']);
    final active = items.where((r) => r['is_skipped'] != true).length;
    final cs = Theme.of(context).colorScheme;
    return SectionCard(
      title: _income ? 'Thu cố định' : 'Chi cố định',
      icon: Icons.repeat_rounded,
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${data['paid_count']}/$active',
            style: TextStyle(fontWeight: FontWeight.w800, color: cs.primary),
          ),
          IconButton(
            tooltip: _income ? 'Quản lý thu cố định' : 'Quản lý chi cố định',
            icon: const Icon(Icons.settings_rounded, size: 20),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => RecurringScreen(kind: data['kind'] ?? 'expense')),
            ),
          ),
        ],
      ),
      child: items.isEmpty
          ? Padding(
              padding: const EdgeInsets.only(right: 8, bottom: 8),
              child: Text(
                _income
                    ? 'Chưa có. Bấm ⚙ để thêm khoản thu hàng tháng (vd Lương).'
                    : 'Chưa có. Khi thêm khoản chi, tích "Chi cố định hàng tháng" hoặc bấm ⚙ để thêm.',
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
              ),
            )
          : Column(
              children: [
                for (final r in items) _item(context, r),
                const Divider(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 4, 8, 4),
                  child: Row(
                    children: [
                      Expanded(child: IconText(Icons.flag_rounded, 'Kế hoạch ${money(data['planned_total'])}')),
                      IconText(
                        Icons.check_circle_rounded,
                        '${_income ? 'Đã nhận' : 'Đã thanh toán'} ${money(data['paid_total'])}',
                        color: AppColors.income,
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _item(BuildContext context, dynamic r) {
    final paid = r['paid'] == true;
    final skipped = r['is_skipped'] == true;
    final dim = paid || skipped;
    final cs = Theme.of(context).colorScheme;
    final cat = r['category']?['name'];
    final overdue = !dim && DateTime.parse(r['due_date']).isBefore(DateUtils.dateOnly(DateTime.now()));
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: skipped ? () => _editMonth(context, r, data['is_past'] == true) : () => _toggle(context, r),
      onLongPress: () => _editMonth(context, r, data['is_past'] == true),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Checkbox(value: paid, onChanged: skipped ? null : (_) => _toggle(context, r)),
            IconBubble(categoryIcon(cat), color: dim ? cs.outline : colorFor(cat), size: 34),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r['name'],
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      decoration: dim ? TextDecoration.lineThrough : null,
                      color: dim ? cs.onSurfaceVariant : null,
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      IconText(
                        overdue ? Icons.error_rounded : Icons.event_rounded,
                        'Ngày ${dateVn(r['due_date']).substring(0, 5)}',
                        size: 11,
                        color: overdue ? AppColors.expense : null,
                      ),
                      if (!paid && r['entered'] == true)
                        const IconText(
                          Icons.pending_actions_rounded,
                          'Đã nhập, chưa thanh toán',
                          size: 11,
                          color: AppColors.warning,
                        ),
                      if (skipped) const IconText(Icons.block_rounded, 'Bỏ tháng này', size: 11),
                      if (r['end_period'] != null)
                        IconText(
                          Icons.hourglass_bottom_rounded,
                          _termLabel(r, DateTime(context.read<AppState>().year, context.read<AppState>().monthNo))!,
                          size: 11,
                        ),
                      if (!skipped && r['is_custom'] == true)
                        IconText(Icons.edit_note_rounded, 'Sửa riêng tháng này', size: 11, color: cs.primary),
                    ],
                  ),
                ],
              ),
            ),
            Text(
              money(r['transaction']?['amount'] ?? r['amount'], symbol: false),
              style: TextStyle(fontWeight: FontWeight.w800, color: paid ? AppColors.income : null),
            ),
            IconButton(
              tooltip: 'Sửa riêng tháng này',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.edit_calendar_rounded, size: 18),
              onPressed: () => _editMonth(context, r, data['is_past'] == true),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggle(BuildContext context, dynamic r) async {
    final s = context.read<AppState>();
    if (_income) return _toggleIncome(context, r);
    if (r['paid'] == true) {
      final ok = await confirm(
        context,
        'Bỏ đánh dấu đã thanh toán?',
        'Hoàn lại Còn lại thực tế và số dư tài khoản (nếu đã trừ). Khoản chi "${r['name']}" vẫn được lưu.',
        ok: 'Bỏ đánh dấu',
      );
      if (!ok || !context.mounted) return;
      await runAction(
        context,
        () => s.api.post(s.api.f('recurring-expenses/${r['id']}/unpay'), {'year': s.year, 'month': s.monthNo}),
      );
      return;
    }
    final entered = r['transaction'];
    final amount = TextEditingController(text: moneyInput(entered?['amount'] ?? r['amount']));
    var date = DateTime.parse(entered?['transaction_date'] ?? r['due_date']);
    final card = r['payment_method'] == 'credit_card';
    final deduct = await askPaid(
      context,
      title: r['name'],
      category: r['category']?['name'],
      source: card ? (r['credit_card']?['card_name']) : (r['account']?['name']),
      isCard: card,
      fields: (set) => [
        MoneyField(controller: amount, label: 'Số tiền thực tế', icon: Icons.payments_rounded),
        if (entered == null) DateField(label: 'Ngày chi', value: date, onChanged: (d) => set(() => date = d)),
      ],
    );
    if (deduct == null || !context.mounted) return;
    await runAction(
      context,
      () => s.api.post(s.api.f('recurring-expenses/${r['id']}/pay'), {
        'year': s.year,
        'month': s.monthNo,
        'amount': parseMoney(amount.text),
        'transaction_date': dateIso(date),
        'deduct_account': deduct,
      }),
      success: 'Đã thanh toán ${r['name']}',
    );
  }

  /// Thu cố định: tích "Đã nhận" → ghi nhận khoản thu (tài khoản tăng); bỏ tích → hủy khoản thu của tháng.
  Future<void> _toggleIncome(BuildContext context, dynamic r) async {
    final s = context.read<AppState>();
    final period = {'year': s.year, 'month': s.monthNo};
    if (r['paid'] == true) {
      final ok = await confirm(
        context,
        'Bỏ đánh dấu đã nhận?',
        'Khoản thu "${r['name']}" của tháng này sẽ bị hủy, số dư tài khoản giảm lại.',
        ok: 'Bỏ đánh dấu',
      );
      if (!ok || !context.mounted) return;
      await runAction(context, () => s.api.post(s.api.f('recurring-expenses/${r['id']}/unpay'), period));
      return;
    }
    final amount = TextEditingController(text: moneyInput(r['transaction']?['amount'] ?? r['amount']));
    var date = DateTime.parse(r['transaction']?['transaction_date'] ?? r['due_date']);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          icon: const Icon(Icons.south_west_rounded, color: AppColors.income),
          title: Text('Đã nhận ${r['name']}?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (r['account'] != null)
                KV('Vào tài khoản', r['account']['name'], icon: Icons.account_balance_wallet_rounded),
              MoneyField(controller: amount, label: 'Số tiền thực nhận', icon: Icons.payments_rounded),
              DateField(label: 'Ngày nhận', value: date, onChanged: (d) => set(() => date = d)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Đã nhận')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    await runAction(
      context,
      () => s.api.post(s.api.f('recurring-expenses/${r['id']}/pay'), {
        ...period,
        'amount': parseMoney(amount.text),
        'transaction_date': dateIso(date),
      }),
      success: 'Đã nhận ${r['name']}',
    );
  }
}

/// Sửa riêng khoản cố định trong tháng đang xem (không ảnh hưởng cài đặt chung và các tháng khác).
Future<void> _editMonth(BuildContext context, dynamic r, bool isPast) async {
  final s = context.read<AppState>();
  final period = {'year': s.year, 'month': s.monthNo};
  final name = TextEditingController(text: r['name']);
  final amount = TextEditingController(text: moneyInput(r['amount']));
  final note = TextEditingController(text: r['note'] ?? '');
  var day = toNum(r['day_of_month']).toInt();
  var skipped = r['is_skipped'] == true;
  final canReset = r['is_custom'] == true && !isPast;
  final action = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Text('Tháng ${s.monthNo}/${s.year}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Chỉ áp dụng cho tháng này; cài đặt chung và các tháng khác giữ nguyên.',
                style: TextStyle(fontSize: 12, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Bỏ khoản này trong tháng'),
                value: skipped,
                onChanged: r['paid'] == true ? null : (v) => set(() => skipped = v),
              ),
              if (!skipped) ...[
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Tên', prefixIcon: Icon(Icons.label_rounded)),
                ),
                const SizedBox(height: 12),
                MoneyField(controller: amount, label: 'Số tiền kế hoạch', icon: Icons.payments_rounded),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: day,
                  decoration: InputDecoration(
                    labelText: r['kind'] == 'income' ? 'Ngày nhận' : 'Ngày chi',
                    prefixIcon: const Icon(Icons.event_rounded),
                  ),
                  items: [for (var d = 1; d <= 31; d++) DropdownMenuItem(value: d, child: Text('Ngày $d'))],
                  onChanged: (v) => set(() => day = v ?? day),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: note,
                  decoration: const InputDecoration(labelText: 'Ghi chú', prefixIcon: Icon(Icons.notes_rounded)),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (canReset)
            TextButton(onPressed: () => Navigator.pop(ctx, 'reset'), child: const Text('Theo cài đặt chung')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('Lưu')),
        ],
      ),
    ),
  );
  if (action == null || !context.mounted) return;
  if (action == 'reset') {
    await runAction(
      context,
      () => s.api.delete(s.api.f('recurring-expenses/${r['id']}/month'), query: period),
      success: 'Đã áp dụng cài đặt chung',
    );
    return;
  }
  await runAction(
    context,
    () => s.api.put(s.api.f('recurring-expenses/${r['id']}/month'), {
      ...period,
      'is_skipped': skipped,
      if (!skipped) ...{
        'name': name.text.trim(),
        'amount': parseMoney(amount.text),
        'day_of_month': day,
        'note': note.text.trim().isEmpty ? null : note.text.trim(),
      },
    }),
    success: 'Đã lưu riêng tháng ${s.monthNo}/${s.year}',
  );
}

/// Số tháng từ [from] đến [to] (tính cả hai đầu).
int _monthsBetween(DateTime from, DateTime to) => (to.year - from.year) * 12 + to.month - from.month + 1;

/// Thời hạn của khoản cố định: "Đến 03/2027 · còn 4 tháng" / "Đã kết thúc 03/2027".
String? _termLabel(dynamic r, DateTime current) {
  final end = DateTime.tryParse(r['end_period']?.toString() ?? '');
  if (end == null) return null;
  final left = _monthsBetween(current, end);
  return left <= 0 ? 'Đã kết thúc ${monthVn(end)}' : 'Đến ${monthVn(end)} · còn $left tháng';
}

/// Quản lý các khoản thu/chi cố định.
class RecurringScreen extends StatelessWidget {
  const RecurringScreen({super.key, this.kind = 'expense'});

  final String kind; // expense | income

  String get _label => kind == 'income' ? 'Thu' : 'Chi';

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(title: Text('$_label cố định hàng tháng')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Thêm khoản cố định',
        onPressed: () => showRecurringForm(context, kind: kind),
        child: const Icon(Icons.add_rounded),
      ),
      body: AsyncView(
        watchMonth: false,
        load: () => s.api.get(s.api.f('recurring-expenses/all'), query: {'kind': kind}),
        builder: (context, data, reload) {
          final list = List.from(data);
          if (list.isEmpty) {
            return ListView(
              children: [
                EmptyState(
                  kind == 'income' ? 'Chưa có khoản thu cố định (vd Lương)' : 'Chưa có khoản chi cố định',
                  icon: Icons.repeat_rounded,
                ),
              ],
            );
          }
          final now = DateTime(s.year, s.monthNo);
          bool ended(r) => r['end_period'] != null && DateTime.parse(r['end_period']).isBefore(now);
          final total = list.where((r) => !ended(r)).fold<double>(0, (t, r) => t + toNum(r['amount']));
          return ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    KV('Tổng mỗi tháng', money(total), bold: true, icon: Icons.repeat_rounded),
                    const SizedBox(height: 6),
                    Text(
                      'Sửa ở đây áp dụng từ tháng hiện tại trở đi; các tháng trước giữ nguyên. '
                      'Muốn sửa riêng một tháng: bấm ✎ trên checklist của tháng đó.',
                      style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Card(
                  child: Column(
                    children: [
                      for (var i = 0; i < list.length; i++) ...[
                        if (i > 0) const Divider(indent: 68),
                        _tile(context, list[i]),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _tile(BuildContext context, dynamic r) {
    final s = context.read<AppState>();
    final now = DateTime(s.year, s.monthNo);
    final stopped = r['end_period'] != null && DateTime.parse(r['end_period']).isBefore(now);
    final cat = r['category']?['name'];
    final cs = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      leading: IconBubble(categoryIcon(cat), color: stopped ? cs.outline : colorFor(cat), size: 42),
      title: Text(
        r['name'],
        style: TextStyle(fontWeight: FontWeight.w600, color: stopped ? cs.outline : null),
      ),
      subtitle: Wrap(
        spacing: 8,
        children: [
          IconText(Icons.event_rounded, 'Ngày ${r['day_of_month']}', size: 11),
          IconText(
            paymentMethodIcons[r['payment_method']] ?? Icons.wallet,
            r['credit_card']?['card_name'] ?? r['account']?['name'] ?? '',
            size: 11,
          ),
          if (r['end_period'] != null)
            IconText(
              stopped ? Icons.stop_circle_rounded : Icons.hourglass_bottom_rounded,
              _termLabel(r, now)!,
              size: 11,
              color: stopped ? AppColors.expense : null,
            ),
        ],
      ),
      trailing: Text(money(r['amount'], symbol: false), style: const TextStyle(fontWeight: FontWeight.w800)),
      onTap: () => showRecurringForm(context, existing: r, kind: kind),
    );
  }
}

Future<void> showRecurringForm(BuildContext context, {dynamic existing, String kind = 'expense'}) async {
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => _RecurringForm(existing: existing, kind: existing?['kind'] ?? kind),
    ),
  );
}

class _RecurringForm extends StatefulWidget {
  const _RecurringForm({this.existing, this.kind = 'expense'});

  final String kind;

  final dynamic existing;

  @override
  State<_RecurringForm> createState() => _RecurringFormState();
}

class _RecurringFormState extends State<_RecurringForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?['name'] ?? '');
  late final _amount = TextEditingController(text: moneyInput(widget.existing?['amount']));
  late final _note = TextEditingController(text: widget.existing?['note'] ?? '');
  late int? _categoryId = widget.existing?['category_id'];
  late String _method = widget.existing?['payment_method'] ?? 'bank';
  late int? _accountId = widget.existing?['financial_account_id'];
  late int? _cardId = widget.existing?['credit_card_id'];
  late int _day = widget.existing?['day_of_month'] ?? DateTime.now().day;
  late DateTime _start;
  DateTime? _end;
  final _months = TextEditingController();
  List _cats = [], _accounts = [], _cards = [];
  bool _loaded = false;

  bool get _isEdit => widget.existing != null;
  bool get _income => widget.kind == 'income';

  void _setEnd(DateTime? end) {
    _end = end;
    if (end != null) _months.text = '${_monthsBetween(_start, end)}';
  }

  @override
  void initState() {
    super.initState();
    final st = context.read<AppState>();
    final start = DateTime.tryParse(widget.existing?['start_period']?.toString() ?? '');
    _start = start != null ? DateTime(start.year, start.month) : DateTime(st.year, st.monthNo);
    final end = DateTime.tryParse(widget.existing?['end_period']?.toString() ?? '');
    _setEnd(end == null ? null : DateTime(end.year, end.month));
    final api = st.api;
    Future.wait([
          api.get(api.f('categories'), query: {'type': widget.kind}),
          api.get(api.f('accounts')),
          api.get(api.f('credit-cards')),
        ])
        .then((r) {
          if (!mounted) return;
          setState(() {
            _cats = r[0] as List;
            _accounts = r[1] as List;
            _cards = r[2] as List;
            _accountId ??= _accounts.isNotEmpty ? _accounts.first['id'] : null;
            _cardId ??= _cards.isNotEmpty ? _cards.first['id'] : null;
            _loaded = true;
          });
        })
        .catchError((e) {
          if (mounted) showError(context, e);
        });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final s = context.read<AppState>();
    final body = {
      'name': _name.text.trim(),
      'category_id': _categoryId,
      'amount': parseMoney(_amount.text),
      'payment_method': _method,
      'financial_account_id': _method == 'credit_card' || _method == 'other' ? null : _accountId,
      'credit_card_id': _method == 'credit_card' ? _cardId : null,
      'day_of_month': _day,
      'note': _note.text.trim().isEmpty ? null : _note.text.trim(),
      if (!_isEdit) 'kind': widget.kind,
      if (!_isEdit) 'start_year': s.year,
      if (!_isEdit) 'start_month': s.monthNo,
      'end_year': _end?.year,
      'end_month': _end?.month,
    };
    final r = await runAction(
      context,
      () => _isEdit
          ? s.api.put(s.api.f('recurring-expenses/${widget.existing['id']}'), body)
          : s.api.post(s.api.f('recurring-expenses'), body),
      success: 'Đã lưu',
    );
    if (r != null && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final stopped = _end != null && _end!.isBefore(DateTime(s.year, s.monthNo));
    return Scaffold(
      appBar: AppBar(
        title: Text('${_isEdit ? 'Sửa' : 'Thêm'} ${_income ? 'thu' : 'chi'} cố định'),
        actions: [
          if (_isEdit && !stopped)
            IconButton(
              tooltip: 'Ngừng từ tháng ${s.monthNo}/${s.year}',
              icon: const Icon(Icons.stop_circle_outlined),
              onPressed: () async {
                final ok = await confirm(
                  context,
                  'Ngừng khoản cố định?',
                  'Không áp dụng từ tháng ${s.monthNo}/${s.year} trở đi. Các tháng trước giữ nguyên.',
                  ok: 'Ngừng',
                );
                if (!ok || !context.mounted) return;
                final r = await runAction(
                  context,
                  () => s.api.post(s.api.f('recurring-expenses/${widget.existing['id']}/stop'), {
                    'year': s.year,
                    'month': s.monthNo,
                  }),
                );
                if (r != null && context.mounted) Navigator.pop(context);
              },
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: _loaded ? _save : null,
            icon: const Icon(Icons.check_rounded),
            label: const Text('Lưu'),
          ),
        ),
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  TextFormField(
                    controller: _name,
                    decoration: InputDecoration(
                      labelText: _income ? 'Tên (vd: Lương, Cho thuê nhà)' : 'Tên (vd: Internet, Học phí)',
                      prefixIcon: const Icon(Icons.label_rounded),
                    ),
                    validator: (v) => (v ?? '').trim().isEmpty ? 'Bắt buộc' : null,
                  ),
                  MoneyField(controller: _amount, label: 'Số tiền mỗi tháng', icon: Icons.repeat_rounded),
                  DropdownButtonFormField<int>(
                    initialValue: _cats.any((c) => c['id'] == _categoryId) ? _categoryId : null,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Danh mục', prefixIcon: Icon(Icons.category_rounded)),
                    items: [
                      for (final c in _cats)
                        DropdownMenuItem(
                          value: c['id'] as int,
                          child: Row(
                            children: [
                              Icon(categoryIcon(c['name']), size: 18, color: colorFor(c['name'])),
                              const SizedBox(width: 8),
                              Text(c['name']),
                            ],
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() => _categoryId = v),
                    validator: (v) => v == null ? 'Chọn danh mục' : null,
                  ),
                  DropdownButtonFormField<int>(
                    initialValue: _day,
                    decoration: InputDecoration(
                      labelText: _income ? 'Ngày nhận trong tháng' : 'Ngày chi trong tháng',
                      prefixIcon: const Icon(Icons.event_rounded),
                    ),
                    menuMaxHeight: 320,
                    items: [for (var d = 1; d <= 31; d++) DropdownMenuItem(value: d, child: Text('Ngày $d'))],
                    onChanged: (v) => setState(() => _day = v!),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: const Icon(Icons.hourglass_bottom_rounded),
                    title: const Text('Có thời hạn'),
                    subtitle: Text(
                      _end == null
                          ? 'Không thời hạn — áp dụng hàng tháng đến khi ngừng'
                          : 'Từ ${monthVn(_start)} đến ${monthVn(_end)} · ${_monthsBetween(_start, _end!)} tháng',
                    ),
                    value: _end != null,
                    onChanged: (v) => setState(() => _setEnd(v ? DateTime(_start.year, _start.month + 11) : null)),
                  ),
                  if (_end != null)
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _months,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            decoration: const InputDecoration(labelText: 'Số tháng', suffixText: 'tháng'),
                            onChanged: (v) {
                              final n = int.tryParse(v) ?? 0;
                              if (n > 0 && n <= 600) setState(() => _end = DateTime(_start.year, _start.month + n - 1));
                            },
                            validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1 ? 'Ít nhất 1 tháng' : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: DropdownButtonFormField<DateTime>(
                            key: ValueKey('end-$_end'),
                            initialValue: _end,
                            decoration: const InputDecoration(labelText: 'Đến tháng'),
                            menuMaxHeight: 320,
                            items: [
                              for (
                                var i = 0;
                                i < 120 || DateTime(_start.year, _start.month + i - 1).isBefore(_end!);
                                i++
                              )
                                DropdownMenuItem(
                                  value: DateTime(_start.year, _start.month + i),
                                  child: Text(monthVn(DateTime(_start.year, _start.month + i))),
                                ),
                            ],
                            onChanged: (v) => setState(() => _setEnd(v)),
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final m in ['cash', 'bank', 'ewallet', if (!_income) 'credit_card'])
                        ChoiceChip(
                          avatar: Icon(paymentMethodIcons[m], size: 18),
                          label: Text(paymentMethodLabels[m]!),
                          selected: _method == m,
                          onSelected: (_) => setState(() => _method = m),
                        ),
                    ],
                  ),
                  if (_method == 'credit_card')
                    DropdownButtonFormField<int>(
                      initialValue: _cards.any((c) => c['id'] == _cardId) ? _cardId : null,
                      decoration: const InputDecoration(labelText: 'Thẻ', prefixIcon: Icon(Icons.credit_card_rounded)),
                      items: [
                        for (final c in _cards) DropdownMenuItem(value: c['id'] as int, child: Text(c['card_name'])),
                      ],
                      onChanged: (v) => setState(() => _cardId = v),
                      validator: (v) => v == null ? 'Chọn thẻ' : null,
                    )
                  else
                    DropdownButtonFormField<int>(
                      initialValue: _accounts.any((a) => a['id'] == _accountId) ? _accountId : null,
                      decoration: InputDecoration(
                        labelText: 'Tài khoản',
                        prefixIcon: Icon(paymentMethodIcons[_method]),
                      ),
                      items: [
                        for (final a in _accounts) DropdownMenuItem(value: a['id'] as int, child: Text(a['name'])),
                      ],
                      onChanged: (v) => setState(() => _accountId = v),
                      validator: (v) => v == null ? 'Chọn tài khoản' : null,
                    ),
                  TextFormField(
                    controller: _note,
                    decoration: const InputDecoration(labelText: 'Ghi chú', prefixIcon: Icon(Icons.notes_rounded)),
                  ),
                  const SizedBox(height: 12),
                  InfoNote(
                    _income
                        ? 'Số tiền được cộng vào Kế hoạch thu mỗi tháng. Mỗi tháng tích ✓ khi đã nhận để ghi nhận Thực tế.'
                        : 'Số tiền được cộng vào Kế hoạch chi mỗi tháng. Mỗi tháng tích ✓ khi đã chi để ghi nhận Thực tế.',
                  ),
                ],
              ),
            ),
    );
  }
}
