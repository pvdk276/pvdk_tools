import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
      body: ContentWidth(
        child: _loading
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
const recurringKindLabels = {'expense': 'Chi', 'income': 'Thu', 'card': 'Thẻ', 'saving': 'Tích lũy'};

/// Gắn với đối tượng: thẻ (kế hoạch thẻ hàng tháng) / tích lũy (gửi vào tài sản). Vay theo lịch trả nợ.
bool isTargetKind(String? k) => k == 'card' || k == 'saving';

String _doneLabel(String? k) => switch (k) {
  'income' => 'Đã nhận',
  'saving' => 'Đã gửi',
  _ => 'Đã thanh toán',
};

String? _targetName(dynamic r) => switch (r['kind']) {
  'card' => r['credit_card']?['card_name'],
  'saving' => r['asset']?['name'],
  _ => transferTargetName(r),
};

/// Khoản chi cố định là chuyển tiền: "→ nơi nhận".
String? transferTargetName(dynamic r) {
  if (r['to_credit_card'] != null) return '→ thẻ ${r['to_credit_card']['card_name']}';
  if (r['to_account'] != null) return '→ ${r['to_account']['name']}';
  return null;
}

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

  /// Sửa nhanh KH / TT: khoản thu/chi cố định (thực tế là giao dịch thu/chi).
  bool get _amountsEditable => _kind == 'expense' || _kind == 'income';

  @override
  Widget build(BuildContext context) {
    final items = List.from(data['items']);
    final active = items.where((r) => r['is_skipped'] != true).length;
    return PlanSection(
      title: '${recurringKindLabels[_kind]} cố định',
      icon: Icons.repeat_rounded,
      badge: items.isEmpty ? null : '${data['paid_count']}/$active',
      actual: items.isEmpty ? null : data['paid_total'],
      planned: items.isEmpty ? null : data['planned_total'],
      actions: [
        IconButton(
          tooltip: 'Quản lý ${recurringKindLabels[_kind]!.toLowerCase()} cố định',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.settings_rounded, size: 20),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => RecurringScreen(kind: data['kind'] ?? 'expense')),
          ),
        ),
      ],
      empty: switch (_kind) {
        'income' => 'Chưa có. Bấm ⚙ để thêm khoản thu hàng tháng (vd Lương).',
        'card' => 'Chưa có. Bấm ⚙ để thêm kế hoạch thẻ hàng tháng.',
        'saving' => 'Chưa có. Bấm ⚙ để thêm khoản gửi tích lũy hàng tháng.',
        _ => 'Chưa có. Khi thêm khoản chi, tích "Chi cố định hàng tháng" hoặc bấm ⚙ để thêm.',
      },
      children: [for (final r in items) _item(context, r)],
    );
  }

  Widget _item(BuildContext context, dynamic r) {
    final paid = r['paid'] == true;
    final skipped = r['is_skipped'] == true;
    final dim = paid || skipped;
    final cs = Theme.of(context).colorScheme;
    final overdue = !dim && DateTime.parse(r['due_date']).isBefore(DateUtils.dateOnly(DateTime.now()));
    final s = context.read<AppState>();
    final term = r['end_period'] != null ? _termLabel(r, DateTime(s.year, s.monthNo)) : null;
    return InkWell(
      onTap: skipped ? () => _setSkipped(context, r, false) : () => _toggle(context, r),
      onLongPress: () => _editMonth(context, r, data['is_past'] == true),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 0, 8),
        child: Row(
          children: [
            PlanCheck(
              done: paid,
              skipped: skipped,
              overdue: overdue,
              onTap: skipped ? null : () => _toggle(context, r),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NameWithAssignee(
                    r['name'] ?? '',
                    assigneeId: r['assignee_id'],
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      decoration: skipped ? TextDecoration.lineThrough : null,
                      color: skipped ? cs.onSurfaceVariant : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  planMeta(context, [
                    (
                      overdue
                          ? 'Quá hạn ${dateVn(r['due_date']).substring(0, 5)}'
                          : 'Ngày ${dateVn(r['due_date']).substring(0, 5)}',
                      overdue ? AppColors.expense : null,
                    ),
                    if (skipped) ('Bỏ qua tháng này', cs.outline),
                    if (!paid && !skipped && r['entered'] == true)
                      (_income ? 'Đã ghi nhận, chưa nhận' : 'Đã ghi nhận, chưa trả', AppColors.warning),
                    if ((r['entries_count'] ?? 0) > 1) ('${r['entries_count']} giao dịch', null),
                    // Bên nhận của chuyển tiền cố định (tab Thu): "← từ người chuyển".
                    if (r['transfer_side'] == 'in')
                      ('← từ ${s.memberName(r['sender_id']) ?? 'thành viên'}', null)
                    else if (_targetName(r) != null)
                      (_targetName(r)!, null),
                    if (!skipped && r['is_custom'] == true) ('Sửa riêng', cs.primary),
                    if ((r['details'] as List?)?.isNotEmpty ?? false)
                      ('${(r['details'] as List).length} chi tiết', null),
                    if (term != null) (term, null),
                  ]),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (skipped)
              Text(
                money(r['amount'], symbol: false),
                style: TextStyle(color: cs.outline, decoration: TextDecoration.lineThrough),
              )
            else
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: _amountsEditable ? () => editPlanAmounts(context, r, kind: _kind, recurring: true) : null,
                child: PlanActualAmounts(
                  planned: r['amount'],
                  actual: r['entered'] == true ? r['actual'] : null,
                  done: paid,
                  expense: !_income,
                ),
              ),
            PopupMenuButton<String>(
              tooltip: 'Tuỳ chọn tháng này',
              icon: Icon(Icons.more_vert_rounded, size: 20, color: cs.onSurfaceVariant),
              padding: EdgeInsets.zero,
              onSelected: (v) => switch (v) {
                'skip' => _setSkipped(context, r, true),
                'restore' => _setSkipped(context, r, false),
                'amounts' => editPlanAmounts(context, r, kind: _kind, recurring: true),
                _ => _editMonth(context, r, data['is_past'] == true),
              },
              itemBuilder: (_) => [
                if (!skipped && _amountsEditable)
                  const PopupMenuItem(
                    value: 'amounts',
                    child: ListTile(leading: Icon(Icons.edit_rounded), title: Text('Sửa kế hoạch / thực tế')),
                  ),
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

  Future<void> _toggle(BuildContext context, dynamic r) => toggleRecurring(context, r, _kind);
}

/// Tích / bỏ tích một khoản cố định của tháng (dùng chung cho màn Kế hoạch và Giao dịch).
/// Mục cha đã có mục con: thực tế = tổng các mục con, không sửa số ở đây.
Future<void> toggleRecurring(BuildContext context, dynamic r, String kind) async {
  final s = context.read<AppState>();
  // Chuyển tiền cố định (cả bên nhận hiện ở tab Thu): tích = chuyển, tạo cả chi và thu.
  if (r['is_transfer'] == true) {
    // Chỉ người chuyển được tích / bỏ tích (tích = trừ tiền tài khoản của người chuyển).
    final sender = r['transfer_side'] == 'in' ? r['sender_id'] : r['assignee_id'];
    if (sender != null && sender != s.myId) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Chỉ ${s.memberName(sender) ?? 'người chuyển'} được tích / bỏ tích khoản chuyển tiền này.'),
        ),
      );
      return;
    }
    return _toggleTransfer(context, r);
  }
  if (kind == 'income' || isTargetKind(kind)) return _toggleIncome(context, r, kind);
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
    // Chưa có giao dịch: cho chọn chỉ ghi nhận số thực tế (chưa thanh toán).
    recordOption: entered == null,
    fields: (set) => [
      if (entered != null) ...[
        // Mục cha: thực tế = tổng các mục con (sửa ở từng mục con).
        KV(
          'Thực tế (tổng ${r['entries_count']} mục con)',
          money(r['actual']),
          icon: Icons.functions_rounded,
          bold: true,
        ),
        if (many) InfoNote('Thanh toán ${r['pending_count']} giao dịch đang chờ của khoản này.'),
      ] else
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
      if (entered == null) 'amount': parseMoney(amount.text),
      'transaction_date': dateIso(date),
      if (!deduct) 'record_only': true,
    }),
    success: deduct ? 'Đã thanh toán ${r['name']}' : 'Đã ghi nhận ${r['name']}',
  );
}

