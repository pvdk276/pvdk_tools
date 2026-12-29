import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/icons.dart';
import '../core/theme.dart';
import '../screens/planning_screens.dart';
import '../state/app_state.dart';
import 'common.dart';

/// Mục 18.1 – khoản chi nhập vào chỉ là ghi nhận; tích "Đã thanh toán" mới tính là đã chi.
///
/// Tích "Đã thanh toán" luôn trừ vào ví (nếu có) và tính vào Chi, Còn lại thực tế.
/// [recordOption] (tích khoản cố định chưa có số): cho chọn "Chỉ ghi nhận số thực tế" — lưu số tiền,
/// chưa thanh toán, chưa trừ ví; sau này tích "Đã thanh toán" mới trừ.
/// Trả về true = thanh toán, false = chỉ ghi nhận, null = hủy.
Future<bool?> askPaid(
  BuildContext context, {
  required String title,
  String? category,
  String? amount,
  String? source,
  bool isCard = false,
  bool cardAutoPay = false,
  bool recordOption = false,
  bool income = false,
  List<Widget> Function(StateSetter set)? fields,
}) async {
  // Khoản thu: "Đã nhận", cộng vào ví.
  final doneLabel = income ? 'Đã nhận' : 'Đã thanh toán';
  String effect(String? w) =>
      income ? (w != null ? 'Cộng $w' : 'Cộng Còn lại') : (w != null ? 'Trừ $w' : 'Trừ Còn lại');
  var pay = true;
  final key = GlobalKey<FormState>();
  final wallet = source != null && source.isNotEmpty ? source : null;
  final canRecord = recordOption && !isCard;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        final cs = Theme.of(c).colorScheme;
        Widget option(bool value, IconData icon, String label, String detail) => Card(
          margin: const EdgeInsets.only(top: 8),
          color: pay == value ? cs.primaryContainer : cs.surfaceContainerHighest,
          child: ListTile(
            dense: true,
            leading: Icon(
              pay == value ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
              color: pay == value ? cs.primary : cs.outline,
            ),
            title: Row(
              children: [
                Icon(icon, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
            subtitle: Text(detail),
            onTap: () => set(() => pay = value),
          ),
        );
        return AppDialog(
          icon: IconBubble(categoryIcon(category), color: colorFor(category), size: 48),
          title: Text(canRecord ? title : '$doneLabel: $title'),
          content: Form(
            key: key,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (amount != null)
                    Text(
                      amount,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: income ? AppColors.income : AppColors.expense,
                      ),
                    ),
                  ...?fields?.call(set),
                  const SizedBox(height: 6),
                  if (isCard && cardAutoPay)
                    InfoNote('Tự động trả thẻ${wallet != null ? ' $wallet' : ''} từ ví tiền mặt, trừ vào Còn lại.')
                  else if (isCard)
                    InfoNote('Đã ghi nợ thẻ${wallet != null ? ' $wallet' : ''}. Trừ Còn lại khi trả sao kê.')
                  else if (canRecord) ...[
                    option(true, Icons.check_circle_rounded, doneLabel, effect(wallet)),
                    option(false, Icons.edit_note_rounded, 'Chỉ ghi nhận', 'Chưa trừ, tích sau'),
                  ] else
                    Text(effect(wallet), textAlign: TextAlign.center),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
            FilledButton(
              onPressed: () => key.currentState!.validate() ? Navigator.pop(c, true) : null,
              child: Text(canRecord && !pay ? 'Ghi nhận' : doneLabel),
            ),
          ],
        );
      },
    ),
  );
  return ok == true ? pay : null;
}

/// Tích được: khoản chi đã lưu (không nháp, không hủy); khoản thu thuộc khoản cố định (ghi nhận → tích "Đã nhận").
/// Chuyển tiền (cặp chi ↔ thu) luôn đã thực hiện: không có ô tích.
bool canMarkPaid(dynamic tx) =>
    tx['transfer_pair_id'] == null &&
    ((tx['kind'] == 'expense' && tx['status'] == 'confirmed') ||
        (tx['kind'] == 'income' && tx['recurring_expense_id'] != null && tx['status'] != 'cancelled'));

/// Chi bằng thẻ tín dụng: tự động là đã thanh toán (nợ thẻ ghi khi lưu, trả thẻ ở Kế hoạch → Thẻ), không tích tay.
bool isCardExpense(dynamic tx) => tx['kind'] == 'expense' && tx['payment_method'] == 'credit_card';

