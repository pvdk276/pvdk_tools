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

/// Nhãn theo loại khoản cố định.
const recurringKindLabels = {'expense': 'Chi', 'income': 'Thu', 'card': 'Thẻ', 'loan': 'Vay', 'saving': 'Tích lũy'};

/// Thẻ / vay / tích lũy: gắn với đối tượng, tích ✓ ghi giao dịch thật.
bool isTargetKind(String? k) => k == 'card' || k == 'loan' || k == 'saving';

String _doneLabel(String? k) => switch (k) {
  'income' => 'Đã nhận',
  'card' => 'Đã thanh toán thẻ',
  'loan' => 'Đã trả',
  'saving' => 'Đã gửi',
  _ => 'Đã thanh toán',
};

String? _targetName(dynamic r) => switch (r['kind']) {
  'card' => r['credit_card']?['card_name'],
  'loan' => r['liability']?['name'],
  'saving' => r['asset']?['name'],
  _ => null,
};

IconData kindIcon(String? k) => switch (k) {
  'income' => Icons.south_west_rounded,
  'card' => Icons.credit_card_rounded,
  'loan' => Icons.account_balance_rounded,
  'saving' => Icons.savings_rounded,
  _ => Icons.north_east_rounded,
};

/// Checklist thu/chi cố định của tháng (tab Kế hoạch → Chi / Thu, phần trên).
class RecurringChecklist extends StatelessWidget {
  const RecurringChecklist(this.data, {super.key});

  final dynamic data;

  String get _kind => data['kind'] ?? 'expense';
  bool get _income => _kind == 'income';