/// Chuyển tiền cố định: tích "Đã chuyển" → ghi cặp chi (người chuyển) + thu (người nhận); bỏ tích → hủy cả hai.
Future<void> _toggleTransfer(BuildContext context, dynamic r) async {
  final s = context.read<AppState>();
  final period = {'year': s.year, 'month': s.monthNo};
  if (r['paid'] == true) {
    final ok = await confirm(
      context,
      'Bỏ đánh dấu đã chuyển?',
      'Hủy khoản chi và khoản thu "Chuyển tiền" của tháng này, hoàn lại số dư tài khoản / thẻ.',
      ok: 'Bỏ đánh dấu',
    );
    if (!ok || !context.mounted) return;
    await runAction(context, () => s.api.post(s.api.f('recurring-expenses/${r['id']}/unpay'), period));
    return;
  }
  final amount = TextEditingController(text: moneyInput(r['amount']));
  var date = DateTime.parse(r['due_date']);
  final receiver = s.memberName(r['receiver_id'] ?? r['assignee_id']);
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AppDialog(
        icon: const Icon(Icons.swap_horiz_rounded),
        title: Text('Đã chuyển ${r['name']}?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              KV('Từ', r['account']?['name'] ?? ''),
              KV('Đến', (transferTargetName(r) ?? '').replaceFirst('→ ', '')),
              if (receiver != null) KV('Người nhận', receiver),
              MoneyField(controller: amount, label: 'Số tiền', icon: Icons.payments_rounded),
              DateField(label: 'Ngày chuyển', value: date, onChanged: (d) => set(() => date = d)),
              const InfoNote('Ghi nhận 2 mục: chi và thu "Chuyển tiền". Sửa/xóa một mục sẽ cập nhật cả hai.'),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Đã chuyển')),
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
    success: 'Đã chuyển ${r['name']}',
  );
}

/// Thu cố định: tích "Đã nhận" → ghi nhận khoản thu (tài khoản tăng); bỏ tích → hủy khoản thu của tháng.
Future<void> _toggleIncome(BuildContext context, dynamic r, String kind) async {
  final s = context.read<AppState>();
  final period = {'year': s.year, 'month': s.monthNo};
  if (r['paid'] == true) {
    final ok = await confirm(
      context,
      'Bỏ đánh dấu ${_doneLabel(kind).toLowerCase()}?',
      kind == 'income'
          ? 'Bỏ xác nhận các khoản được nhận khi tích mục này (số đã ghi nhận vẫn giữ). Khoản tích riêng giữ nguyên.'
          : 'Giao dịch "${r['name']}" của tháng này sẽ bị hủy, số dư tài khoản được hoàn lại.',
      ok: 'Bỏ đánh dấu',
    );
    if (!ok || !context.mounted) return;
    await runAction(context, () => s.api.post(s.api.f('recurring-expenses/${r['id']}/unpay'), period));
    return;
  }
  if (kind == 'income' && r['entered'] == true && (r['pending_count'] ?? 0) == 0) {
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
  final entered = kind == 'income' && r['entered'] == true; // đã có mục con
  final amount = TextEditingController(text: moneyInput(r['transaction']?['amount'] ?? r['amount']));
  var date = DateTime.parse(r['transaction']?['transaction_date'] ?? r['due_date']);
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AppDialog(
        icon: Icon(kindIcon(kind), color: kind == 'income' ? AppColors.income : AppColors.expense),
        title: Text('${_doneLabel(kind)} ${r['name']}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_targetName(r) != null) KV(recurringKindLabels[kind]!, _targetName(r)!, icon: kindIcon(kind)),
            if (r['account'] != null)
              KV(
                kind == 'income' ? 'Vào tài khoản' : 'Từ tài khoản',
                r['account']['name'],
                icon: Icons.account_balance_wallet_rounded,
              ),
            if (entered) ...[
              // Mục cha: thực tế = tổng các mục con (sửa ở từng mục con).
              KV(
                'Thực tế (tổng ${r['entries_count']} mục con)',
                money(r['actual']),
                icon: Icons.functions_rounded,
                bold: true,
              ),
              if ((r['pending_count'] ?? 0) > 0) InfoNote('Xác nhận đã nhận ${r['pending_count']} mục con đang chờ.'),
            ] else ...[
              MoneyField(
                controller: amount,
                label: kind == 'income' ? 'Số tiền thực nhận' : 'Số tiền thực tế',
                icon: Icons.payments_rounded,
              ),
              DateField(
                label: kind == 'income' ? 'Ngày nhận' : 'Ngày thực hiện',
                value: date,
                onChanged: (d) => set(() => date = d),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(_doneLabel(kind))),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  await runAction(
    context,
    () => s.api.post(s.api.f('recurring-expenses/${r['id']}/pay'), {
      ...period,
      if (!entered) 'amount': parseMoney(amount.text),
      if (!entered) 'transaction_date': dateIso(date),
    }),
    success: '${_doneLabel(kind)} ${r['name']}',
  );
}

/// Sửa nhanh số Kế hoạch và Thực tế của một khoản (cố định hoặc kế hoạch phát sinh thêm) trong tháng đang xem.
///  - Kế hoạch: khoản cố định → sửa riêng tháng này; khoản phát sinh thêm → sửa số tiền của khoản.
///  - Thực tế: đã có 1 giao dịch → đổi số tiền giao dịch (đã thanh toán/đã nhận thì hoàn lại rồi ghi lại theo số mới);
///    chưa có → ghi nhận số thực tế (chưa thanh toán / chưa nhận); nhiều giao dịch → sửa ở từng giao dịch.
Future<void> editPlanAmounts(BuildContext context, dynamic r, {required String kind, required bool recurring}) async {
  final s = context.read<AppState>();
  if (s.isMember) {
    showError(context, 'Thành viên chỉ được xem mục này.');
    return;
  }
  final income = kind == 'income';
  final count = (r['entries_count'] ?? 0) as int;
  final txId = count == 1 ? (r['transaction']?['id']) : null;
  final canActual = count <= 1 && (count == 0 || txId != null);
  final planned = TextEditingController(text: moneyInput(r['amount']));
  final actual = TextEditingController(text: r['entered'] == true ? moneyInput(r['actual']) : '');
  final key = GlobalKey<FormState>();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AppDialog(
      title: Text(r['name'] ?? ''),
      content: Form(
        key: key,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MoneyField(controller: planned, label: 'Kế hoạch', allowZero: true, icon: Icons.flag_rounded),
            const SizedBox(height: 8),
            if (canActual)
              MoneyField(
                controller: actual,
                label: income ? 'Thực tế (đã nhận / ghi nhận)' : 'Thực tế (đã chi / ghi nhận)',
                required: false,
                icon: Icons.payments_rounded,
                helper: count == 0
                    ? 'Chưa có giao dịch: lưu số thực tế ở trạng thái ${income ? 'chưa nhận' : 'chưa thanh toán'}.'
                    : (r['paid'] == true
                          ? 'Đã ${income ? 'nhận' : 'thanh toán'}: số dư ví được điều chỉnh theo số mới.'
                          : null),
              )
            else
              KV('Thực tế (tổng $count giao dịch)', money(r['actual']), icon: Icons.functions_rounded, bold: true),
            if (!canActual) const InfoNote('Có nhiều giao dịch: sửa số tiền ở từng giao dịch trong màn Giao dịch.'),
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
  final newPlanned = parseMoney(planned.text) ?? 0;
  final newActual = parseMoney(actual.text);
  final planChanged = (newPlanned - toNum(r['amount'])).abs() >= 0.5;
  final actualChanged =
      canActual &&
      newActual != null &&
      newActual > 0 &&
      (r['entered'] != true || (newActual - toNum(r['actual'])).abs() >= 0.5);
  if (!planChanged && !actualChanged) return;
  final period = {'year': s.year, 'month': s.monthNo};
  final (start, end) = s.periodRange;
  final today = DateUtils.dateOnly(DateTime.now());
  final defaultDate = recurring
      ? r['due_date'] as String
      : dateIso(today.isBefore(start) || today.isAfter(end) ? start : today);
  await runAction(context, () async {
    if (planChanged) {
      if (recurring) {
        await s.api.put(s.api.f('recurring-expenses/${r['id']}/month'), {...period, 'amount': newPlanned});
      } else {
        await s.api.put(s.api.f('plan-items/${r['id']}'), {'amount': newPlanned});
      }
    }
    if (actualChanged) {
      if (txId != null) {
        await s.api.post(s.api.f('transactions/$txId/amount'), {'amount': newActual});
      } else if (!recurring) {
        await s.api.post(s.api.f('plan-items/${r['id']}/pay'), {
          'amount': newActual,
          'transaction_date': defaultDate,
          'record_only': true,
        });
      } else if (!income) {
        await s.api.post(s.api.f('recurring-expenses/${r['id']}/pay'), {
          ...period,
          'amount': newActual,
          'transaction_date': defaultDate,
          'record_only': true,
        });
      } else {
        // Thu cố định chưa có giao dịch: ghi nhận khoản thu chờ nhận (nháp) gắn với khoản cố định của tháng.
        await s.api.post(s.api.f('transactions'), {
          'kind': 'income',
          'status': 'draft',
          'category_id': r['category_id'],
          'transaction_date': defaultDate,
          'amount': newActual,
          'description': r['name'],
          'financial_account_id': r['financial_account_id'] ?? r['account']?['id'],
          'recurring_expense_id': r['id'],
          'recurring_period': '${s.year}-${s.monthNo.toString().padLeft(2, '0')}-01',
        });
      }
    }
    return true;
  }, success: 'Đã cập nhật ${r['name']}');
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
      builder: (ctx, set) => AppDialog(
        title: Text('Tháng ${s.monthNo}/${s.year}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '"Lưu tháng này": chỉ sửa riêng tháng ${s.monthNo}. '
                '"Áp dụng các tháng sau": sửa từ tháng ${s.monthNo} trở đi, các tháng trước giữ nguyên.',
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
                MoneyField(
                  controller: amount,
                  label: 'Số tiền kế hoạch',
                  allowZero: true,
                  icon: Icons.payments_rounded,
                ),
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
          OutlinedButton(onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('Lưu tháng này')),
          if (!skipped)
            FilledButton(onPressed: () => Navigator.pop(ctx, 'forward'), child: const Text('Áp dụng các tháng sau')),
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
      if (action == 'forward') 'apply_forward': true,
      if (!skipped) ...{
        'name': name.text.trim(),
        'amount': parseMoney(amount.text),
        'day_of_month': day,
        'note': note.text.trim().isEmpty ? null : note.text.trim(),
      },
    }),
    success: action == 'forward'
        ? 'Đã áp dụng từ tháng ${s.monthNo}/${s.year} trở đi'
        : 'Đã lưu riêng tháng ${s.monthNo}/${s.year}',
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
      body: ContentWidth(
        child: AsyncView(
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
              padding: const EdgeInsets.only(bottom: 120),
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
      leading: WithAssignee(
        r['assignee_id'],
        child: IconBubble(categoryIcon(cat), color: stopped ? cs.outline : colorFor(cat), size: 42),
      ),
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
  late int? _assetId = widget.existing?['asset_id'];
  late int? _assigneeId = widget.existing?['assignee_id'];

  /// Chi cố định là chuyển tiền hàng tháng: tài khoản hoặc thẻ nhận + người nhận (trống = người chuyển).
  late bool _transfer = widget.existing?['to_account_id'] != null || widget.existing?['to_credit_card_id'] != null;
  late int? _toAccountId = widget.existing?['to_account_id'];
  late int? _toCardId = widget.existing?['to_credit_card_id'];
  late int? _receiverId = widget.existing?['receiver_id'];

  /// Chi tiết ghi chú của khoản cố định (không ảnh hưởng số tiền kế hoạch).
  late final _details = DetailLines(widget.existing?['details']);
  List _assets = [];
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
          widget.kind == 'saving' ? api.get(api.f('assets'), query: {'status': 'holding'}) : Future.value({'data': []}),
        ])
        .then((r) {
          if (!mounted) return;
          setState(() {
            _cats = r[0] as List;
            _accounts = r[1] as List;
            _cards = r[2] as List;
            _assets = List.from((r[3] as Map)['data']);
            _accountId ??= _accounts.isNotEmpty ? _accounts.first['id'] : null;
            _cardId ??= _cards.isNotEmpty ? _cards.first['id'] : null;
            _loaded = true;
          });
          _loadHabits();
        })
        .catchError((e) {
          if (mounted) showError(context, e);
        });
  }

  /// Nguồn tiền lúc áp thói quen: người dùng chưa tự đổi thì còn được áp tiếp theo tên khoản.
  String? _habitSource;
  String get _sourceTuple => '$_method|$_accountId|$_cardId';

  /// Thêm mới khoản thu/chi cố định: chọn sẵn danh mục (theo tên), cách trả / tài khoản / thẻ quen dùng.
  Future<void> _loadHabits({String? text}) async {
    if (_isEdit || _target || !mounted) return;
    final before = _sourceTuple;
    final h = await fetchHabits(context.read<AppState>().api, widget.kind, text: text);
    if (!mounted || h.isEmpty) return;
    setState(() {
      final cat = h['category_id'];
      if (_categoryId == null && cat != null && _cats.any((c) => c['id'] == cat)) _categoryId = cat as int;
      // Người dùng đã tự đổi nguồn tiền → giữ lựa chọn của họ.
      if (before != _sourceTuple || (_habitSource != null && _habitSource != before)) return;
      final method = h['payment_method']?.toString();
      if (method != null && (method != 'credit_card' || !_income) && method != 'other') _method = method;
      if (_accounts.any((a) => a['id'] == h['account_id'])) _accountId = h['account_id'];
      if (_cards.any((c) => c['id'] == h['card_id'])) _cardId = h['card_id'];
      _habitSource = _sourceTuple;
    });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_transfer && _toCardId == null && _toAccountId == _accountId && (_receiverId ?? _assigneeId) == _assigneeId) {
      showError(context, 'Tài khoản chuyển và nhận phải khác nhau');
      return;
    }
    final s = context.read<AppState>();
    final transfer = _transfer && widget.kind == 'expense';
    final body = {
      'name': _name.text.trim(),
      'category_id': _target || transfer ? null : _categoryId,
      if (widget.kind == 'expense') 'to_account_id': transfer && _toCardId == null ? _toAccountId : null,
      if (widget.kind == 'expense') 'to_credit_card_id': transfer ? _toCardId : null,
      if (widget.kind == 'expense') 'receiver_id': transfer ? _receiverId : null,
      'amount': parseMoney(_amount.text),
      'payment_method': _target || transfer ? 'bank' : _method,
      'financial_account_id': !_target && !transfer && (_method == 'credit_card' || _method == 'other')
          ? null
          : _accountId,
      'credit_card_id': transfer
          ? null
          : ((_target ? widget.kind == 'card' : _method == 'credit_card') ? _cardId : null),
      if (widget.kind == 'saving') 'asset_id': _assetId,
      if (!_target) 'assignee_id': _assigneeId,
      'day_of_month': _day,
      'note': _note.text.trim().isEmpty ? null : _note.text.trim(),
      'details': _details.body,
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

  /// Chuyển tiền: nơi nhận (tài khoản tiền hoặc trả thẻ tín dụng).
  Widget _destinationField() {
    final value = _toCardId != null ? 'c$_toCardId' : (_toAccountId != null ? 'a$_toAccountId' : null);
    final items = [
      for (final a in _accounts)
        DropdownMenuItem(
          value: 'a${a['id']}',
          child: Row(
            children: [
              Icon(accountTypeIcons[a['type']] ?? Icons.wallet, size: 18),
              const SizedBox(width: 8),
              Expanded(child: Text(a['name'], overflow: TextOverflow.ellipsis)),
            ],
          ),
        ),
      for (final c in _cards)
        DropdownMenuItem(
          value: 'c${c['id']}',
          child: Row(
            children: [
              const Icon(Icons.credit_card_rounded, size: 18),
              const SizedBox(width: 8),
              Expanded(child: Text('Trả thẻ ${c['card_name']}', overflow: TextOverflow.ellipsis)),
            ],
          ),
        ),
    ];
    return DropdownButtonFormField<String>(
      initialValue: items.any((i) => i.value == value) ? value : null,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Chuyển đến', prefixIcon: Icon(Icons.login_rounded)),
      items: items,
      onChanged: (v) => setState(() {
        final id = v == null ? null : int.parse(v.substring(1));
        _toAccountId = v != null && v.startsWith('a') ? id : null;
        _toCardId = v != null && v.startsWith('c') ? id : null;
      }),
      validator: (v) => v == null ? 'Chọn tài khoản hoặc thẻ nhận' : null,
    );
  }

  /// Chuyển tiền: người nhận (trống = chính người chuyển).
  Widget _receiverField() {
    final s = context.read<AppState>();
    final members = s.members;
    if (members.length < 2) return const SizedBox.shrink();
    return DropdownButtonFormField<int?>(
      initialValue: members.any((m) => m['id'] == _receiverId) ? _receiverId : null,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Người nhận', prefixIcon: Icon(Icons.call_received_rounded)),
      items: [
        const DropdownMenuItem<int?>(value: null, child: Text('Chính người chuyển')),
        for (final m in members)
          DropdownMenuItem<int?>(
            value: m['id'] as int,
            child: Row(
              children: [
                MemberAvatar(m['name'], size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    m['id'] == s.myId ? 'Tôi (${m['name']})' : m['name'] ?? '',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
      ],
      onChanged: (v) => setState(() => _receiverId = v),
    );
  }

  /// Đối tượng: thẻ (kế hoạch thẻ) hoặc tài sản nhận tiền (tích lũy).
  Widget _targetField() {
    if (widget.kind == 'card') {
      return DropdownButtonFormField<int>(
        initialValue: _cards.any((e) => e['id'] == _cardId) ? _cardId : null,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: 'Thẻ tín dụng',
          prefixIcon: const Icon(Icons.credit_card_rounded),
          helperText: _cards.isEmpty ? 'Chưa có — thêm thẻ ở mục Ví & Nợ trước' : null,
        ),
        items: [for (final e in _cards) DropdownMenuItem(value: e['id'] as int, child: Text(e['card_name']))],
        onChanged: (v) => setState(() => _cardId = v),
        validator: (v) => v == null ? 'Chọn thẻ tín dụng' : null,
      );
    }
    return DropdownButtonFormField<int>(
      initialValue: _assets.any((e) => e['id'] == _assetId) ? _assetId : null,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'Tài sản tích lũy (gửi vào)',
        prefixIcon: const Icon(Icons.savings_rounded),
        helperText: _assets.isEmpty ? 'Chưa có — thêm ở mục Tài sản trước' : null,
      ),
      items: [for (final e in _assets) DropdownMenuItem(value: e['id'] as int, child: Text(e['name']))],
      onChanged: (v) => setState(() => _assetId = v),
      validator: (v) => v == null ? 'Chọn tài sản tích lũy' : null,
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
          if (_isEdit)
            IconButton(
              tooltip: 'Xóa',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () async {
                final ok = await confirm(
                  context,
                  'Xóa ${widget.existing['name'] ?? 'khoản cố định'}?',
                  'Bỏ khỏi kế hoạch các tháng tới. Khoản đã thực hiện vẫn giữ trong lịch sử.',
                  ok: 'Xóa',
                );
                if (!ok || !context.mounted) return;
                final r = await runAction(context, () async {
                  await s.api.delete(s.api.f('recurring-expenses/${widget.existing['id']}'));
                  return true;
                }, success: 'Đã xóa');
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
      body: ContentWidth(
        child: !_loaded
            ? const Center(child: CircularProgressIndicator())
            : Form(
                key: _form,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Focus(
                      onFocusChange: (f) => f || _name.text.trim().isEmpty ? null : _loadHabits(text: _name.text),
                      child: TextFormField(
                        controller: _name,
                        decoration: InputDecoration(
                          labelText: switch (widget.kind) {
                            'income' => 'Tên (vd: Lương, Cho thuê nhà)',
                            'card' => 'Tên (vd: Chi tiêu thẻ Visa)',
                            'saving' => 'Tên (vd: Gửi tiết kiệm hàng tháng)',
                            _ => 'Tên (vd: Internet, Học phí)',
                          },
                          prefixIcon: const Icon(Icons.label_rounded),
                        ),
                        validator: (v) => (v ?? '').trim().isEmpty ? 'Bắt buộc' : null,
                      ),
                    ),
                    MoneyField(
                      controller: _amount,
                      label: 'Số tiền mỗi tháng',
                      allowZero: true,
                      icon: Icons.repeat_rounded,
                    ),
                    if (_target) _targetField(),
                    if (widget.kind == 'expense')
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: SegmentedButton<bool>(
                          segments: const [
                            ButtonSegment(
                              value: false,
                              icon: Icon(Icons.receipt_long_rounded),
                              label: Text('Chi thường'),
                            ),
                            ButtonSegment(
                              value: true,
                              icon: Icon(Icons.swap_horiz_rounded),
                              label: Text('Chuyển tiền'),
                            ),
                          ],
                          selected: {_transfer},
                          showSelectedIcon: false,
                          onSelectionChanged: (v) => setState(() => _transfer = v.first),
                        ),
                      ),
                    if (!_target && !_transfer)
                      DropdownButtonFormField<int>(
                        key: ValueKey('cat-$_categoryId'),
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
                    // Thu/chi: giao cho một thành viên phụ trách (trống = chung).
                    if (!_target)
                      AssigneeField(
                        value: _assigneeId,
                        label: _transfer ? 'Người chuyển' : null,
                        onChanged: (v) => setState(() => _assigneeId = v),
                      ),
                    if (_transfer) ...[_receiverField(), _destinationField()],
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
                                if (n > 0 && n <= 600) {
                                  setState(() => _end = DateTime(_start.year, _start.month + n - 1));
                                }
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
                    if (!_target && !_transfer)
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
                    if (!_target && !_transfer && _method == 'credit_card')
                      DropdownButtonFormField<int>(
                        key: ValueKey('card-$_cardId'),
                        initialValue: _cards.any((c) => c['id'] == _cardId) ? _cardId : null,
                        decoration: const InputDecoration(
                          labelText: 'Thẻ',
                          prefixIcon: Icon(Icons.credit_card_rounded),
                        ),
                        items: [
                          for (final c in _cards) DropdownMenuItem(value: c['id'] as int, child: Text(c['card_name'])),
                        ],
                        onChanged: (v) => setState(() => _cardId = v),
                        validator: (v) => v == null ? 'Chọn thẻ' : null,
                      )
                    else if (widget.kind != 'card')
                      DropdownButtonFormField<int>(
                        key: ValueKey('acc-$_accountId'),
                        initialValue: _accounts.any((a) => a['id'] == _accountId) ? _accountId : null,
                        decoration: InputDecoration(
                          labelText: _target ? 'Trả từ tài khoản' : (_transfer ? 'Chuyển từ tài khoản' : 'Tài khoản'),
                          prefixIcon: Icon(_transfer ? Icons.logout_rounded : paymentMethodIcons[_method]),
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
                    DetailsEditor(_details, hint: 'không ảnh hưởng số tiền kế hoạch'),
                    const SizedBox(height: 12),
                    InfoNote(switch (widget.kind) {
                      'income' => 'Số tiền được cộng vào Kế hoạch thu mỗi tháng. Mỗi tháng tích ✓ khi đã nhận để ghi nhận Thực tế.',
                      'card' =>
                        'Kế hoạch thẻ mỗi tháng: thay cho số tự tính từ sao kê. Thực tế = số sao kê (chi tiêu đã quẹt). '
                            'Tích "Đã thanh toán" ở tab Thẻ khi trả thẻ.',
                      'saving' =>
                        'Kế hoạch gửi tích lũy mỗi tháng. Tích ✓ sẽ chuyển tiền từ tài khoản vào tài sản tích lũy.',
                      _ => 'Số tiền được cộng vào Kế hoạch chi mỗi tháng. Mỗi tháng tích ✓ khi đã chi để ghi nhận Thực tế.',
                    }),
                  ],
                ),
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
    builder: (c) => AppDialog(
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

/// Nhập tay Còn lại thực tế cuối tháng tài chính. Có chênh lệch với số tự tính → hỏi tạo giao dịch "Chênh lệch"
/// (+ thu / − chi) hay chỉ ghi nhận số mới. Để trống = bỏ nhập tay (tự tính).
/// [memberId]: Còn lại của riêng thành viên (chính mình) — luôn tạo giao dịch chênh lệch, không có nhập tay.
Future<void> editRemainingActual(BuildContext context, dynamic d, {int? memberId}) async {
  final s = context.read<AppState>();
  final member = memberId != null;
  final computed = toNum(d['computed']);
  final ctrl = TextEditingController(text: moneyInput(d['actual_input'] ?? d['actual']));
  String m(dynamic v) => money(v, symbol: false);
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AppDialog(
      icon: const Icon(Icons.savings_rounded),
      title: Text('Còn lại thực tế ${_monthLabel(s)}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            KV('Đầu tháng', m(d['opening'])),
            KV('+ Thu', m(d['income']), color: AppColors.income),
            KV('− Chi (không gồm thẻ)', m(d['expense']), color: AppColors.expense),
            if (toNum(d['card']) > 0) KV('− Thanh toán thẻ', m(d['card']), color: AppColors.expense),
            if (toNum(d['loan']) > 0) KV('− Trả vay', m(d['loan']), color: AppColors.expense),
            if (toNum(d['saving']) != 0) KV('− Gửi tích lũy', m(d['saving']), color: AppColors.expense),
            KV('= Tự tính', m(computed), bold: true, icon: Icons.calculate_rounded),
            const SizedBox(height: 8),
            MoneyField(
              controller: ctrl,
              label: 'Còn lại thực tế hiện có',
              required: false,
              allowZero: true,
              icon: Icons.savings_rounded,
              helper: member ? 'Tạo giao dịch "Chênh lệch" để khớp' : 'Để trống = tự tính',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Lưu')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final value = parseMoney(ctrl.text);
  var adjust = false;
  final diff = value == null ? 0.0 : value - computed;
  if (value != null && diff.abs() >= 1) {
    final choice = await showDialog<String>(
      context: context,
      builder: (c) => AppDialog(
        icon: const Icon(Icons.compare_arrows_rounded),
        title: Text('Chênh lệch ${diff > 0 ? '+' : '−'}${money(diff.abs())}'),
        content: Text(
          member
              ? 'Số nhập ${diff > 0 ? 'cao' : 'thấp'} hơn số tự tính. Tạo giao dịch ${diff > 0 ? 'thu' : 'chi'} '
                    '${money(diff.abs())} mục "Chênh lệch" (của bạn, qua ví đầu tiên của bạn) để khớp?'
              : 'Số nhập ${diff > 0 ? 'cao' : 'thấp'} hơn số tự tính. Tạo giao dịch ${diff > 0 ? 'thu' : 'chi'} '
                    '${money(diff.abs())} mục "Chênh lệch" để khớp, hay chỉ ghi nhận số mới (không tạo giao dịch)?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
          if (!member) TextButton(onPressed: () => Navigator.pop(c, 'set'), child: const Text('Chỉ ghi nhận số mới')),
          FilledButton(onPressed: () => Navigator.pop(c, 'adjust'), child: const Text('Tạo giao dịch chênh lệch')),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;
    adjust = choice == 'adjust';
  }
  // Thành viên: không có nhập tay → chỉ gửi khi cần tạo chênh lệch.
  if (member && !adjust) return;
  await runAction(
    context,
    () => s.api.put(s.api.f('remaining/actual'), {
      'year': s.year,
      'month': s.monthNo,
      // Bằng số tự tính → bỏ nhập tay.
      'amount': value == null || diff.abs() < 1 ? null : value,
      'adjust': adjust,
      'member_id': ?memberId,
    }),
    success: adjust ? 'Đã tạo giao dịch chênh lệch' : 'Đã cập nhật Còn lại thực tế',
  );
}

/// Sửa tích lũy của tháng (kể cả tháng trước): kế hoạch cuối tháng và/hoặc thực tế nhập tay.
Future<void> editAccumulation(BuildContext context, dynamic a) async {
  final s = context.read<AppState>();
  final planned = TextEditingController(text: moneyInput(a['planned_input']));
  final actual = TextEditingController(text: moneyInput(a['actual_input']));
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AppDialog(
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

/// Thẻ tổng của tab kế hoạch: Thực tế / Kế hoạch, thanh tiến độ và trạng thái.
/// [mode]: expense (vượt là xấu) | income (thiếu là xấu) | pay (thẻ, vay, tích lũy: còn phải trả).
class PlanSummary extends StatelessWidget {
  const PlanSummary({
    super.key,
    required this.planned,
    required this.actual,
    required this.color,
    this.mode = 'expense',
    this.hint,
  });

  final double planned;
  final double actual;
  final Color color;
  final String mode;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ratio = planned > 0 ? actual / planned : (actual > 0 ? 1.0 : 0.0);
    final diff = actual - planned;
    final (String status, Color statusColor) = switch (mode) {
      'income' =>
        diff >= 0
            ? (diff > 0.5 ? 'Vượt KH ${moneyShort(diff)}' : 'Đạt kế hoạch', AppColors.income)
            : ('Còn thiếu ${moneyShort(-diff)}', AppColors.warning),
      'pay' =>
        diff >= -0.5
            ? (diff > 0.5 ? 'Thêm ${moneyShort(diff)}' : (planned > 0 ? 'Hoàn tất' : 'Không có'), AppColors.income)
            : ('Còn ${moneyShort(-diff)}', AppColors.warning),
      _ =>
        diff > 0.5 ? ('Vượt ${moneyShort(diff)}', AppColors.expense) : ('Còn ${moneyShort(-diff)}', AppColors.income),
    };
    final barColor = mode == 'expense' && diff > 0.5 ? AppColors.expense : color;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('Thực tế / Kế hoạch', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                  const Spacer(),
                  if (hint != null) HintButton('Kế hoạch', hint!),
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
                        text: money(actual, symbol: false),
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: barColor,
                          letterSpacing: -.5,
                        ),
                      ),
                      TextSpan(
                        text: '  /  ${money(planned, symbol: false)}',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: ratio.clamp(0, 1).toDouble(),
                  minHeight: 8,
                  color: barColor,
                  backgroundColor: barColor.withValues(alpha: .12),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    planned > 0 ? '${(ratio * 100).round()}% kế hoạch' : 'Chưa có kế hoạch',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                  const Spacer(),
                  StatusPill(status, statusColor),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Nhãn trạng thái nhỏ có nền màu nhạt.
class StatusPill extends StatelessWidget {
  const StatusPill(this.text, this.color, {super.key});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(12)),
    child: Text(
      text,
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color),
    ),
  );
}

/// Khối danh sách kế hoạch: tiêu đề gọn (biểu tượng, tên, đếm, TT / KH, nút) + các dòng trong một thẻ.
class PlanSection extends StatelessWidget {
  const PlanSection({
    super.key,
    required this.title,
    required this.icon,
    required this.children,
    this.color,
    this.badge,
    this.actual,
    this.planned,
    this.actions = const [],
    this.empty,
    this.footer,
  });

  final String title;
  final IconData icon;
  final Color? color;
  final String? badge;
  final dynamic actual;
  final dynamic planned;
  final List<Widget> actions;
  final List<Widget> children;
  final String? empty;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final c = color ?? cs.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(20, 14, actions.isEmpty ? 20 : 8, 4),
          child: Row(
            children: [
              Icon(icon, size: 18, color: c),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                ),
              ),
              if (badge != null) ...[const SizedBox(width: 6), StatusPill(badge!, c)],
              const Spacer(),
              if (planned != null)
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: money(actual, symbol: false),
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                      ),
                      TextSpan(
                        text: ' / ${money(planned, symbol: false)}',
                        style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              for (final a in actions) a,
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (children.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(empty ?? '', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
                  ),
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) Divider(height: 1, indent: 52, color: cs.outlineVariant.withValues(alpha: .5)),
                  children[i],
                ],
                ?footer,
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Nút tròn tích hoàn tất: xanh khi xong, gạch khi bỏ qua, viền đỏ khi quá hạn.
class PlanCheck extends StatelessWidget {
  const PlanCheck({super.key, required this.done, this.skipped = false, this.overdue = false, this.onTap});

  final bool done;
  final bool skipped;
  final bool overdue;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkResponse(
      radius: 22,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: done ? AppColors.income : Colors.transparent,
            border: done ? null : Border.all(width: 2, color: overdue ? AppColors.expense : cs.outlineVariant),
          ),
          child: done
              ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
              : (skipped ? Icon(Icons.remove_rounded, size: 14, color: cs.outline) : null),
        ),
      ),
    );
  }
}

/// Dòng thông tin phụ: các phần ngăn bởi " · ", phần có màu được tô riêng.
Widget planMeta(BuildContext context, List<(String, Color?)> parts) {
  final muted = Theme.of(context).colorScheme.onSurfaceVariant;
  final spans = <InlineSpan>[];
  for (final (text, color) in parts) {
    if (spans.isNotEmpty) spans.add(const TextSpan(text: ' · '));
    spans.add(
      TextSpan(
        text: text,
        style: color == null ? null : TextStyle(color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
  return Text.rich(
    TextSpan(children: spans),
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(fontSize: 11.5, color: muted),
  );
}

/// Dòng chi tiết trong khối kế hoạch: nhãn (+ chú thích) bên trái, giá trị (/ giá trị phụ) bên phải.
class PlanLine extends StatelessWidget {
  const PlanLine(
    this.label,
    this.value, {
    super.key,
    this.hint,
    this.secondary,
    this.color,
    this.bold = false,
    this.onTap,
  });

  /// Bấm để xem chi tiết (hiện mũi tên bên phải).
  final VoidCallback? onTap;

  final String label;
  final String value;
  final String? hint;
  final String? secondary;
  final Color? color;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final line = Container(
      color: bold ? cs.primary.withValues(alpha: .05) : null,
      padding: EdgeInsets.fromLTRB(16, 10, onTap != null ? 8 : 16, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600, fontSize: 14)),
                if (hint != null) ...[
                  const SizedBox(height: 2),
                  planMeta(context, [(hint!, null)]),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: value,
                  style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w700, color: color),
                ),
                if (secondary != null)
                  TextSpan(
                    text: ' / $secondary',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
              ],
            ),
            style: TextStyle(fontSize: bold ? 15 : 13),
          ),
          if (onTap != null) Icon(Icons.chevron_right_rounded, size: 20, color: cs.outline),
        ],
      ),
    );
    return onTap == null ? line : InkWell(onTap: onTap, child: line);
  }
}
