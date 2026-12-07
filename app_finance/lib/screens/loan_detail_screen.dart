import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/responsive.dart';
import '../widgets/rate_periods_editor.dart';

class LoanDetailScreen extends StatelessWidget {
  const LoanDetailScreen({super.key, required this.id});

  final int id;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Khoản vay'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Kế hoạch trả nợ'),
              Tab(text: 'Lịch sử thanh toán'),
            ],
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.history),
              tooltip: 'Lịch sử tính toán',
              onPressed: () =>
                  Navigator.push(context, MaterialPageRoute(builder: (_) => LoanVersionsScreen(loanId: id))),
            ),
          ],
        ),
        body: ContentWidth(
          child: AsyncView(
            watchMonth: false,
            load: () => s.api.get(s.api.f('loans/$id')),
            builder: (context, l, reload) => NestedScrollView(
              headerSliverBuilder: (_, _) => [SliverToBoxAdapter(child: _header(context, l))],
              body: TabBarView(children: [_schedule(context, l), _payments(context, l)]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, dynamic l) {
    final member = context.read<AppState>().isMember;
    final preview = l['pending_preview'];
    final active = l['status'] == 'active';
    return Column(
      children: [
        if (preview != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Card(
              color: Theme.of(context).colorScheme.tertiaryContainer,
              child: ListTile(
                leading: const Icon(Icons.pending_actions),
                title: Text('Lịch xem trước chưa áp dụng (v${preview['version_number']})'),
                subtitle: Text(preview['reason'] ?? ''),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => LoanPreviewScreen(loanId: id, versionId: preview['id']),
                  ),
                ),
              ),
            ),
          ),
        SectionCard(
          title: l['name'],
          // Thành viên: chỉ xem khoản vay.
          trailing: member ? null : IconButton(icon: const Icon(Icons.edit), onPressed: () => _editLoan(context, l)),
          child: Column(
            children: [
              KV('Ngân hàng', l['lender']),
              KV('Trạng thái', loanStatusLabels[l['status']] ?? l['status']),
              KV('Số tiền vay ban đầu', money(l['original_principal'])),
              KV('Dư nợ gốc hiện tại', money(l['outstanding_principal']), bold: true),
              KV(
                'Lãi suất hiện tại',
                '${toNum(l['current_rate'])}%/năm (${l['interest_type'] == 'fixed' ? 'cố định' : 'thả nổi'})',
              ),
              KV('Trả gốc', loanMethodLabels[l['repayment_method']] ?? ''),
              KV('Tính lãi theo', interestMethodLabels[l['interest_method']] ?? ''),
              KV('Lãi còn lại dự kiến', money(l['remaining_interest'])),
              if ((l['maturity_date'] ?? l['projected_end_date']) != null)
                KV('Ngày đáo hạn', dateVn(l['maturity_date'] ?? l['projected_end_date']), icon: Icons.flag_rounded),
              if (l['next_due'] != null)
                KV(
                  'Kỳ tới ${dateVn(l['next_due']['due_date'])}',
                  money(l['next_due']['remaining_due']),
                  color: Theme.of(context).colorScheme.error,
                ),
              const SizedBox(height: 8),
              if (active && !member)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      icon: const Icon(Icons.payments, size: 18),
                      label: const Text('Ghi nhận thanh toán'),
                      onPressed: () => _recordPayment(context, l),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.fast_forward, size: 18),
                      label: const Text('Tất toán trước hạn'),
                      onPressed: () => _prepay(context, l),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.calculate, size: 18),
                      label: const Text('Tính toán lại'),
                      onPressed: () => _recalculate(context, l),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.sync_rounded, size: 18),
                      label: const Text('Khớp với ngân hàng'),
                      onPressed: () => _syncBank(context, l),
                    ),
                  ],
                ),
            ],
          ),
        ),
        _ratesCard(context, l),
      ],
    );
  }

  Widget _ratesCard(BuildContext context, dynamic l) {
    final periods = List.from(l['rate_periods'] ?? []);
    return SectionCard(
      title: 'Lãi suất theo tháng',
      trailing: context.read<AppState>().isMember
          ? null
          : TextButton.icon(
              icon: const Icon(Icons.tune, size: 18),
              label: const Text('Thiết lập'),
              onPressed: () => _editRates(context, l),
            ),
      child: Column(
        children: [
          if (periods.isEmpty)
            KV('Toàn bộ thời hạn', '${toNum(l['annual_interest_rate'])}%/năm')
          else ...[
            KV('Trước ${monthVn(periods.first['effective_from'])}', '${toNum(l['annual_interest_rate'])}%/năm'),
            for (final p in periods)
              KV(
                'Từ ${monthVn(p['effective_from'])}${p['note'] != null ? ' · ${p['note']}' : ''}',
                '${toNum(p['annual_rate'])}%/năm',
                bold: true,
              ),
          ],
        ],
      ),
    );
  }

  Future<void> _editRates(BuildContext context, dynamic l) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => RatePeriodsScreen(loanId: id, loan: l),
      ),
    );
    if (saved != true || !context.mounted) return;
    final again = await confirm(
      context,
      'Tính toán lại lịch?',
      'Đã lưu lãi suất theo tháng. Lịch đang áp dụng chưa thay đổi. Tạo lịch xem trước theo lãi suất mới?',
      ok: 'Tính toán lại',
    );
    if (again && context.mounted) await _recalculate(context, l);
  }

  Widget _schedule(BuildContext context, dynamic l) {
    final rows = List.from(l['schedule_version']?['rows'] ?? []);
    final cs = Theme.of(context).colorScheme;
    return ListView.separated(
      itemCount: rows.length + 1,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) {
        if (i == 0) {
          final v = l['schedule_version'];
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              'Phiên bản v${v?['version_number']} · ${v?['is_bank_official'] == true ? 'Lịch ngân hàng' : 'Số dự kiến'} · ${rows.length} kỳ',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          );
        }
        final r = rows[i - 1];
        final status = r['status'];
        final color = status == 'paid'
            ? const Color(0xFF2E7D32)
            : status == 'partial'
            ? Colors.orange
            : (DateTime.tryParse(r['due_date'])?.isBefore(DateTime.now()) ?? false)
            ? cs.error
            : cs.outline;
        return ListTile(
          dense: true,
          leading: CircleAvatar(radius: 16, child: Text('${r['period_no']}', style: const TextStyle(fontSize: 12))),
          title: Text('${dateVn(r['due_date'])}${r['is_manual'] == true ? ' ✎' : ''}'),
          subtitle: Text(
            'Gốc ${money(r['planned_principal'])} · Lãi ${money(r['planned_interest'])}'
            '${r['applied_rate'] != null ? ' (${toNum(r['applied_rate'])}%)' : ''}'
            '${toNum(r['planned_fee']) > 0 ? ' · Phí ${money(r['planned_fee'])}' : ''}'
            '${toNum(r['prepay_principal']) > 0 ? '\nGồm trả trước ${money(r['prepay_principal'])}' : ''}',
          ),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(money(r['planned_total']), style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(scheduleStatusLabels[status] ?? status, style: TextStyle(color: color, fontSize: 11)),
            ],
          ),
          onTap: () => _rowDetail(context, r),
        );
      },
    );
  }

  Widget _payments(BuildContext context, dynamic l) {
    final list = List.from(l['payments']);
    if (list.isEmpty) return const EmptyState('Chưa có thanh toán.');
    const types = {'regular': 'Trả định kỳ', 'prepayment': 'Trả trước một phần', 'settlement': 'Tất toán'};
    return ListView(
      children: [
        for (final p in list)
          ListTile(
            title: Text(
              '${types[p['payment_type']]} · ${money(p['total_paid'])}',
              style: p['status'] == 'cancelled' ? const TextStyle(decoration: TextDecoration.lineThrough) : null,
            ),
            subtitle: Text(
              '${dateVn(p['payment_date'])} · Gốc ${money(p['principal_paid'])} · Lãi ${money(p['interest_paid'])}'
              ' · Phí ${money(p['fee_paid'])}${p['status'] != 'confirmed' ? ' · ${txStatusLabels[p['status']]}' : ''}',
            ),
          ),
      ],
    );
  }

  // ---------------------------------------------------------------- actions

  Future<void> _rowDetail(BuildContext context, dynamic r) async {
    final editable = r['status'] == 'unpaid' && !context.read<AppState>().isMember;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Kỳ ${r['period_no']} · ${dateVn(r['due_date'])}', style: Theme.of(c).textTheme.titleLarge),
              const SizedBox(height: 8),
              KV('Dư nợ gốc đầu kỳ', money(r['opening_principal'])),
              if (r['applied_rate'] != null) KV('Lãi suất kỳ', '${toNum(r['applied_rate'])}%/năm'),
              if (r['interest_days'] != null) KV('Số ngày tính lãi', '${r['interest_days']}'),
              KV('Gốc dự kiến', money(r['planned_principal'])),
              KV('Lãi dự kiến', money(r['planned_interest'])),
              KV('Phí dự kiến', money(r['planned_fee'])),
              KV('Tổng dự kiến', money(r['planned_total']), bold: true),
              const Divider(),
              KV('Gốc thực tế', money(r['actual_principal'])),
              KV('Lãi thực tế', money(r['actual_interest'])),
              KV('Phí thực tế', money(r['actual_fee'])),
              KV('Còn phải trả kỳ', money(r['remaining_due']), bold: true),
              if (r['paid_date'] != null) KV('Ngày thanh toán', dateVn(r['paid_date'])),
              KV('Dư nợ gốc cuối kỳ', money(r['closing_principal'])),
              if (r['note'] != null) KV('Ghi chú', r['note']),
              const SizedBox(height: 12),
              if (editable)
                OutlinedButton.icon(
                  icon: const Icon(Icons.edit),
                  label: const Text('Chỉnh sửa thủ công'),
                  onPressed: () {
                    Navigator.pop(c);
                    _editRow(context, r);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editRow(BuildContext context, dynamic r) async {
    final s = context.read<AppState>();
    final principal = TextEditingController(text: moneyInput(r['planned_principal']));
    final interest = TextEditingController(text: moneyInput(r['planned_interest']));
    final fee = TextEditingController(text: moneyInput(r['planned_fee']));
    final reason = TextEditingController();
    var due = DateTime.parse(r['due_date']);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AppDialog(
          title: Text('Sửa kỳ ${r['period_no']}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DateField(label: 'Ngày đến hạn', value: due, onChanged: (d) => set(() => due = d)),
                MoneyField(controller: principal, label: 'Gốc dự kiến', allowZero: true),
                MoneyField(controller: interest, label: 'Lãi dự kiến', allowZero: true),
                MoneyField(controller: fee, label: 'Phí dự kiến', allowZero: true, required: false),
                TextField(
                  controller: reason,
                  decoration: const InputDecoration(labelText: 'Lý do chỉnh sửa *'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Lưu')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    await runAction(
      context,
      () => s.api.put(s.api.f('loans/$id/schedules/${r['id']}'), {
        'due_date': dateIso(due),
        'planned_principal': parseMoney(principal.text) ?? 0,
        'planned_interest': parseMoney(interest.text) ?? 0,
        'planned_fee': parseMoney(fee.text) ?? 0,
        'reason': reason.text.trim().isEmpty ? null : reason.text.trim(),
      }),
      success: 'Đã cập nhật kỳ trả nợ',
    );
  }

  Future<void> _editLoan(BuildContext context, dynamic l) async {
    final s = context.read<AppState>();
    final name = TextEditingController(text: l['name']);
    final lender = TextEditingController(text: l['lender']);
    final contract = TextEditingController(text: l['contract_no'] ?? '');
    final original = TextEditingController(text: moneyInput(l['original_principal']));
    final tracking = TextEditingController(text: moneyInput(l['tracking_principal']));
    final rate = TextEditingController(text: '${toNum(l['annual_interest_rate'])}');
    final note = TextEditingController(text: l['note'] ?? '');
    final feeRate = TextEditingController(
      text: l['prepayment_fee_rate'] != null ? '${toNum(l['prepayment_fee_rate'])}' : '',
    );
    var disbursed = DateTime.parse(l['disbursed_at']);
    var trackingStart = DateTime.parse(l['tracking_start_date']);
    var firstPayment = DateTime.parse(l['first_payment_date']);
    var maturity =
        DateTime.tryParse('${l['maturity_date'] ?? l['projected_end_date']}') ??
        maturityFrom(firstPayment, toNum(l['term_periods']).toInt());
    var status = l['status'] as String;
    var interestType = l['interest_type'] as String;
    var method = l['repayment_method'] as String;
    var interestMethod = (l['interest_method'] ?? 'reducing_balance') as String;
    var dayCount = (l['day_count'] ?? 'actual_365') as String;
    int? assigneeId = l['assignee_id'];
    double? dec(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.'));
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AppDialog(
          title: const Text('Chỉnh sửa thông tin'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Tên khoản vay'),
                ),
                TextField(
                  controller: lender,
                  decoration: const InputDecoration(labelText: 'Ngân hàng'),
                ),
                TextField(
                  controller: contract,
                  decoration: const InputDecoration(labelText: 'Số hợp đồng'),
                ),
                DateField(label: 'Ngày giải ngân', value: disbursed, onChanged: (d) => set(() => disbursed = d)),
                MoneyField(controller: original, label: 'Số tiền vay ban đầu', icon: Icons.account_balance_rounded),
                MoneyField(
                  controller: tracking,
                  label: 'Dư nợ gốc hiện tại',
                  icon: Icons.flag_rounded,
                  helper: 'Đã trừ các lần tất toán trước đó; lịch tính lại từ số này',
                ),
                DateField(
                  label: 'Kỳ trả gần nhất (đã trả)',
                  value: trackingStart,
                  onChanged: (d) => set(() => trackingStart = d),
                ),
                TextField(
                  controller: rate,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Lãi suất (%/năm)'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: interestType,
                  decoration: const InputDecoration(labelText: 'Loại lãi suất'),
                  items: const [
                    DropdownMenuItem(value: 'fixed', child: Text('Cố định')),
                    DropdownMenuItem(value: 'floating', child: Text('Thả nổi')),
                  ],
                  onChanged: (v) => set(() => interestType = v!),
                ),
                DropdownButtonFormField<String>(
                  initialValue: method,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Cách trả gốc'),
                  items: [
                    for (final e in loanMethodLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (v) => set(() => method = v!),
                ),
                DropdownButtonFormField<String>(
                  initialValue: interestMethod,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Tính lãi theo'),
                  items: [
                    for (final e in interestMethodLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (v) => set(() => interestMethod = v!),
                ),
                DropdownButtonFormField<String>(
                  initialValue: dayCount,
                  decoration: const InputDecoration(labelText: 'Cách đếm ngày'),
                  items: const [
                    DropdownMenuItem(value: 'actual_365', child: Text('Thực tế/365')),
                    DropdownMenuItem(value: 'actual_360', child: Text('Thực tế/360')),
                    DropdownMenuItem(value: '30_360', child: Text('30/360')),
                  ],
                  onChanged: (v) => set(() => dayCount = v!),
                ),
                DateField(
                  label: 'Ngày trả kỳ đầu (trả hàng tháng ngày ${firstPayment.day})',
                  value: firstPayment,
                  onChanged: (d) => set(() => firstPayment = d),
                ),
                DateField(label: 'Ngày đáo hạn', value: maturity, onChanged: (d) => set(() => maturity = d)),
                Align(
                  alignment: Alignment.centerLeft,
                  child: IconText(
                    Icons.event_repeat_rounded,
                    maturity.isBefore(firstPayment)
                        ? 'Ngày đáo hạn phải sau kỳ đầu'
                        : 'Tổng ${periodsUntil(firstPayment, maturity)} kỳ',
                    size: 12,
                  ),
                ),
                TextField(
                  controller: feeRate,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Phí trả trước hạn (%)'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: status,
                  decoration: const InputDecoration(labelText: 'Trạng thái'),
                  items: [
                    for (final e in loanStatusLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (v) => set(() => status = v!),
                ),
                AssigneeField(value: assigneeId, onChanged: (v) => set(() => assigneeId = v)),
                TextField(
                  controller: note,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Ghi chú'),
                ),
                const InfoNote(
                  'Lưu sẽ tạo lại lịch từ dư nợ hiện tại đến ngày đáo hạn (số kỳ đếm từ ngày trả kỳ đầu). '
                  'Nếu đã ghi nhận thanh toán trên app, hãy dùng "Khớp với ngân hàng".',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Lưu')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    final res = await runAction(
      context,
      () => s.api.put(s.api.f('loans/$id'), {
        'name': name.text.trim(),
        'lender': lender.text.trim(),
        'contract_no': contract.text.trim().isEmpty ? null : contract.text.trim(),
        'disbursed_at': dateIso(disbursed),
        'original_principal': parseMoney(original.text) ?? l['original_principal'],
        'tracking_principal': parseMoney(tracking.text) ?? l['tracking_principal'],
        'tracking_start_date': dateIso(trackingStart),
        'annual_interest_rate': dec(rate) ?? l['annual_interest_rate'],
        'interest_type': interestType,
        'repayment_method': method,
        'interest_method': interestMethod,
        'day_count': dayCount,
        'first_payment_date': dateIso(firstPayment),
        if (!maturity.isBefore(firstPayment)) 'term_periods': periodsUntil(firstPayment, maturity),
        'maturity_date': dateIso(maturity),
        'prepayment_fee_rate': feeRate.text.trim().isEmpty ? null : dec(feeRate),
        'status': status,
        'note': note.text.trim().isEmpty ? null : note.text.trim(),
        'assignee_id': assigneeId,
      }),
      success: 'Đã lưu',
    );
    if (res is Map && res['warning'] != null && context.mounted) showError(context, res['warning']);
  }

  /// Khớp với ngân hàng chỉ từ: ngày trả kỳ tới, số tiền kỳ tới, ngày đáo hạn. Không cần biết số kỳ.
  /// Số kỳ còn lại và dư nợ gốc được tính tự động; các kỳ trước xem như đã trả (không tạo giao dịch).
  Future<void> _syncBank(BuildContext context, dynamic l) async {
    final s = context.read<AppState>();
    final next = l['next_due'];
    final amount = TextEditingController(text: moneyInput(next?['planned_total']));
    final outstanding = TextEditingController();
    final rate = TextEditingController(text: '${toNum(l['current_rate'] ?? l['annual_interest_rate'])}');
    var due = DateTime.tryParse('${next?['due_date']}') ?? DateTime.now();
    var maturity =
        DateTime.tryParse('${l['maturity_date'] ?? l['projected_end_date']}') ??
        DateTime(due.year + 1, due.month, due.day);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          final n = (maturity.year * 12 + maturity.month) - (due.year * 12 + due.month) + 1;
          return AppDialog(
            icon: const Icon(Icons.sync_rounded),
            title: const Text('Khớp với ngân hàng'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DateField(label: 'Ngày trả kỳ tới', value: due, onChanged: (d) => set(() => due = d)),
                  MoneyField(
                    controller: amount,
                    label: 'Số tiền phải trả kỳ tới (gốc + lãi)',
                    icon: Icons.payments_rounded,
                  ),
                  DateField(label: 'Ngày đáo hạn', value: maturity, onChanged: (d) => set(() => maturity = d)),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: IconText(
                      Icons.event_repeat_rounded,
                      n >= 1 ? 'Còn $n kỳ (kể cả kỳ tới)' : 'Ngày đáo hạn phải sau kỳ tới',
                      color: n >= 1 ? null : AppColors.expense,
                    ),
                  ),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    shape: const Border(),
                    title: const Text('Tùy chọn', style: TextStyle(fontSize: 14)),
                    children: [
                      TextField(
                        controller: rate,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Lãi suất hiện tại (%/năm)'),
                      ),
                      MoneyField(
                        controller: outstanding,
                        label: 'Dư nợ gốc (nếu biết)',
                        required: false,
                        icon: Icons.account_balance_rounded,
                        helper: 'Để trống = tự tính từ số tiền kỳ tới',
                      ),
                    ],
                  ),
                  const InfoNote(
                    'Các kỳ trước kỳ tới xem như đã thanh toán (không tạo giao dịch, không trừ tiền); '
                    'app chỉ ghi nhận từ kỳ tới.',
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
              FilledButton(
                onPressed: n >= 1 ? () => Navigator.pop(c, true) : null,
                child: const Text('Khớp & áp dụng'),
              ),
            ],
          );
        },
      ),
    );
    if (ok != true || !context.mounted) return;
    await runAction(
      context,
      () => s.api.post(s.api.f('loans/$id/sync-bank'), {
        'next_due_date': dateIso(due),
        'next_amount': parseMoney(amount.text),
        'maturity_date': dateIso(maturity),
        'outstanding_principal': parseMoney(outstanding.text),
        'annual_interest_rate': double.tryParse(rate.text.trim().replaceAll(',', '.')),
        'payment_day': due.day,
      }),
      success: 'Đã khớp lịch trả nợ với ngân hàng',
    );
  }

  Future<List> _accounts(BuildContext context) async {
    final s = context.read<AppState>();
    return List.from(await s.api.get(s.api.f('accounts')));
  }

  Future<void> _recordPayment(BuildContext context, dynamic l) async {
    final s = context.read<AppState>();
    final accounts = await _accounts(context);
    if (!context.mounted) return;
    final next = l['next_due'];
    final principal = TextEditingController(
      text: next != null ? moneyInput(toNum(next['planned_principal']) - toNum(next['actual_principal'])) : '',
    );
    final interest = TextEditingController(
      text: next != null ? moneyInput(toNum(next['planned_interest']) - toNum(next['actual_interest'])) : '',
    );
    final fee = TextEditingController(
      text: next != null ? moneyInput(toNum(next['planned_fee']) - toNum(next['actual_fee'])) : '0',
    );
    int? accountId = accounts.isNotEmpty
        ? accounts.firstWhere((a) => a['type'] == 'bank', orElse: () => accounts.first)['id']
        : null;
    var date = DateTime.now();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AppDialog(
          icon: const Icon(Icons.payments_rounded),
          title: Text('Ghi nhận thanh toán${next != null ? ' kỳ ${next['period_no']}' : ''}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const InfoNote(
                  'Phần gốc làm giảm dư nợ (không phải chi tiêu). Phần lãi/phí là chi phí tài chính. '
                  'Nhập theo số ngân hàng thực thu.',
                ),
                DropdownButtonFormField<int>(
                  initialValue: accountId,
                  decoration: const InputDecoration(labelText: 'Tài khoản trả'),
                  items: [for (final a in accounts) DropdownMenuItem(value: a['id'] as int, child: Text(a['name']))],
                  onChanged: (v) => set(() => accountId = v),
                ),
                DateField(label: 'Ngày thanh toán', value: date, onChanged: (d) => set(() => date = d)),
                MoneyField(controller: principal, label: 'Gốc', allowZero: true, required: false),
                MoneyField(controller: interest, label: 'Lãi', allowZero: true, required: false),
                MoneyField(controller: fee, label: 'Phí', allowZero: true, required: false),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Ghi nhận')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    await runAction(
      context,
      () => s.api.post(s.api.f('loans/$id/payments'), {
        'liability_schedule_id': next?['id'],
        'financial_account_id': accountId,
        'payment_date': dateIso(date),
        'principal_paid': parseMoney(principal.text) ?? 0,
        'interest_paid': parseMoney(interest.text) ?? 0,
        'fee_paid': parseMoney(fee.text) ?? 0,
      }),
      success: 'Đã ghi nhận thanh toán',
    );
  }

  Future<void> _prepay(BuildContext context, dynamic l) async {
    final s = context.read<AppState>();
    final accounts = await _accounts(context);
    if (!context.mounted) return;
    final principal = TextEditingController();
    final interest = TextEditingController();
    final fee = TextEditingController();
    int? accountId = accounts.isNotEmpty
        ? accounts.firstWhere((a) => a['type'] == 'bank', orElse: () => accounts.first)['id']
        : null;
    var date = DateTime.now();
    var mode = 'reduce_payment';
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AppDialog(
          icon: const Icon(Icons.fast_forward_rounded),
          title: const Text('Tất toán trước hạn'),
          content: SingleChildScrollView(
            child: Form(
              key: key,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  KV('Dư nợ gốc hiện tại', money(l['outstanding_principal']), bold: true),
                  DateField(label: 'Ngày trả trước', value: date, onChanged: (d) => set(() => date = d)),
                  Row(
                    children: [
                      Expanded(
                        child: MoneyField(controller: principal, label: 'Số gốc ngân hàng ghi giảm'),
                      ),
                      TextButton(
                        onPressed: () => set(() => principal.text = moneyInput(l['outstanding_principal'])),
                        child: const Text('Toàn bộ'),
                      ),
                    ],
                  ),
                  MoneyField(controller: interest, label: 'Lãi đến ngày trả (nếu có)', required: false),
                  MoneyField(
                    controller: fee,
                    label: 'Phí trả trước hạn',
                    required: false,
                    helper:
                        'Để trống để tính theo tỷ lệ ${l['prepayment_fee_rate'] != null ? '${toNum(l['prepayment_fee_rate'])}%' : '(chưa cấu hình)'}',
                  ),
                  DropdownButtonFormField<int>(
                    initialValue: accountId,
                    decoration: const InputDecoration(labelText: 'Tài khoản thanh toán'),
                    items: [for (final a in accounts) DropdownMenuItem(value: a['id'] as int, child: Text(a['name']))],
                    onChanged: (v) => set(() => accountId = v),
                  ),
                  const SizedBox(height: 8),
                  Text('Cách áp dụng', style: Theme.of(c).textTheme.labelLarge),
                  RadioGroup<String>(
                    groupValue: mode,
                    onChanged: (v) => set(() => mode = v!),
                    child: const Column(
                      children: [
                        RadioListTile(
                          value: 'reduce_payment',
                          title: Text('Giảm số tiền trả hàng tháng'),
                          subtitle: Text('Giữ nguyên thời hạn vay'),
                        ),
                        RadioListTile(
                          value: 'reduce_term',
                          title: Text('Rút ngắn thời hạn vay'),
                          subtitle: Text('Giữ mức trả hàng tháng'),
                        ),
                      ],
                    ),
                  ),
                  const InfoNote('Hệ thống tạo lịch xem trước để so sánh. Tiền chỉ bị trừ khi bạn xác nhận áp dụng.'),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
            FilledButton(
              onPressed: () => key.currentState!.validate() ? Navigator.pop(c, true) : null,
              child: const Text('Xem trước lịch mới'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    final res = await runAction(
      context,
      () => s.api.post(s.api.f('loans/$id/prepayments'), {
        'payment_date': dateIso(date),
        'principal_amount': parseMoney(principal.text),
        if (interest.text.isNotEmpty) 'interest_amount': parseMoney(interest.text),
        if (fee.text.isNotEmpty) 'fee_amount': parseMoney(fee.text),
        'financial_account_id': accountId,
        'mode': mode,
      }),
    );
    if (res != null && context.mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => LoanPreviewScreen(loanId: id, versionId: res['version']['id'], result: res),
        ),
      );
    }
  }

  Future<void> _recalculate(BuildContext context, dynamic l) async {
    final s = context.read<AppState>();
    final rate = TextEditingController(text: '${toNum(l['annual_interest_rate'])}');
    DateTime? maturity;
    // Số kỳ còn lại tính từ kỳ chưa trả gần nhất đến ngày đáo hạn mới.
    final nextDue = l['next_due'] != null
        ? DateTime.parse(l['next_due']['due_date'])
        : DateTime(DateTime.now().year, DateTime.now().month + 1, DateTime.now().day);
    final fixed = TextEditingController();
    final reason = TextEditingController();
    var mode = 'reduce_payment';
    var method = l['repayment_method'] == 'custom' ? 'equal_principal' : l['repayment_method'] as String;
    var interestMethod = (l['interest_method'] ?? 'reducing_balance') as String;
    final hasRatePeriods = List.from(l['rate_periods'] ?? []).isNotEmpty;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AppDialog(
          title: const Text('Tính toán lại'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: rate,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: hasRatePeriods ? 'Lãi suất cơ sở (%/năm)' : 'Lãi suất áp dụng (%/năm)',
                    helperText: hasRatePeriods ? 'Các tháng đã thiết lập lãi riêng vẫn dùng mức riêng' : null,
                    helperMaxLines: 2,
                  ),
                ),
                DropdownButtonFormField<String>(
                  initialValue: method,
                  decoration: const InputDecoration(labelText: 'Phương thức trả gốc'),
                  items: [
                    for (final e in loanMethodLabels.entries.where((e) => e.key != 'custom'))
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (v) => set(() {
                    method = v!;
                    if (method == 'annuity') interestMethod = 'reducing_balance';
                  }),
                ),
                DropdownButtonFormField<String>(
                  key: ValueKey('im-$method'),
                  initialValue: interestMethod,
                  decoration: const InputDecoration(labelText: 'Phương pháp tính lãi'),
                  items: [
                    for (final e in interestMethodLabels.entries)
                      DropdownMenuItem(
                        value: e.key,
                        enabled: !(e.key == 'flat' && method == 'annuity'),
                        child: Text(e.value),
                      ),
                  ],
                  onChanged: (v) => set(() => interestMethod = v!),
                ),
                DropdownButtonFormField<String>(
                  initialValue: mode,
                  decoration: const InputDecoration(labelText: 'Cách tính'),
                  items: const [
                    DropdownMenuItem(value: 'reduce_payment', child: Text('Giữ số kỳ, tính lại số tiền')),
                    DropdownMenuItem(value: 'reduce_term', child: Text('Giữ số tiền, tính lại số kỳ')),
                  ],
                  onChanged: (v) => set(() => mode = v!),
                ),
                if (mode == 'reduce_payment')
                  Row(
                    children: [
                      Expanded(
                        child: DateField(
                          label: maturity == null ? 'Ngày đáo hạn (giữ nguyên)' : 'Ngày đáo hạn mới',
                          value:
                              maturity ??
                              (DateTime.tryParse('${l['maturity_date'] ?? l['projected_end_date']}') ?? nextDue),
                          onChanged: (d) => set(() => maturity = d),
                        ),
                      ),
                      if (maturity != null)
                        IconButton(
                          tooltip: 'Giữ nguyên',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => set(() => maturity = null),
                        ),
                    ],
                  )
                else
                  MoneyField(
                    controller: fixed,
                    label: method == 'annuity' ? 'Số tiền trả mỗi kỳ' : 'Gốc trả mỗi kỳ',
                    required: false,
                    helper: 'Để trống = giữ như hiện tại',
                  ),
                TextField(
                  controller: reason,
                  decoration: const InputDecoration(labelText: 'Lý do tính lại'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Xem trước')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    final res = await runAction(
      context,
      () => s.api.post(s.api.f('loans/$id/recalculate'), {
        'mode': mode,
        'repayment_method': method,
        'interest_method': interestMethod,
        'annual_interest_rate': double.tryParse(rate.text.replaceAll(',', '.')),
        if (mode == 'reduce_payment' && maturity != null) 'remaining_periods': periodsUntil(nextDue, maturity!),
        if (mode == 'reduce_payment' && maturity != null) 'maturity_date': dateIso(maturity!),
        if (fixed.text.trim().isNotEmpty) 'fixed_amount': parseMoney(fixed.text),
        'reason': reason.text.trim().isEmpty ? null : reason.text.trim(),
      }),
    );
    if (res != null && context.mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => LoanPreviewScreen(loanId: id, versionId: res['version']['id'], result: res),
        ),
      );
    }
  }
}

/// Màn hình xem trước lịch mới: so sánh trước/sau, xác nhận áp dụng hoặc hủy.
class LoanPreviewScreen extends StatelessWidget {
  const LoanPreviewScreen({super.key, required this.loanId, required this.versionId, this.result});

  final int loanId;
  final int versionId;
  final dynamic result;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(title: Text(result == null ? 'Lịch trả nợ dự kiến' : 'Xem trước lịch trả nợ')),
      body: ContentWidth(
        child: AsyncView(
          watchMonth: false,
          load: () => s.api.get(s.api.f('loans/$loanId/versions/$versionId')),
          builder: (context, v, reload) {
            final rows = List.from(v['rows']);
            final cmp = result?['comparison'];
            final warnings = List<String>.from(result?['warnings'] ?? []);
            final prepayment = result?['prepayment'];
            final plan = result?['prepay_plan'];
            final isPreview = v['status'] == 'preview';
            return ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                SectionCard(
                  title: 'v${v['version_number']} · ${v['reason'] ?? ''}',
                  child: Column(
                    children: [
                      KV(
                        'Trạng thái',
                        {
                              'preview': 'Xem trước',
                              'applied': 'Đang áp dụng',
                              'superseded': 'Đã thay thế',
                              'cancelled': 'Đã hủy',
                            }[v['status']] ??
                            v['status'],
                      ),
                      KV('Tổng lãi còn lại dự kiến', money(v['total_remaining_interest'])),
                      if (v['projected_end_date'] != null) KV('Ngày đáo hạn', dateVn(v['projected_end_date'])),
                    ],
                  ),
                ),
                for (final w in warnings)
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: InfoNote(w, warning: true)),
                if (prepayment != null)
                  SectionCard(
                    title: 'Khoản trả trước',
                    child: Column(
                      children: [
                        KV('Gốc ghi giảm', money(prepayment['principal_paid'])),
                        KV('Lãi', money(prepayment['interest_paid'])),
                        KV('Phí trả trước hạn', money(prepayment['fee_paid'])),
                        KV('Tổng tiền thanh toán', money(prepayment['total_paid']), bold: true),
                      ],
                    ),
                  ),
                if (plan != null)
                  SectionCard(
                    title: 'Kế hoạch trả trước kỳ ${plan['period_no']} (${dateVn(plan['due_date'])})',
                    child: Column(
                      children: [
                        KV('Gốc của tháng', money(plan['regular_principal'])),
                        KV('Lãi của tháng', money(plan['interest'])),
                        KV('Gốc trả thêm', money(plan['extra_principal'])),
                        if (toNum(plan['fee']) > 0) KV('Phí trả trước hạn', money(plan['fee'])),
                        KV('Tổng kỳ này', money(plan['total']), bold: true),
                      ],
                    ),
                  ),
                if (cmp != null) _comparison(context, cmp),
                SectionCard(
                  title: 'Lịch mới (${rows.length} kỳ)',
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
                  child: Column(
                    children: [
                      for (final r in rows)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Text('${r['period_no']}'),
                          title: Text(dateVn(r['due_date'])),
                          subtitle: Text(
                            'Gốc ${money(r['planned_principal'])} · Lãi ${money(r['planned_interest'])}'
                            '${toNum(r['prepay_principal']) > 0 ? '\nGồm trả trước ${money(r['prepay_principal'])}' : ''}',
                          ),
                          trailing: Text(
                            r['status'] == 'unpaid'
                                ? money(r['planned_total'])
                                : (scheduleStatusLabels[r['status']] ?? ''),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                    ],
                  ),
                ),
                if (isPreview && !context.read<AppState>().isMember)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () async {
                              final r = await runAction(
                                context,
                                () => s.api.post(s.api.f('loans/$loanId/versions/$versionId/cancel')),
                                success: 'Đã hủy bản xem trước',
                              );
                              if (r != null && context.mounted) Navigator.pop(context);
                            },
                            child: const Text('Hủy bản xem trước'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            onPressed: () async {
                              final ok = await confirm(
                                context,
                                'Xác nhận áp dụng?',
                                'Lịch hiện tại được lưu vào lịch sử và lịch mới sẽ được áp dụng.'
                                    '${prepayment != null ? '\nTài khoản sẽ bị trừ ${money(prepayment['total_paid'])}.' : ''}'
                                    '${plan != null ? '\nKế hoạch các tháng cập nhật theo lịch mới; tiền chỉ bị trừ khi tích "Đã thanh toán".' : ''}',
                              );
                              if (!ok || !context.mounted) return;
                              final r = await runAction(
                                context,
                                () => s.api.post(s.api.f('loans/$loanId/versions/$versionId/apply')),
                                success: 'Đã áp dụng lịch mới',
                              );
                              if (r != null && context.mounted) Navigator.pop(context);
                            },
                            child: const Text('Xác nhận áp dụng'),
                          ),
                        ),
                      ],
                    ),
                  ),
                // Bản cũ (đã thay thế / đã hủy): áp dụng lại vào hiện tại hoặc xoá khỏi lịch sử.
                if (!isPreview && v['status'] != 'applied' && !context.read<AppState>().isMember)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(foregroundColor: AppColors.expense),
                            icon: const Icon(Icons.delete_outline_rounded),
                            label: const Text('Xoá bản này'),
                            onPressed: () async {
                              if (await deleteLoanVersion(context, loanId, v) && context.mounted) {
                                Navigator.pop(context);
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton.icon(
                            icon: const Icon(Icons.restore_rounded),
                            label: const Text('Áp dụng bản này'),
                            onPressed: () async {
                              final r = await runAction(
                                context,
                                () => s.api.post(s.api.f('loans/$loanId/versions/$versionId/restore')),
                              );
                              if (r == null || !context.mounted) return;
                              // Bản xem trước mới: giữ các kỳ đã thanh toán, các kỳ sau theo bản này → so sánh rồi xác nhận.
                              Navigator.pushReplacement(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      LoanPreviewScreen(loanId: loanId, versionId: r['version']['id'], result: r),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _comparison(BuildContext context, dynamic cmp) {
    final a = cmp['current'];
    final b = cmp['new'];
    TableRow row(String label, String x, String y, {bool head = false}) => TableRow(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Text(label, style: TextStyle(fontWeight: head ? FontWeight.w600 : null)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Text(
            x,
            textAlign: TextAlign.right,
            style: TextStyle(fontWeight: head ? FontWeight.w600 : null),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Text(
            y,
            textAlign: TextAlign.right,
            style: TextStyle(fontWeight: head ? FontWeight.w600 : null),
          ),
        ),
      ],
    );
    return SectionCard(
      title: 'So sánh trước / sau',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Table(
            columnWidths: const {0: FlexColumnWidth(1.4), 1: FlexColumnWidth(1), 2: FlexColumnWidth(1)},
            children: [
              row('Chỉ tiêu', 'Hiện tại', 'Mới', head: true),
              row('Dư nợ gốc', moneyShort(a['outstanding_principal']), moneyShort(b['outstanding_principal'])),
              row(
                'Trả hàng tháng',
                money(a['monthly_payment'], symbol: false),
                money(b['monthly_payment'], symbol: false),
              ),
              row(
                'Tổng lãi còn lại',
                moneyShort(a['total_remaining_interest']),
                moneyShort(b['total_remaining_interest']),
              ),
              row('Ngày đáo hạn', dateVn(a['end_date']), dateVn(b['end_date'])),
              row(
                'Phí trả trước',
                money(a['prepayment_fee'], symbol: false),
                money(b['prepayment_fee'], symbol: false),
              ),
            ],
          ),
          const Divider(),
          KV(
            'Lãi dự kiến tiết kiệm',
            money(cmp['interest_saved']),
            color: moneyColor(context, toNum(cmp['interest_saved'])),
          ),
          if ((cmp['periods_reduced'] ?? 0) != 0) KV('Số tháng rút ngắn', '${cmp['periods_reduced']}'),
          if (toNum(cmp['payment_reduced']) != 0) KV('Giảm tiền trả mỗi tháng', money(cmp['payment_reduced'])),
          const SizedBox(height: 4),
          Text(cmp['assumption'] ?? '', style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// Xoá một bản trong lịch sử tính toán (không phải bản đang áp dụng). Trả về true nếu đã xoá.
Future<bool> deleteLoanVersion(BuildContext context, int loanId, dynamic v) async {
  final ok = await confirm(
    context,
    'Xoá bản v${v['version_number']}?',
    'Bản này bị xoá khỏi lịch sử tính toán. Lịch đang áp dụng không thay đổi.',
    ok: 'Xoá',
  );
  if (!ok || !context.mounted) return false;
  final s = context.read<AppState>();
  final r = await runAction(context, () async {
    await s.api.delete(s.api.f('loans/$loanId/versions/${v['id']}'));
    return true;
  }, success: 'Đã xoá');
  return r == true;
}

class LoanVersionsScreen extends StatelessWidget {
  const LoanVersionsScreen({super.key, required this.loanId});

  final int loanId;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    const statusLabels = {
      'preview': 'Xem trước',
      'applied': 'Đang áp dụng',
      'superseded': 'Đã thay thế',
      'cancelled': 'Đã hủy',
    };
    return Scaffold(
      appBar: AppBar(title: const Text('Lịch sử tính toán')),
      body: ContentWidth(
        child: AsyncView(
          watchMonth: false,
          load: () => s.api.get(s.api.f('loans/$loanId/versions')),
          builder: (context, data, reload) => ListView(
            children: [
              for (final v in List.from(data))
                ListTile(
                  leading: CircleAvatar(child: Text('v${v['version_number']}', style: const TextStyle(fontSize: 12))),
                  title: Text(v['reason'] ?? ''),
                  subtitle: Text(
                    '${statusLabels[v['status']]} · ${loanMethodLabels[v['calculation_method']] ?? v['calculation_method']}'
                    '\nLãi còn lại ${money(v['total_remaining_interest'])} · Đáo hạn ${dateVn(v['projected_end_date'])}'
                    '${v['creator'] != null ? ' · ${v['creator']['name']}' : ''}',
                  ),
                  isThreeLine: true,
                  trailing: v['status'] == 'applied' || s.isMember
                      ? null
                      : IconButton(
                          tooltip: 'Xoá bản này',
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () async {
                            if (await deleteLoanVersion(context, loanId, v)) reload();
                          },
                        ),
                  onTap: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => LoanPreviewScreen(loanId: loanId, versionId: v['id']),
                      ),
                    );
                    reload();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Thiết lập lãi suất theo từng tháng cho khoản vay.
class RatePeriodsScreen extends StatefulWidget {
  const RatePeriodsScreen({super.key, required this.loanId, required this.loan});

  final int loanId;
  final dynamic loan;

  @override
  State<RatePeriodsScreen> createState() => _RatePeriodsScreenState();
}

class _RatePeriodsScreenState extends State<RatePeriodsScreen> {
  final _form = GlobalKey<FormState>();
  late final List<RatePeriodInput> _items = [
    for (final p in List.from(widget.loan['rate_periods'] ?? [])) RatePeriodInput.fromJson(p),
  ];
  bool _busy = false;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final s = context.read<AppState>();
    setState(() => _busy = true);
    final r = await runAction(
      context,
      () => s.api.put(s.api.f('loans/${widget.loanId}/rate-periods'), {
        'rate_periods': _items.map((e) => e.toJson()).toList(),
      }),
    );
    if (mounted) setState(() => _busy = false);
    if (r != null && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Lãi suất theo tháng')),
      body: ContentWidth(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              KV('Lãi suất cơ sở', '${toNum(widget.loan['annual_interest_rate'])}%/năm'),
              const InfoNote(
                'Mỗi mức lãi áp dụng cho các kỳ trả nợ có ngày đến hạn từ tháng đã chọn trở đi, '
                'cho tới khi gặp mức tiếp theo. Có thể đặt riêng cho từng tháng. '
                'Kỳ trả góp đều (annuity) sẽ được tính lại số tiền khi lãi suất thay đổi.',
              ),
              RatePeriodsEditor(
                items: _items,
                defaultMonth: DateTime.tryParse(widget.loan['first_payment_date'] ?? ''),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _busy ? null : _save,
                child: const Padding(padding: EdgeInsets.all(12), child: Text('Lưu')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