  @override
  Widget build(BuildContext context) {
    final items = List.from(data['items']);
    final active = items.where((r) => r['is_skipped'] != true).length;
    final cs = Theme.of(context).colorScheme;
    return SectionCard(
      title: '${recurringKindLabels[_kind]} cố định',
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
            tooltip: 'Quản lý ${recurringKindLabels[_kind]!.toLowerCase()} cố định',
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
              child: Text(switch (_kind) {
                'income' => 'Chưa có. Bấm ⚙ để thêm khoản thu hàng tháng (vd Lương).',
                'card' => 'Chưa có. Bấm ⚙ để thêm khoản thanh toán thẻ hàng tháng.',
                'loan' => 'Chưa có. Bấm ⚙ để thêm khoản trả vay hàng tháng.',
                'saving' => 'Chưa có. Bấm ⚙ để thêm khoản gửi tích lũy hàng tháng.',
                _ => 'Chưa có. Khi thêm khoản chi, tích "Chi cố định hàng tháng" hoặc bấm ⚙ để thêm.',
              }, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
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
                        '${_doneLabel(_kind)} ${money(data['paid_total'])}',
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
      onTap: skipped ? () => _setSkipped(context, r, false) : () => _toggle(context, r),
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
                      if ((r['entries_count'] ?? 0) > 1)
                        IconText(Icons.account_tree_rounded, '${r['entries_count']} giao dịch', size: 11),
                      if (!paid && r['entered'] == true)
                        IconText(
                          Icons.pending_actions_rounded,
                          _income ? 'Đã ghi nhận, chưa nhận' : 'Đã ghi nhận, chưa thanh toán',
                          size: 11,
                          color: AppColors.warning,
                        ),
                      if (_targetName(r) != null) IconText(kindIcon(r['kind']), _targetName(r)!, size: 11),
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
            PlanActualAmounts(
              planned: r['amount'],
              actual: r['entered'] == true ? r['actual'] : null,
              done: paid,
              expense: !_income,
            ),
            PopupMenuButton<String>(
              tooltip: 'Tuỳ chọn tháng này',
              icon: const Icon(Icons.more_vert_rounded, size: 20),
              padding: EdgeInsets.zero,
              onSelected: (v) => switch (v) {
                'skip' => _setSkipped(context, r, true),
                'restore' => _setSkipped(context, r, false),
                _ => _editMonth(context, r, data['is_past'] == true),
              },
              itemBuilder: (_) => [
                if (skipped)
                  const PopupMenuItem(
                    value: 'restore',
                    child: ListTile(leading: Icon(Icons.restore_rounded), title: Text('Khôi phục tháng này')),
                  )
                else
                  PopupMenuItem(
                    value: 'skip',
                    enabled: !paid,
                    child: const ListTile(leading: Icon(Icons.block_rounded), title: Text('Bỏ qua tháng này')),
                  ),
                const PopupMenuItem(
                  value: 'edit',
                  child: ListTile(leading: Icon(Icons.edit_calendar_rounded), title: Text('Sửa riêng tháng này')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggle(BuildContext context, dynamic r) async {
    final s = context.read<AppState>();
    if (_income || isTargetKind(_kind)) return _toggleIncome(context, r);
    if (r['paid'] == true) {
      final ok = await confirm(
        context,
        'Bỏ đánh dấu đã thanh toán?',
        'Hoàn lại các giao dịch được thanh toán khi tích mục này (Còn lại, số dư tài khoản). '
            'Giao dịch con đã tích riêng giữ nguyên; khoản chi vẫn được lưu.',
        ok: 'Bỏ đánh dấu',
      );
      if (!ok || !context.mounted) return;
      await runAction(
        context,
        () => s.api.post(s.api.f('recurring-expenses/${r['id']}/unpay'), {'year': s.year, 'month': s.monthNo}),
      );
      return;
    }
    if (r['entered'] == true && (r['pending_count'] ?? 0) == 0) {
      // Các giao dịch con đã thanh toán riêng: chỉ đánh dấu hoàn tất mục cha.
      final ok = await confirm(
        context,
        'Hoàn tất "${r['name']}"?',
        'Các giao dịch đã ghi nhận (${money(r['actual'])}) đều đã thanh toán. Đánh dấu khoản cố định này đã thanh toán.',
        ok: 'Đã thanh toán',
      );
      if (!ok || !context.mounted) return;
      await runAction(
        context,
        () => s.api.post(s.api.f('recurring-expenses/${r['id']}/pay'), {'year': s.year, 'month': s.monthNo}),
      );
      return;
    }
    final entered = r['transaction'];
    final many = (r['pending_count'] ?? 0) > 1;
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
        if (many)
          InfoNote('Thanh toán ${r['pending_count']} giao dịch đang chờ của khoản này.')
        else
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
        if (!many) 'amount': parseMoney(amount.text),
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
        'Bỏ đánh dấu ${_doneLabel(_kind).toLowerCase()}?',
        _income
            ? 'Bỏ xác nhận các khoản được nhận khi tích mục này (số đã ghi nhận vẫn giữ). Khoản tích riêng giữ nguyên.'
            : 'Giao dịch "${r['name']}" của tháng này sẽ bị hủy, số dư tài khoản được hoàn lại.',
        ok: 'Bỏ đánh dấu',
      );
      if (!ok || !context.mounted) return;
      await runAction(context, () => s.api.post(s.api.f('recurring-expenses/${r['id']}/unpay'), period));
      return;
    }
    if (_income && r['entered'] == true && (r['pending_count'] ?? 0) == 0) {
      final ok = await confirm(
        context,
        'Hoàn tất "${r['name']}"?',
        'Các khoản đã ghi nhận (${money(r['actual'])}) đều đã nhận. Đánh dấu khoản thu cố định này đã nhận.',
        ok: 'Đã nhận',
      );
      if (!ok || !context.mounted) return;
      await runAction(context, () => s.api.post(s.api.f('recurring-expenses/${r['id']}/pay'), period));
      return;
    }
    final amount = TextEditingController(text: moneyInput(r['transaction']?['amount'] ?? r['amount']));
    var date = DateTime.parse(r['transaction']?['transaction_date'] ?? r['due_date']);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          icon: Icon(kindIcon(_kind), color: _income ? AppColors.income : AppColors.expense),
          title: Text('${_doneLabel(_kind)} ${r['name']}?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_targetName(r) != null) KV(recurringKindLabels[_kind]!, _targetName(r)!, icon: kindIcon(_kind)),
              if (r['account'] != null)
                KV(
                  _income ? 'Vào tài khoản' : 'Từ tài khoản',
                  r['account']['name'],
                  icon: Icons.account_balance_wallet_rounded,
                ),
              MoneyField(
                controller: amount,
                label: _income ? 'Số tiền thực nhận' : 'Số tiền thực tế',
                icon: Icons.payments_rounded,
              ),
              DateField(
                label: _income ? 'Ngày nhận' : 'Ngày thực hiện',
                value: date,
                onChanged: (d) => set(() => date = d),
              ),
              if (_kind == 'loan')
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: InfoNote('Lãi, phí lấy theo kỳ chưa trả gần nhất của lịch vay; phần còn lại trừ vào gốc.'),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(_doneLabel(_kind))),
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
      success: '${_doneLabel(_kind)} ${r['name']}',
    );
  }
}

/// Bỏ qua / khôi phục một khoản kế hoạch trong tháng đang xem (các tháng khác giữ nguyên).
Future<void> _setSkipped(BuildContext context, dynamic r, bool skip) async {
  final s = context.read<AppState>();
  if (skip && r['entered'] == true) {
    final ok = await confirm(
      context,
      'Bỏ qua "${r['name']}" tháng này?',
      'Khoản này đã có giao dịch ghi nhận (${money(r['actual'])}). Giao dịch vẫn giữ, chỉ bỏ khỏi kế hoạch tháng.',
      ok: 'Bỏ qua',
    );
    if (!ok || !context.mounted) return;
  }
  await runAction(
    context,
    () => s.api.put(s.api.f('recurring-expenses/${r['id']}/month'), {
      'year': s.year,
      'month': s.monthNo,
      'is_skipped': skip,
    }),
    success: skip ? 'Đã bỏ qua ${r['name']} tháng ${s.monthNo}' : 'Đã khôi phục ${r['name']}',
  );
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

  String get _label => recurringKindLabels[kind] ?? 'Chi';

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
                  kind == 'income'
                      ? 'Chưa có khoản thu cố định (vd Lương)'
                      : 'Chưa có khoản ${_label.toLowerCase()} cố định',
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
            isTargetKind(r['kind'])
                ? '${_targetName(r) ?? ''} ← ${r['account']?['name'] ?? ''}'
                : (r['credit_card']?['card_name'] ?? r['account']?['name'] ?? ''),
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
  late int? _loanId = widget.existing?['liability_id'];
  late int? _assetId = widget.existing?['asset_id'];
  List _loans = [], _assets = [];
  late int _day = widget.existing?['day_of_month'] ?? DateTime.now().day;
  late DateTime _start;
  DateTime? _end;
  final _months = TextEditingController();
  List _cats = [], _accounts = [], _cards = [];
  bool _loaded = false;

  bool get _isEdit => widget.existing != null;
  bool get _income => widget.kind == 'income';
  bool get _target => isTargetKind(widget.kind);
  String get _label => recurringKindLabels[widget.kind] ?? 'Chi';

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
          widget.kind == 'loan' ? api.get(api.f('loans')) : Future.value([]),
          widget.kind == 'saving' ? api.get(api.f('assets'), query: {'status': 'holding'}) : Future.value({'data': []}),
        ])
        .then((r) {
          if (!mounted) return;
          setState(() {
            _cats = r[0] as List;
            _accounts = r[1] as List;
            _cards = r[2] as List;
            _loans = List.from(r[3] as List).where((l) => l['status'] != 'settled' && l['status'] != 'closed').toList();
            _assets = List.from((r[4] as Map)['data']);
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
      'category_id': _target ? null : _categoryId,
      'amount': parseMoney(_amount.text),
      'payment_method': _target ? 'bank' : _method,
      'financial_account_id': !_target && (_method == 'credit_card' || _method == 'other') ? null : _accountId,
      'credit_card_id': (_target ? widget.kind == 'card' : _method == 'credit_card') ? _cardId : null,
      if (widget.kind == 'loan') 'liability_id': _loanId,
      if (widget.kind == 'saving') 'asset_id': _assetId,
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

  /// Đối tượng của khoản cố định: thẻ / khoản vay / tài sản tích lũy.
  Widget _targetField() {
    final (List list, int? value, String label, IconData icon, String Function(dynamic) name) = switch (widget.kind) {
      'card' => (_cards, _cardId, 'Thẻ tín dụng', Icons.credit_card_rounded, (c) => c['card_name']),
      'loan' => (_loans, _loanId, 'Khoản vay', Icons.account_balance_rounded, (l) => l['name']),
      _ => (_assets, _assetId, 'Tài sản tích lũy (gửi vào)', Icons.savings_rounded, (a) => a['name']),
    };
    return DropdownButtonFormField<int>(
      initialValue: list.any((e) => e['id'] == value) ? value : null,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon),
        helperText: list.isEmpty
            ? 'Chưa có — thêm ở mục ${widget.kind == 'card'
                  ? 'Thẻ'
                  : widget.kind == 'loan'
                  ? 'Vay'
                  : 'Tài sản'} trước'
            : null,
      ),
      items: [for (final e in list) DropdownMenuItem(value: e['id'] as int, child: Text(name(e)))],
      onChanged: (v) => setState(() {
        switch (widget.kind) {
          case 'card':
            _cardId = v;
          case 'loan':
            _loanId = v;
          default:
            _assetId = v;
        }
      }),
      validator: (v) => v == null ? 'Chọn ${label.toLowerCase()}' : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final stopped = _end != null && _end!.isBefore(DateTime(s.year, s.monthNo));
    return Scaffold(
      appBar: AppBar(
        title: Text('${_isEdit ? 'Sửa' : 'Thêm'} ${_label.toLowerCase()} cố định'),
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
                      labelText: switch (widget.kind) {
                        'income' => 'Tên (vd: Lương, Cho thuê nhà)',
                        'card' => 'Tên (vd: Thanh toán thẻ Visa)',
                        'loan' => 'Tên (vd: Trả góp nhà)',
                        'saving' => 'Tên (vd: Gửi tiết kiệm hàng tháng)',
                        _ => 'Tên (vd: Internet, Học phí)',
                      },
                      prefixIcon: const Icon(Icons.label_rounded),
                    ),
                    validator: (v) => (v ?? '').trim().isEmpty ? 'Bắt buộc' : null,
                  ),
                  MoneyField(controller: _amount, label: 'Số tiền mỗi tháng', icon: Icons.repeat_rounded),
                  if (_target) _targetField(),
                  if (!_target)
                    DropdownButtonFormField<int>(
                      initialValue: _cats.any((c) => c['id'] == _categoryId) ? _categoryId : null,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Danh mục',
                        prefixIcon: Icon(Icons.category_rounded),
                      ),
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
                      labelText: _income
                          ? 'Ngày nhận trong tháng'
                          : (_target ? 'Ngày thực hiện trong tháng' : 'Ngày chi trong tháng'),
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
                  if (!_target)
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
                  if (!_target && _method == 'credit_card')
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
                        labelText: _target ? 'Trả từ tài khoản' : 'Tài khoản',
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
                  InfoNote(switch (widget.kind) {
                    'income' =>
                      'Số tiền được cộng vào Kế hoạch thu mỗi tháng. Mỗi tháng tích ✓ khi đã nhận để ghi nhận Thực tế.',
                    'card' => 'Kế hoạch thanh toán thẻ mỗi tháng. Tích ✓ sẽ ghi thanh toán thẻ thật (trừ tài khoản, giảm dư nợ thẻ).',
                    'loan' => 'Kế hoạch trả vay mỗi tháng. Tích ✓ sẽ ghi trả kỳ vay thật theo lịch (trừ tài khoản, giảm dư nợ).',
                    'saving' =>
                      'Kế hoạch gửi tích lũy mỗi tháng. Tích ✓ sẽ chuyển tiền từ tài khoản vào tài sản tích lũy.',
                    _ =>
                      'Số tiền được cộng vào Kế hoạch chi mỗi tháng. Mỗi tháng tích ✓ khi đã chi để ghi nhận Thực tế.',
                  }),
                ],
              ),
            ),
    );
  }
}