/// Ghi chú kỳ tính: chi bằng thẻ sau ngày chốt sao kê → tính vào tháng sau.
String? periodNote(dynamic tx) => switch (tx['period_shift']) {
  'next' => 'Tính vào tháng sau (chi sau ngày chốt sao kê)',
  'prev' => 'Chi tháng trước, tính vào tháng này',
  _ => tx['next_period'] == true ? 'Tính vào tháng sau (chi sau ngày chốt sao kê)' : null,
};

/// Chi: đã tích "Đã thanh toán". Thu: đã xác nhận nhận tiền.
/// Chuyển tiền (cặp chi + thu): thực hiện xong là cả hai bên đã thanh toán / đã nhận (không tích riêng).
bool isTransferDone(dynamic tx) => tx['transfer_pair_id'] != null && tx['status'] == 'confirmed';

/// Dấu ✓ cố định cho cặp chuyển tiền (thay ô tích).
class TransferDoneMark extends StatelessWidget {
  const TransferDoneMark(this.tx, {super.key});

  final dynamic tx;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tx['kind'] == 'income' ? 'Đã nhận (chuyển tiền)' : 'Đã thanh toán (chuyển tiền)',
    // Cùng kích thước với ô tích (PlanCheck) để số tiền các dòng thẳng cột.
    child: const SizedBox(
      width: 36,
      height: 36,
      child: Center(child: Icon(Icons.check_circle_rounded, color: AppColors.income, size: 22)),
    ),
  );
}

bool isPaid(dynamic tx) => tx['kind'] == 'income' ? tx['status'] == 'confirmed' : tx['paid_at'] != null;

String paidLabel(dynamic tx) => tx['kind'] == 'income'
    ? (isPaid(tx) ? 'Đã nhận' : 'Chưa nhận')
    : (isPaid(tx) ? 'Đã thanh toán' : 'Chưa thanh toán');

String txSource(dynamic tx) =>
    tx['payment_method'] == 'credit_card' ? (tx['credit_card']?['card_name'] ?? '') : (tx['account']?['name'] ?? '');

Future<void> togglePaid(BuildContext context, dynamic tx, {VoidCallback? done}) async {
  final s = context.read<AppState>();
  final id = tx['id'];
  if (tx['kind'] == 'income') {
    // Thu đã ghi nhận theo kế hoạch: tích "Đã nhận" mới cộng vào tài khoản.
    final received = isPaid(tx);
    final ok = await confirm(
      context,
      received ? 'Bỏ đánh dấu đã nhận?' : 'Đã nhận ${money(tx['amount'])}?',
      received
          ? 'Số dư tài khoản giảm lại; khoản thu vẫn được ghi nhận (chờ nhận).'
          : 'Cộng vào tài khoản ${tx['account']?['name'] ?? ''}.',
      ok: received ? 'Bỏ đánh dấu' : 'Đã nhận',
    );
    if (!ok || !context.mounted) return;
    await runAction(
      context,
      () => s.api.post(s.api.f('transactions/$id/${received ? 'unconfirm' : 'confirm'}')),
      success: received ? null : 'Đã nhận',
    );
    done?.call();
    return;
  }
  if (isPaid(tx)) {
    final ok = await confirm(
      context,
      'Bỏ đánh dấu đã thanh toán?',
      tx['payment_method'] == 'credit_card'
          ? 'Khoản chi và nợ thẻ vẫn giữ (đã quẹt thẻ); chỉ bỏ trạng thái đã thanh toán.'
          : 'Hoàn lại Còn lại thực tế${tx['paid_deduct_account'] == true ? ' và số dư tài khoản' : ''}. '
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
  await runAction(context, () => s.api.post(s.api.f('transactions/$id/pay')), success: 'Đã thanh toán');
  done?.call();
}

/// Checkbox "Đã thanh toán" của một khoản chi.
class PaidCheckbox extends StatelessWidget {
  const PaidCheckbox(this.tx, {super.key, this.done});

  final dynamic tx;
  final VoidCallback? done;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: isCardExpense(tx)
        ? 'Chi bằng thẻ: tự động đã thanh toán'
        : (isPaid(tx) ? paidLabel(tx) : '${paidLabel(tx)} — tích để xác nhận'),
    // Cùng kiểu ô tích tròn với màn Kế hoạch. Chi bằng thẻ: luôn đã thanh toán, không tích tay.
    child: PlanCheck(
      done: isPaid(tx),
      // Thành viên chỉ tích được giao dịch do mình tạo.
      onTap: isCardExpense(tx) || !context.read<AppState>().canEditTx(tx)
          ? null
          : () => togglePaid(context, tx, done: done),
    ),
  );
}
