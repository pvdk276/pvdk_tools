import 'package:flutter/material.dart';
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
                        : 'Nhập số thu dự kiến cho từng danh mục trong tháng.',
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

/// Checklist chi cố định của tháng (dùng trong tab Ngân sách → Chi).
class RecurringChecklist extends StatelessWidget {
  const RecurringChecklist(this.data, {super.key});

  final dynamic data;

  @override
  Widget build(BuildContext context) {
    final items = List.from(data['items']);
    final active = items.where((r) => r['is_skipped'] != true).length;
    final cs = Theme.of(context).colorScheme;
    return SectionCard(
      title: 'Chi cố định',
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
            tooltip: 'Quản lý chi cố định',
            icon: const Icon(Icons.settings_rounded, size: 20),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RecurringScreen())),
          ),
        ],
      ),
      child: items.isEmpty
          ? Padding(
              padding: const EdgeInsets.only(right: 8, bottom: 8),
              child: Text(
                'Chưa có. Khi thêm khoản chi, tích "Chi cố định hàng tháng" hoặc bấm ⚙ để thêm.',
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
                        'Đã thanh toán ${money(data['paid_total'])}',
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
                  decoration: const InputDecoration(labelText: 'Ngày chi', prefixIcon: Icon(Icons.event_rounded)),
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

/// Quản lý các khoản chi cố định.
class RecurringScreen extends StatelessWidget {
  const RecurringScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('Chi cố định hàng tháng')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Thêm khoản cố định',
        onPressed: () => showRecurringForm(context),
        child: const Icon(Icons.add_rounded),
      ),
      body: AsyncView(
        watchMonth: false,
        load: () => s.api.get(s.api.f('recurring-expenses/all')),
        builder: (context, data, reload) {
          final list = List.from(data);
          if (list.isEmpty) {
            return ListView(children: const [EmptyState('Chưa có khoản cố định', icon: Icons.repeat_rounded)]);
          }
          final total = list.where((r) => r['end_period'] == null).fold<double>(0, (t, r) => t + toNum(r['amount']));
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
    final stopped = r['end_period'] != null;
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
          if (stopped)
            IconText(
              Icons.stop_circle_rounded,
              'Ngừng sau ${monthVn(r['end_period'])}',
              size: 11,
              color: AppColors.expense,
            ),
        ],
      ),
      trailing: Text(money(r['amount'], symbol: false), style: const TextStyle(fontWeight: FontWeight.w800)),
      onTap: () => showRecurringForm(context, existing: r),
    );
  }
}

Future<void> showRecurringForm(BuildContext context, {dynamic existing}) async {
  await Navigator.push(context, MaterialPageRoute(builder: (_) => _RecurringForm(existing: existing)));
}

class _RecurringForm extends StatefulWidget {
  const _RecurringForm({this.existing});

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
  List _cats = [], _accounts = [], _cards = [];
  bool _loaded = false;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final api = context.read<AppState>().api;
    Future.wait([
          api.get(api.f('categories'), query: {'type': 'expense'}),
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
      if (!_isEdit) 'start_year': s.year,
      if (!_isEdit) 'start_month': s.monthNo,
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
    final stopped = widget.existing?['end_period'] != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Sửa chi cố định' : 'Chi cố định mới'),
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
                    decoration: const InputDecoration(
                      labelText: 'Tên (vd: Internet, Học phí)',
                      prefixIcon: Icon(Icons.label_rounded),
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
                    decoration: const InputDecoration(
                      labelText: 'Ngày chi trong tháng',
                      prefixIcon: Icon(Icons.event_rounded),
                    ),
                    menuMaxHeight: 320,
                    items: [for (var d = 1; d <= 31; d++) DropdownMenuItem(value: d, child: Text('Ngày $d'))],
                    onChanged: (v) => setState(() => _day = v!),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final m in ['cash', 'bank', 'ewallet', 'credit_card'])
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
                  const InfoNote(
                    'Số tiền được cộng vào Dự kiến mỗi tháng. Mỗi tháng tích ✓ khi đã chi để ghi nhận Thực tế.',
                  ),
                ],
              ),
            ),
    );
  }
}
