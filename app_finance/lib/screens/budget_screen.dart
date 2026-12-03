import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/icons.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import 'loan_detail_screen.dart';
import 'planning_screens.dart';

class BudgetScreen extends StatelessWidget {
  const BudgetScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return DefaultTabController(
      length: 6,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Kế hoạch'),
          actions: [
            IconButton(
              tooltip: 'Sao chép kế hoạch từ tháng trước',
              icon: const Icon(Icons.content_copy_rounded),
              onPressed: () async {
                final r = await runAction(
                  context,
                  () => s.api.post(s.api.f('budgets/copy-previous'), {'year': s.year, 'month': s.monthNo}),
                );
                if (r != null && context.mounted) showOk(context, 'Đã sao chép ${r['copied']} dòng');
              },
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(126),
            child: Column(
              children: [
                const MonthSelector(),
                const _YearPlanBadge(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Container(
                    height: 42,
                    decoration: BoxDecoration(
                      color: Theme.of(context).cardTheme.color,
                      borderRadius: BorderRadius.circular(30),
                    ),
                    padding: const EdgeInsets.all(4),
                    child: const TabBar(
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      tabs: [
                        _IconTab(Icons.north_east_rounded, 'Chi'),
                        _IconTab(Icons.south_west_rounded, 'Thu'),
                        _IconTab(Icons.credit_card_rounded, 'Thẻ'),
                        _IconTab(Icons.account_balance_rounded, 'Vay'),
                        _IconTab(Icons.diamond_rounded, 'Tích lũy'),
                        _IconTab(Icons.savings_rounded, 'Còn lại'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        body: const TabBarView(
          children: [
            _BudgetTab('expense'),
            _BudgetTab('income'),
            _ObligationTab('card'),
            _ObligationTab('loan'),
            _TargetTab('saving'),
            _RemainingTab(),
          ],
        ),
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
        ];
      },
      builder: (context, data, reload) {
        final lines = List.from(data[0]);
        final planned = lines.fold<double>(0, (a, l) => a + toNum(l['planned_amount']));
        final actual = lines.fold<double>(0, (a, l) => a + toNum(l['actual_amount']));
        final extraPlanned = lines.fold<double>(0, (a, l) => a + toNum(l['extra_planned']));
        final extraActual = lines.fold<double>(0, (a, l) => a + toNum(l['extra_actual']));
        // Chỉ hiện danh mục có kế hoạch hoặc có phát sinh; còn lại lập ở "Lập kế hoạch".
        final shown = lines
            .where((l) => toNum(l['extra_planned']) > 0 || toNum(l['extra_actual'] ?? l['actual_amount']) > 0)
            .toList();
        final hidden = lines.length - shown.length;
        void openPlan() => Navigator.push(context, MaterialPageRoute(builder: (_) => PlanScreen(type: type)));
        return ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 96),
          children: [
            PlanSummary(
              planned: planned,
              actual: actual,
              color: color,
              mode: _expense ? 'expense' : 'income',
              hint: _expense
                  ? 'Kế hoạch chi = chi cố định + chi phát sinh thêm theo danh mục. Thực tế gồm cả khoản đã nhập chưa thanh toán.'
                  : 'Kế hoạch thu = thu cố định + thu phát sinh thêm theo danh mục.',
            ),
            // Phía trên: cố định hàng tháng. Phía dưới: phát sinh thêm theo danh mục.
            RecurringChecklist(data[1]),
            PlanSection(
              title: '${_expense ? 'Chi' : 'Thu'} phát sinh thêm',
              icon: Icons.category_rounded,
              color: color,
              actual: extraActual,
              planned: extraPlanned,
              actions: [
                IconButton(
                  tooltip: 'Lập kế hoạch theo danh mục',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.edit_calendar_rounded, size: 20),
                  onPressed: openPlan,
                ),
              ],
              empty: 'Chưa có kế hoạch hay phát sinh theo danh mục.',
              footer: hidden > 0 || shown.isEmpty
                  ? TextButton.icon(
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: Text(hidden > 0 ? 'Lập kế hoạch ($hidden danh mục chưa có)' : 'Lập kế hoạch'),
                      onPressed: openPlan,
                    )
                  : null,
              children: [for (final l in shown) _line(context, l)],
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
      builder: (c) => AlertDialog(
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
    return AsyncView(
      load: () => s.api.get(s.api.f(_card ? 'plan/cards' : 'plan/loans'), query: {'year': s.year, 'month': s.monthNo}),
      builder: (context, data, reload) {
        final items = List.from(data['items']);
        final extra = data['extra'];
        final extraItems = List.from(extra['items']);
        final planned = toNum(data['planned_total']);
        final actual = toNum(data['paid_total']) + toNum(extra['total']);
        return ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 96),
          children: [
            PlanSummary(
              planned: planned,
              actual: actual,
              color: color,
              mode: 'pay',
              hint: _card
                  ? 'Kế hoạch = chi tiêu trên thẻ của kỳ sao kê đến hạn trả trong tháng (chi tháng này, trả tháng sau), '
                        'cộng các khoản chi cố định trả bằng thẻ chưa chi, theo ngày chi dự kiến (sau ngày chốt sao kê → kỳ sau). '
                        'Chi bằng thẻ ghi nợ thẻ ngay khi lưu, không trừ Còn lại lúc mua — chỉ trừ khi tích "Đã thanh toán" ở đây.'
                  : 'Kế hoạch = gốc + lãi các kỳ đến hạn trong tháng theo lịch trả nợ. Tích "Đã thanh toán" ghi trả kỳ vay và trừ Còn lại. '
                        'Menu ⋮ của từng kỳ: lập kế hoạch trả trước thêm (xem lịch dự kiến trước khi áp dụng) hoặc xem lịch trả.',
            ),
            PlanSection(
              title: _card ? 'Thanh toán thẻ' : 'Trả vay',
              icon: _card ? Icons.credit_card_rounded : Icons.account_balance_rounded,
              color: color,
              badge: items.isEmpty ? null : '${data['paid_count']}/${items.length}',
              actual: items.isEmpty ? null : data['paid_total'],
              planned: items.isEmpty ? null : planned,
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

  Widget _item(BuildContext context, dynamic i) {
    final cs = Theme.of(context).colorScheme;
    final paid = i['paid'] == true;
    final outside = i['paid_outside'] == true;
    final overdue = !paid && DateTime.parse(i['due_date']).isBefore(DateUtils.dateOnly(DateTime.now()));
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
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      decoration: paid ? TextDecoration.lineThrough : null,
                      color: paid ? cs.onSurfaceVariant : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  planMeta(context, [
                    (
                      overdue ? 'Quá hạn ${dateVn(i['due_date'])}' : 'Hạn ${dateVn(i['due_date'])}',
                      overdue ? AppColors.expense : null,
                    ),
                    if (_card)
                      (
                        'Kỳ ${dateVn(i['period_start']).substring(0, 5)}–${dateVn(i['statement_date']).substring(0, 5)}'
                            '${i['estimated'] == true ? ' (tạm tính)' : ''}',
                        null,
                      ),
                    if (_card && toNum(i['planned_pending']) > 0) ...[
                      ('Đã quẹt ${moneyShort(i['spent'])}', null),
                      (
                        'KH chưa chi ${moneyShort(i['planned_pending'])}'
                            ' (${List.from(i['planned_items'] ?? []).map((p) => p['name']).join(', ')})',
                        AppColors.warning,
                      ),
                    ],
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
                    if (outside) ('Đã trả ngoài kế hoạch', AppColors.income),
                  ]),
                ],
              ),
            ),
            const SizedBox(width: 8),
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
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(c).viewInsets.bottom + 16),
          child: SingleChildScrollView(
            child: Form(
              key: key,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Trả trước thêm · ${i['name']}', style: Theme.of(c).textTheme.titleLarge),
                  const SizedBox(height: 4),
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
                        ),
                      ),
                      TextButton(
                        onPressed: () => set(() => extra.text = moneyInput(i['closing_principal'])),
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
                  FilledButton(
                    onPressed: () => key.currentState!.validate() ? Navigator.pop(c, true) : null,
                    child: const Padding(padding: EdgeInsets.all(12), child: Text('Xem lịch trả dự kiến')),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    final res = await runAction(
      context,
      () => s.api.post(s.api.f(_path(i, 'prepay-plan')), {
        'extra_principal': parseMoney(extra.text),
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
        builder: (c, set) => AlertDialog(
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

/// Tích lũy: phía trên là khoản cố định hàng tháng (tích ✓ ghi giao dịch thật),
/// phía dưới là các khoản thực hiện thêm trong tháng.
class _TargetTab extends StatelessWidget {
  const _TargetTab(this.kind);

  final String kind; // card | loan | saving

  static const _colors = {'card': Color(0xFFF59E0B), 'loan': Color(0xFFEF4444), 'saving': Color(0xFF8B5CF6)};

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    final color = _colors[kind]!;
    final extraTitle = switch (kind) {
      'card' => 'Thanh toán thẻ thêm',
      'loan' => 'Trả vay thêm',
      _ => 'Gửi tích lũy thêm',
    };
    return AsyncView(
      load: () {
        final q = {'year': s.year, 'month': s.monthNo};
        return Future.wait([
          s.api.get(s.api.f('recurring-expenses'), query: {...q, 'kind': kind}),
          if (kind == 'saving') s.api.get(s.api.f('accumulation'), query: q),
        ]);
      },
      builder: (context, all, reload) {
        final data = all[0];
        final acc = kind == 'saving' ? all[1] : null;
        final extra = data['extra'] ?? {'items': [], 'total': 0};
        final planned = toNum(data['planned_total']);
        final actual = toNum(data['paid_total']) + toNum(extra['total']);
        final items = List.from(extra['items']);
        return ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 96),
          children: [
            if (acc != null)
              _AccumulationCard(acc, color: color)
            else
              PlanSummary(planned: planned, actual: actual, color: color, mode: 'pay'),
            RecurringChecklist(data),
            if (items.isNotEmpty)
              PlanSection(
                title: extraTitle,
                icon: Icons.add_circle_outline_rounded,
                color: color,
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

/// Tích lũy: thẻ tổng (Thực tế / Kế hoạch cuối tháng) + chi tiết Đầu tháng + Gửi thêm ± Biến động = Cuối tháng.
class _AccumulationCard extends StatelessWidget {
  const _AccumulationCard(this.a, {required this.color});

  final dynamic a;
  final Color color;

  @override
  Widget build(BuildContext context) {
    String? m(dynamic v) => v == null ? null : money(v, symbol: false);
    final change = toNum(a['value_change_actual']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlanSummary(
          planned: toNum(a['planned']),
          actual: toNum(a['actual']),
          color: color,
          mode: 'income',
          hint:
              'Tích lũy cuối tháng (lũy kế). Kế hoạch = đầu tháng + gửi tích lũy cố định, hoặc số bạn sửa tay '
              '(số sửa tay làm đầu tháng cho tháng sau). Thực tế = tổng giá trị tài sản tích lũy, trừ khi bạn nhập tay.',
        ),
        PlanSection(
          title: 'Chi tiết (TT / KH)',
          icon: Icons.diamond_rounded,
          color: color,
          actions: [
            IconButton(
              tooltip: 'Sửa kế hoạch / thực tế',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.edit_rounded, size: 20),
              onPressed: () => editAccumulation(context, a),
            ),
          ],
          children: [
            PlanLine(
              'Đầu tháng',
              m(a['opening_actual']) ?? '—',
              secondary: m(a['opening_planned']),
              hint: switch (a['opening_source']) {
                'planned_input' => 'KH theo KH tháng trước đã sửa',
                'actual' => 'KH theo thực tế tháng trước',
                _ => 'KH theo KH tháng trước',
              },
            ),
            PlanLine(
              '+ Gửi thêm',
              m(a['contributed_actual']) ?? '—',
              secondary: m(a['saving_planned']),
              hint: 'KH: gửi tích lũy cố định',
            ),
            PlanLine(
              '± Biến động giá trị',
              '${change > 0 ? '+' : ''}${money(change, symbol: false)}',
              color: change == 0 ? null : (change > 0 ? AppColors.income : AppColors.expense),
              hint: 'Lãi/lỗ, định giá lại, bán…',
            ),
            PlanLine(
              '= Cuối tháng',
              m(a['actual']) ?? '—',
              secondary: m(a['planned']),
              bold: true,
              color: color,
              hint: [
                if (a['planned_input'] != null) 'KH sửa tay (tự tính ${moneyShort(a['computed'])})',
                if (a['actual_input'] != null) 'TT nhập tay (tài sản ${moneyShort(a['assets_total'])})',
              ].join(' · ').ifEmpty(null),
            ),
          ],
        ),
      ],
    );
  }
}

extension on String {
  String? ifEmpty(String? other) => isEmpty ? other : this;
}

/// Còn lại: thẻ tổng (Thực tế / Kế hoạch) + cách tính kế hoạch + các mục thực tế do người dùng nhập.
class _RemainingTab extends StatelessWidget {
  const _RemainingTab();

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return AsyncView(
      load: () async {
        final q = {'year': s.year, 'month': s.monthNo};
        return [await s.api.get(s.api.f('remaining'), query: q), await s.api.get(s.api.f('remaining/plan'), query: q)];
      },
      builder: (context, data, reload) {
        final items = List.from(data[0]);
        final plan = data[1];
        final actual = items.fold<double>(0, (a, i) => a + toNum(i['actual_amount']));
        final cs = Theme.of(context).colorScheme;
        String m(dynamic v) => money(v, symbol: false);
        return ListView(
          padding: const EdgeInsets.only(top: 8, bottom: 96),
          children: [
            PlanSummary(
              planned: toNum(plan['planned']),
              actual: actual,
              color: cs.primary,
              mode: 'income',
              hint:
                  'Kế hoạch = đầu tháng + thu KH − chi KH − thanh toán thẻ − trả vay − gửi tích lũy (hoặc số bạn sửa tay). '
                  'Thực tế do bạn nhập, lũy kế từ tháng trước — tháng chưa nhập lấy Còn lại cuối tháng trước.',
            ),
            PlanSection(
              title: plan['planned_input'] != null ? 'Kế hoạch (sửa tay)' : 'Kế hoạch (tự tính)',
              icon: Icons.flag_rounded,
              actions: [
                IconButton(
                  tooltip: 'Sửa kế hoạch cuối tháng',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.edit_rounded, size: 20),
                  onPressed: () => editRemainingPlan(context, plan),
                ),
              ],
              children: [
                PlanLine(
                  'Đầu tháng',
                  m(plan['opening']),
                  hint: switch (plan['opening_source']) {
                    'actual' => 'Theo thực tế tháng trước',
                    'planned_input' => 'Theo KH tháng trước đã sửa',
                    _ => 'Theo KH tháng trước',
                  },
                ),
                PlanLine('+ Thu', m(plan['income_planned']), color: AppColors.income),
                PlanLine(
                  '− Chi',
                  m(plan['expense_planned']),
                  color: AppColors.expense,
                  hint: toNum(plan['expense_by_card']) > 0
                      ? 'Không gồm ${moneyShort(plan['expense_by_card'])} chi bằng thẻ (trừ khi thanh toán thẻ)'
                      : null,
                ),
                if (toNum(plan['card_planned']) > 0)
                  PlanLine('− Thanh toán thẻ', m(plan['card_planned']), color: AppColors.expense),
                if (toNum(plan['loan_planned']) > 0)
                  PlanLine('− Trả vay', m(plan['loan_planned']), color: AppColors.expense),
                if (toNum(plan['saving_planned']) > 0)
                  PlanLine('− Gửi tích lũy', m(plan['saving_planned']), color: AppColors.expense),
                PlanLine(
                  '= Còn lại kế hoạch',
                  m(plan['planned']),
                  bold: true,
                  color: cs.primary,
                  hint: plan['planned_input'] != null ? 'Sửa tay (tự tính ${moneyShort(plan['computed'])})' : null,
                ),
              ],
            ),
            PlanSection(
              title: 'Thực tế',
              icon: Icons.savings_rounded,
              actual: actual,
              planned: plan['planned'],
              empty: 'Chưa có mục nào.',
              footer: TextButton.icon(
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Thêm mục'),
                onPressed: () => _add(context),
              ),
              children: [for (final i in items) _item(context, i)],
            ),
          ],
        );
      },
    );
  }

  Future<void> _add(BuildContext context) async {
    final s = context.read<AppState>();
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.savings_rounded),
        title: const Text('Mục mới'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Tên'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: const Text('Thêm')),
        ],
      ),
    );
    if (name == null || name.isEmpty || !context.mounted) return;
    await runAction(context, () => s.api.post(s.api.f('remaining-items'), {'name': name}));
  }

  Widget _item(BuildContext context, dynamic i) {
    final a = i['actual_amount'];
    final color = colorFor(i['name']);
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: () => _edit(context, i),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 16, 10),
        child: Row(
          children: [
            IconBubble(Icons.savings_rounded, color: color, size: 30),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(i['name'], style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  if (i['actual_carried'] == true ||
                      toNum(i['paid_deducted']) > 0 ||
                      i['actual_amount'] == null ||
                      i['note'] != null) ...[
                    const SizedBox(height: 2),
                    planMeta(context, [
                      if (a == null) ('Chưa nhập', cs.outline),
                      if (i['actual_carried'] == true) ('Chuyển từ tháng trước', null),
                      if (toNum(i['paid_deducted']) > 0)
                        ('Đã trừ ${moneyShort(i['paid_deducted'])} đã thanh toán', AppColors.income),
                      if (i['note'] != null) (i['note'], null),
                    ]),
                  ],
                ],
              ),
            ),
            Text(
              a == null ? '—' : money(a, symbol: false),
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: a == null ? cs.outline : null),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _edit(BuildContext context, dynamic i) async {
    final s = context.read<AppState>();
    final actual = TextEditingController(text: moneyInput(i['actual_amount']));
    final note = TextEditingController(text: i['note'] ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: IconBubble(Icons.savings_rounded, color: colorFor(i['name']), size: 48),
        title: Text(i['name']),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MoneyField(controller: actual, label: 'Thực tế', required: false, icon: Icons.check_circle_outline_rounded),
            TextField(
              controller: note,
              decoration: const InputDecoration(labelText: 'Ghi chú', prefixIcon: Icon(Icons.notes_rounded)),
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
      () => s.api.put(s.api.f('remaining'), {
        'year': s.year,
        'month': s.monthNo,
        'items': [
          {
            'remaining_item_id': i['remaining_item_id'],
            ...changedMoney({'actual_amount': (i['actual_amount'], actual.text)}),
            'note': note.text.trim().isEmpty ? null : note.text.trim(),
          },
        ],
      }),
    );
  }
}
