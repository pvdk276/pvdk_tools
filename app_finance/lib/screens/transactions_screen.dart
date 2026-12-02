import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import 'transaction_form_screen.dart';

class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({super.key});

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  String? _kind;
  String? _status;
  String? _method;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Giao dịch'),
        bottom: const PreferredSize(preferredSize: Size.fromHeight(44), child: MonthSelector()),
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                _filter('Loại', _kind, {
                  'expense': 'Chi',
                  'income': 'Thu',
                  'transfer': 'Chuyển khoản',
                }, (v) => setState(() => _kind = v)),
                _filter('Phương thức', _method, paymentMethodLabels, (v) => setState(() => _method = v)),
                _filter('Trạng thái', _status, txStatusLabels, (v) => setState(() => _status = v)),
              ],
            ),
          ),
          Expanded(
            child: AsyncView(
              key: ValueKey('$_kind$_status$_method'),
              load: () => s.api.get(
                s.api.f('transactions'),
                query: {
                  'year': s.year,
                  'month': s.monthNo,
                  'kind': _kind,
                  'status': _status,
                  'payment_method': _method,
                  'per_page': 200,
                },
              ),
              builder: (context, data, reload) {
                final list = List.from(data['data']);
                if (list.isEmpty) return ListView(children: const [EmptyState('Chưa có giao dịch trong tháng.')]);
                return ListView.separated(
                  padding: const EdgeInsets.only(bottom: 88),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, i) => TransactionTile(list[i]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _filter(String label, String? value, Map<String, String> options, ValueChanged<String?> onChanged) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: PopupMenuButton<String?>(
        onSelected: onChanged,
        itemBuilder: (_) => [
          const PopupMenuItem(value: null, child: Text('Tất cả')),
          for (final e in options.entries) PopupMenuItem(value: e.key, child: Text(e.value)),
        ],
        child: Chip(
          avatar: value != null ? const Icon(Icons.filter_alt, size: 16) : null,
          label: Text(value == null ? label : options[value]!),
        ),
      ),
    );
  }
}

class TransactionTile extends StatelessWidget {
  const TransactionTile(this.tx, {super.key});

  final dynamic tx;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final kind = tx['kind'];
    final cancelled = tx['status'] == 'cancelled';
    final color = cancelled
        ? cs.outline
        : kind == 'income'
        ? const Color(0xFF2E7D32)
        : kind == 'expense'
        ? cs.error
        : cs.primary;
    final sign = kind == 'income' ? '+' : (kind == 'expense' ? '−' : '');
    final title = tx['description']?.toString().isNotEmpty == true
        ? tx['description']
        : (tx['category']?['name'] ?? (kind == 'transfer' ? 'Chuyển khoản nội bộ' : ''));
    final source = kind == 'transfer'
        ? '${tx['account']?['name']} → ${tx['to_account']?['name']}'
        : tx['payment_method'] == 'credit_card'
        ? '💳 ${tx['credit_card']?['card_name'] ?? ''}'
        : (tx['account']?['name'] ?? paymentMethodLabels[tx['payment_method']] ?? '');
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: .12),
        child: Icon(
          kind == 'income' ? Icons.south_west : (kind == 'expense' ? Icons.north_east : Icons.swap_horiz),
          color: color,
          size: 20,
        ),
      ),
      title: Text(title, style: cancelled ? const TextStyle(decoration: TextDecoration.lineThrough) : null),
      subtitle: Text(
        [
          dateVn(tx['transaction_date']),
          if (tx['category'] != null && tx['description'] != null) tx['category']['name'],
          source,
          if (tx['status'] != 'confirmed') txStatusLabels[tx['status']],
          if (tx['expense_nature'] == 'financial') 'CP tài chính',
        ].where((e) => e != null && e.toString().isNotEmpty).join(' · '),
      ),
      trailing: Text(
        '$sign${money(tx['amount'])}',
        style: TextStyle(color: color, fontWeight: FontWeight.w600),
      ),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => TransactionDetailScreen(id: tx['id']))),
    );
  }
}

