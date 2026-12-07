import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/responsive.dart';
import 'card_form_screen.dart';
import 'transaction_form_screen.dart';

const _entryLabels = {
  'purchase': 'Mua hàng',
  'fee': 'Phí',
  'interest': 'Lãi',
  'refund': 'Hoàn tiền',
  'adjustment': 'Điều chỉnh',
  'payment': 'Thanh toán',
};

class CardDetailScreen extends StatelessWidget {
  const CardDetailScreen({super.key, required this.id});

  final int id;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Thẻ tín dụng'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Sao kê'),
              Tab(text: 'Giao dịch'),
              Tab(text: 'Thanh toán'),
            ],
          ),
        ),
        body: ContentWidth(
          child: AsyncView(
            watchMonth: false,
            load: () async => [
              await s.api.get(s.api.f('credit-cards/$id')),
              await s.api.get(s.api.f('credit-cards/$id/entries'), query: {'per_page': 200}),
            ],
            builder: (context, d, reload) {
              final c = d[0];
              return NestedScrollView(
                headerSliverBuilder: (_, _) => [SliverToBoxAdapter(child: _summary(context, c))],
                body: TabBarView(
                  children: [
                    _statements(context, c),
                    _entries(context, List.from(d[1]['data'])),
                    _payments(context, c),
                  ],
                ),
              );
            },
          ),
        ),
        // Thành viên: nút thanh toán nằm trong thẻ tóm tắt (chỉ với thẻ do mình tạo).
        floatingActionButton: context.read<AppState>().isMember
            ? null
            : Builder(
                builder: (context) => FloatingActionButton.extended(
                  icon: const Icon(Icons.payments),
                  label: const Text('Thanh toán thẻ'),
                  onPressed: () => _pay(context, null),
                ),
              ),
      ),
    );
  }

  Widget _summary(BuildContext context, dynamic c) {
    final latest = c['latest_statement'];
    final canEdit = c['can_edit'] != false;
    final member = context.read<AppState>().isMember;
    return SectionCard(
      title: '${c['card_name']} · ${c['bank_name']}',
      trailing: canEdit
          ? IconButton(
              icon: const Icon(Icons.edit),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CardFormScreen(existing: c))),
            )
          : null,
      child: Column(
        children: [
          KV('Hạn mức', money(c['credit_limit'])),
          KV('Dư nợ hiện tại', money(c['current_debt']), bold: true),
          KV('Hạn mức còn lại', money(c['available_limit'])),
          KV('Phát sinh chưa lên sao kê', money(c['unbilled_amount'])),
          KV('Ngày chốt / trả sao kê', 'Ngày ${c['statement_day']} / ngày ${c['payment_due_day']} hằng tháng'),
          KV('Ngày chốt kỳ tới', dateVn(c['next_statement_date'])),
          if (c['next_payment_date'] != null) KV('Ngày trả sao kê kỳ tới', dateVn(c['next_payment_date'])),
          if (latest != null) ...[
            const Divider(),
            KV('Sao kê gần nhất (${dateVn(latest['statement_date'])})', money(latest['statement_amount'])),
            KV(
              'Số tiền cần thanh toán',
              money(latest['remaining_amount']),
              bold: true,
              color: toNum(latest['remaining_amount']) > 0 ? Theme.of(context).colorScheme.error : null,
            ),
            KV('Ngày đến hạn', dateVn(latest['due_date'])),
          ],
          const SizedBox(height: 4),
          Text(
            'Dư nợ hiện tại có thể khác số tiền sao kê đến hạn (gồm cả phát sinh sau ngày chốt).',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.add_shopping_cart, size: 18),
                  label: const Text('Chi bằng thẻ'),
                  onPressed: () =>
                      Navigator.push(context, MaterialPageRoute(builder: (_) => const TransactionFormScreen())),
                ),
              ),
              if (canEdit) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.receipt, size: 18),
                    label: const Text('Chốt sao kê'),
                    onPressed: () => _statementDialog(context, c),
                  ),
                ),
              ],
            ],
          ),
          if (member && canEdit) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                icon: const Icon(Icons.payments, size: 18),
                label: const Text('Thanh toán thẻ'),
                onPressed: () => _pay(context, null),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _statements(BuildContext context, dynamic c) {
    final list = List.from(c['statements']);
    if (list.isEmpty) return const EmptyState('Chưa có sao kê. Nhấn "Chốt sao kê" khi đến ngày chốt.');
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.only(bottom: 88),
      children: [
        for (final st in list)
          ListTile(
            title: Text('Kỳ ${dateVn(st['period_start'])} – ${dateVn(st['period_end'])}'),
            subtitle: Text(
              'Hạn ${dateVn(st['due_date'])} · ${statementStatusLabels[st['status']]}'
              '${st['minimum_due'] != null ? ' · Tối thiểu ${money(st['minimum_due'])}' : ''}'
              '\nĐã trả ${money(st['paid_amount'])}',
            ),
            isThreeLine: true,
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(money(st['statement_amount']), style: const TextStyle(fontWeight: FontWeight.w600)),
                if (toNum(st['remaining_amount']) > 0)
                  Text('Còn ${money(st['remaining_amount'])}', style: TextStyle(color: cs.error, fontSize: 12)),
              ],
            ),
            onTap: toNum(st['remaining_amount']) > 0 && c['can_edit'] != false ? () => _pay(context, st) : null,
          ),
      ],
    );
  }

  Widget _entries(BuildContext context, List entries) {
    if (entries.isEmpty) return const EmptyState('Chưa có giao dịch.');
    return ListView(
      padding: const EdgeInsets.only(bottom: 88),
      children: [
        for (final e in entries)
          ListTile(
            dense: true,
            title: Text(
              e['description'] ?? _entryLabels[e['entry_type']] ?? '',
              style: e['voided_at'] != null ? const TextStyle(decoration: TextDecoration.lineThrough) : null,
            ),
            subtitle: Text(
              '${dateVn(e['entry_date'])} · ${_entryLabels[e['entry_type']]}'
              '${e['credit_card_statement_id'] == null && e['entry_type'] != 'payment' ? ' · Chưa lên sao kê' : ''}',
            ),
            trailing: Text(
              money(e['amount']),
              style: TextStyle(color: toNum(e['amount']) < 0 ? const Color(0xFF2E7D32) : null),
            ),
          ),
      ],
    );
  }

  Widget _payments(BuildContext context, dynamic c) {
    final list = List.from(c['payments']);
    if (list.isEmpty) return const EmptyState('Chưa có thanh toán.');
    final s = context.read<AppState>();
    return ListView(
      padding: const EdgeInsets.only(bottom: 88),
      children: [
        for (final p in list)
          ListTile(
            title: Text(
              money(p['amount']),
              style: p['status'] == 'cancelled' ? const TextStyle(decoration: TextDecoration.lineThrough) : null,
            ),
            subtitle: Text(
              '${dateVn(p['payment_date'])} · từ ${p['account']?['name'] ?? ''}'
              '${p['status'] == 'cancelled' ? ' · Đã hủy' : ''}',
            ),
            trailing: p['status'] == 'cancelled' || c['can_edit'] == false
                ? null
                : IconButton(
                    icon: const Icon(Icons.undo),
                    tooltip: 'Hủy thanh toán',
                    onPressed: () async {
                      final ok = await confirm(
                        context,
                        'Hủy thanh toán?',
                        'Số dư tài khoản và dư nợ thẻ sẽ được hoàn lại.',
                      );
                      if (!ok) return;
                      if (!context.mounted) return;
                      await runAction(
                        context,
                        () => s.api.post(s.api.f('credit-cards/$id/payments/${p['id']}/cancel')),
                        success: 'Đã hủy thanh toán',
                      );
                    },
                  ),
          ),
      ],
    );
  }

  Future<void> _statementDialog(BuildContext context, dynamic c) async {
    final s = context.read<AppState>();
    final now = DateTime.now();
    final day = c['statement_day'] as int;
    var date = DateTime(now.year, now.month, day.clamp(1, DateUtils.getDaysInMonth(now.year, now.month)));
    if (date.isAfter(now)) {
      final prev = DateTime(now.year, now.month - 1);
      date = DateTime(prev.year, prev.month, day.clamp(1, DateUtils.getDaysInMonth(prev.year, prev.month)));
    }
    var manual = false;
    final amount = TextEditingController();
    final minimum = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c2) => StatefulBuilder(
        builder: (c2, set) => AppDialog(
          title: const Text('Chốt sao kê'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DateField(label: 'Ngày chốt', value: date, onChanged: (d) => set(() => date = d)),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Nhập số liệu ngân hàng'),
                  subtitle: Text(
                    manual ? 'Nhập tổng tiền sao kê theo ngân hàng' : 'Tự tổng hợp các giao dịch đến ngày chốt',
                  ),
                  value: manual,
                  onChanged: (v) => set(() => manual = v),
                ),
                if (manual) MoneyField(controller: amount, label: 'Tổng tiền sao kê'),
                MoneyField(controller: minimum, label: 'Thanh toán tối thiểu', required: false),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c2, false), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(c2, true), child: const Text('Chốt')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    await runAction(
      context,
      () => manual
          ? s.api.post(s.api.f('credit-cards/$id/statements'), {
              'statement_date': dateIso(date),
              'statement_amount': parseMoney(amount.text) ?? 0,
              'minimum_due': parseMoney(minimum.text),
            })
          : s.api.post(s.api.f('credit-cards/$id/statements/generate'), {
              'statement_date': dateIso(date),
              'minimum_due': parseMoney(minimum.text),
            }),
      success: 'Đã tạo sao kê',
    );
  }

  Future<void> _pay(BuildContext context, dynamic statement) async {
    final s = context.read<AppState>();
    final accounts = List.from(await s.api.get(s.api.f('accounts')));
    if (!context.mounted) return;
    int? accountId = accounts.isNotEmpty
        ? accounts.firstWhere((a) => a['type'] == 'bank', orElse: () => accounts.first)['id']
        : null;
    var date = DateTime.now();
    final amount = TextEditingController(text: statement != null ? moneyInput(statement['remaining_amount']) : '');
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AppDialog(
          icon: const Icon(Icons.credit_score_rounded),
          title: const Text('Thanh toán thẻ'),
          content: SingleChildScrollView(
            child: Form(
              key: key,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const InfoNote(
                    'Đây là thanh toán nợ thẻ, KHÔNG phải chi tiêu mới. '
                    'Tài khoản tiền giảm và dư nợ thẻ giảm tương ứng.',
                    warning: true,
                  ),
                  if (statement != null)
                    KV('Sao kê ${dateVn(statement['statement_date'])}', 'Còn ${money(statement['remaining_amount'])}'),
                  DropdownButtonFormField<int>(
                    initialValue: accountId,
                    decoration: const InputDecoration(labelText: 'Tài khoản thanh toán'),
                    items: [
                      for (final a in accounts)
                        DropdownMenuItem(
                          value: a['id'] as int,
                          child: Text('${a['name']} (${money(a['current_balance'])})'),
                        ),
                    ],
                    onChanged: (v) => set(() => accountId = v),
                    validator: (v) => v == null ? 'Chọn tài khoản' : null,
                  ),
                  DateField(label: 'Ngày thanh toán', value: date, onChanged: (d) => set(() => date = d)),
                  MoneyField(controller: amount, label: 'Số tiền', helper: 'Có thể thanh toán một phần'),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
            FilledButton(
              onPressed: () => key.currentState!.validate() ? Navigator.pop(c, true) : null,
              child: const Text('Ghi nhận thanh toán'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    await runAction(
      context,
      () => s.api.post(s.api.f('credit-cards/$id/payments'), {
        'financial_account_id': accountId,
        'payment_date': dateIso(date),
        'amount': parseMoney(amount.text),
        if (statement != null) 'credit_card_statement_id': statement['id'],
      }),
      success: 'Đã ghi nhận thanh toán thẻ',
    );
  }
}