String _monthLabel(AppState s) => '${s.monthNo.toString().padLeft(2, '0')}/${s.year}';

/// Sửa kế hoạch Còn lại cuối tháng (kể cả tháng trước). Để trống = tự tính. Các tháng sau lấy số này làm đầu kỳ.
Future<void> editRemainingPlan(BuildContext context, dynamic plan) async {
  final s = context.read<AppState>();
  final ctrl = TextEditingController(text: moneyInput(plan['planned_input']));
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.flag_rounded),
      title: Text('Kế hoạch Còn lại ${_monthLabel(s)}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          KV('Tự tính', money(plan['computed'] ?? plan['planned']), icon: Icons.calculate_rounded),
          MoneyField(
            controller: ctrl,
            label: 'Còn lại kế hoạch cuối tháng',
            required: false,
            icon: Icons.flag_rounded,
            helper: 'Để trống = tự tính',
          ),
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: InfoNote('Số này làm Còn lại đầu tháng cho kế hoạch các tháng tiếp theo.'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Lưu')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  await runAction(
    context,
    () => s.api.put(s.api.f('remaining/plan'), {
      'year': s.year,
      'month': s.monthNo,
      'planned_amount': parseMoney(ctrl.text),
    }),
  );
}

/// Sửa tích lũy của tháng (kể cả tháng trước): kế hoạch cuối tháng và/hoặc thực tế nhập tay.
Future<void> editAccumulation(BuildContext context, dynamic a) async {
  final s = context.read<AppState>();
  final planned = TextEditingController(text: moneyInput(a['planned_input']));
  final actual = TextEditingController(text: moneyInput(a['actual_input']));
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      icon: const IconBubble(Icons.diamond_rounded, color: Color(0xFFF59E0B), size: 48),
      title: Text('Tích lũy ${_monthLabel(s)}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          MoneyField(
            controller: planned,
            label: 'Kế hoạch cuối tháng',
            required: false,
            icon: Icons.flag_rounded,
            helper: 'Để trống = tự tính: đầu tháng + gửi cố định = ${money(a['computed'])}',
          ),
          MoneyField(
            controller: actual,
            label: 'Thực tế cuối tháng (nhập tay)',
            required: false,
            icon: Icons.check_circle_outline_rounded,
            helper: 'Để trống = tổng tài sản tích lũy: ${money(a['assets_total'])}',
          ),
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: InfoNote('Kế hoạch cuối tháng này làm đầu tháng cho kế hoạch các tháng tiếp theo.'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Lưu')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  await runAction(
    context,
    () => s.api.put(s.api.f('accumulation'), {
      'year': s.year,
      'month': s.monthNo,
      'planned_amount': parseMoney(planned.text),
      'actual_amount': parseMoney(actual.text),
    }),
  );
}

/// Hai cột rõ ràng: Kế hoạch / Thực tế (thực tế = số đã ghi nhận; chưa có thì "—").
class PlanActualAmounts extends StatelessWidget {
  const PlanActualAmounts({super.key, required this.planned, this.actual, this.done = false, this.expense = true});

  final dynamic planned;
  final dynamic actual;
  final bool done;
  final bool expense;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final a = actual == null ? null : toNum(actual);
    final over = a != null && expense && a > toNum(planned) + 0.5;
    Widget line(String label, String value, {Color? color, bool bold = false}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant)),
        const SizedBox(width: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: bold ? 14 : 12,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        line('KH', money(planned, symbol: false), color: cs.onSurfaceVariant),
        line(
          'TT',
          a == null ? '—' : money(a, symbol: false),
          bold: true,
          color: a == null ? cs.outline : (over ? AppColors.expense : (done ? AppColors.income : null)),
        ),
      ],
    );
  }
}