class TransactionDetailScreen extends StatelessWidget {
  const TransactionDetailScreen({super.key, required this.id});

  final int id;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('Chi tiết giao dịch')),
      body: AsyncView(
        watchMonth: false,
        load: () => s.api.get(s.api.f('transactions/$id')),
        builder: (context, tx, reload) => ListView(
          children: [
            SectionCard(
              child: Column(
                children: [
                  KV('Loại', {'expense': 'Chi', 'income': 'Thu', 'transfer': 'Chuyển khoản nội bộ'}[tx['kind']]!),
                  KV('Số tiền', money(tx['amount']), bold: true),
                  KV('Ngày', dateVn(tx['transaction_date'])),
                  if (tx['category'] != null) KV('Danh mục', tx['category']['name']),
                  if (tx['description'] != null) KV('Nội dung', tx['description']),
                  if (tx['kind'] == 'expense')
                    KV('Tính chất', tx['expense_nature'] == 'financial' ? 'Chi phí tài chính' : 'Chi tiêu tiêu dùng'),
                  if (tx['payment_method'] != null && tx['kind'] == 'expense')
                    KV('Phương thức', paymentMethodLabels[tx['payment_method']] ?? ''),
                  if (tx['account'] != null)
                    KV(tx['kind'] == 'transfer' ? 'Từ tài khoản' : 'Tài khoản', tx['account']['name']),
                  if (tx['to_account'] != null) KV('Đến tài khoản', tx['to_account']['name']),
                  if (tx['credit_card'] != null) KV('Thẻ', tx['credit_card']['card_name']),
                  if (tx['reference_no'] != null) KV('Mã giao dịch', tx['reference_no']),
                  KV('Trạng thái', txStatusLabels[tx['status']] ?? tx['status']),
                  if (tx['cancel_reason'] != null) KV('Lý do hủy', tx['cancel_reason']),
                  if (tx['creator'] != null) KV('Người tạo', tx['creator']['name']),
                  if (tx['note'] != null) KV('Ghi chú', tx['note']),
                ],
              ),
            ),
            if (tx['payment_method'] == 'credit_card' && tx['kind'] == 'expense')
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: InfoNote(
                  'Chi tiêu được ghi nhận ngay; dư nợ thẻ tăng; tiền tài khoản chưa bị trừ cho đến khi thanh toán thẻ.',
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (tx['status'] == 'draft') ...[
                    FilledButton.icon(
                      icon: const Icon(Icons.check),
                      label: const Text('Xác nhận'),
                      onPressed: () async {
                        await runAction(
                          context,
                          () => s.api.post(s.api.f('transactions/$id/confirm')),
                          success: 'Đã xác nhận',
                        );
                        reload();
                      },
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.edit),
                      label: const Text('Sửa'),
                      onPressed: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => TransactionFormScreen(existing: tx)),
                        );
                        reload();
                      },
                    ),
                  ],
                  if (tx['status'] == 'confirmed')
                    OutlinedButton.icon(
                      icon: const Icon(Icons.edit_note),
                      label: const Text('Sửa mô tả'),
                      onPressed: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => TransactionFormScreen(existing: tx)),
                        );
                        reload();
                      },
                    ),
                  if (tx['status'] != 'cancelled')
                    OutlinedButton.icon(
                      icon: const Icon(Icons.block),
                      label: const Text('Hủy giao dịch'),
                      style: OutlinedButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                      onPressed: () async {
                        final ok = await confirm(
                          context,
                          'Hủy giao dịch?',
                          'Giao dịch sẽ được đánh dấu hủy và đảo các bút toán số dư/dư nợ. Lịch sử vẫn được giữ lại.',
                          ok: 'Hủy giao dịch',
                        );
                        if (!ok || !context.mounted) return;
                        await runAction(
                          context,
                          () => s.api.post(s.api.f('transactions/$id/cancel')),
                          success: 'Đã hủy',
                        );
                        reload();
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
