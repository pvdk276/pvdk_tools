import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/icons.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import 'common.dart';

/// Mục 18.1 – khoản chi nhập vào chỉ được lưu; tích "Đã thanh toán" mới tính là thực tế đã chi.
///
/// Hộp thoại xác nhận: "Trừ số tiền này trực tiếp vào số tiền còn lại thực tế?"
///  - Đồng ý → đánh dấu đã thanh toán, trừ Còn lại thực tế; trừ số dư tài khoản / ghi nợ thẻ nếu bật.
///  - Hủy → không thay đổi.
/// Trả về lựa chọn trừ tài khoản, hoặc null nếu hủy.
Future<bool?> askPaid(
  BuildContext context, {
  required String title,
  String? category,
  String? amount,
  String? source,
  bool isCard = false,
  List<Widget> Function(StateSetter set)? fields,
}) async {
  var deductAccount = true;
  final key = GlobalKey<FormState>();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        icon: IconBubble(categoryIcon(category), color: colorFor(category), size: 48),
        title: Text('Đã thanh toán: $title'),
        content: Form(
          key: key,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (amount != null)
                  Text(
                    amount,
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.expense),
                  ),
                ...?fields?.call(set),
                const SizedBox(height: 10),
                const Text('Trừ số tiền này trực tiếp vào số tiền còn lại thực tế?', textAlign: TextAlign.center),
                if (source != null && source.isNotEmpty)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: Icon(isCard ? Icons.credit_card_rounded : Icons.account_balance_wallet_rounded),
                    title: Text(isCard ? 'Ghi nợ thẻ' : 'Trừ số dư tài khoản'),
                    subtitle: Text(source),
                    value: deductAccount,
                    onChanged: (v) => set(() => deductAccount = v),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
          FilledButton(
            onPressed: () => key.currentState!.validate() ? Navigator.pop(c, true) : null,
            child: const Text('Đồng ý'),
          ),
        ],
      ),
    ),
  );
  return ok == true ? deductAccount : null;
}

/// Khoản chi có thể tích "Đã thanh toán": đã lưu (không nháp, không hủy).
bool canMarkPaid(dynamic tx) => tx['kind'] == 'expense' && tx['status'] == 'confirmed';

bool isPaid(dynamic tx) => tx['paid_at'] != null;

String txSource(dynamic tx) =>
    tx['payment_method'] == 'credit_card' ? (tx['credit_card']?['card_name'] ?? '') : (tx['account']?['name'] ?? '');

Future<void> togglePaid(BuildContext context, dynamic tx, {VoidCallback? done}) async {
  final s = context.read<AppState>();
  final id = tx['id'];
  if (isPaid(tx)) {
    final ok = await confirm(
      context,
      'Bỏ đánh dấu đã thanh toán?',
      'Hoàn lại Còn lại thực tế${tx['paid_deduct_account'] == true ? ' và số dư tài khoản/dư nợ thẻ' : ''}. '
          'Khoản chi vẫn được lưu.',
      ok: 'Bỏ đánh dấu',
    );
    if (!ok || !context.mounted) return;
    await runAction(context, () => s.api.post(s.api.f('transactions/$id/unpay')));
    done?.call();
    return;
  }
  final cat = tx['category']?['name'];
  final deduct = await askPaid(
    context,
    title: (tx['description']?.toString().isNotEmpty == true ? tx['description'] : cat) ?? '',
    category: cat,
    amount: money(tx['amount']),
    source: txSource(tx),
    isCard: tx['payment_method'] == 'credit_card',
  );
  if (deduct == null || !context.mounted) return;
  await runAction(
    context,
    () => s.api.post(s.api.f('transactions/$id/pay'), {'deduct_account': deduct}),
    success: 'Đã thanh toán',
  );
  done?.call();
}

/// Checkbox "Đã thanh toán" của một khoản chi.
class PaidCheckbox extends StatelessWidget {
  const PaidCheckbox(this.tx, {super.key, this.done});

  final dynamic tx;
  final VoidCallback? done;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: isPaid(tx) ? 'Đã thanh toán' : 'Chưa thanh toán — tích để thanh toán',
    child: Checkbox(
      value: isPaid(tx),
      onChanged: (_) => togglePaid(context, tx, done: done),
    ),
  );
}
