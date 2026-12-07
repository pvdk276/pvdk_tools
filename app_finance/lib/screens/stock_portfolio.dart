import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';

/// Tài sản cổ phiếu = tài khoản chứng khoán: Tiền mặt + nhiều mã Cổ phiếu.
/// Tiền nạp vào (gửi tích lũy, nạp tiền) mặc định vào Tiền mặt.
class StockPortfolioView extends StatelessWidget {
  const StockPortfolioView({super.key, required this.a, required this.onEdit});

  final dynamic a;
  final VoidCallback onEdit;

  int get id => a['id'] as int;
  List get holdings => List.from(a['holdings'] ?? []);
  List get active => holdings.where((h) => toNum(h['quantity']) > 0).toList();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final profit = toNum(a['profit']);
    final realized = toNum(a['realized_profit']);
    final closed = holdings.where((h) => toNum(h['quantity']) <= 0).toList();
    // Thành viên: chỉ xem tài khoản chứng khoán.
    final ro = context.read<AppState>().isMember;
    return Column(
      children: [
        SectionCard(
          title: a['name'],
          trailing: ro ? null : IconButton(icon: const Icon(Icons.edit), onPressed: onEdit),
          child: Column(
            children: [
              KV('Tổng giá trị', money(a['current_value']), bold: true),
              KV('Cổ phiếu', money(a['stock_value']), icon: Icons.show_chart_rounded),
              KV('Tiền mặt', money(a['cash_balance']), icon: Icons.payments_rounded),
              KV('Lãi/lỗ chưa chốt', '${profit > 0 ? '+' : ''}${money(profit)}', color: moneyColor(context, profit)),
              if (realized != 0)
                KV(
                  'Lãi/lỗ đã chốt',
                  '${realized > 0 ? '+' : ''}${money(realized)}',
                  color: moneyColor(context, realized),
                ),
            ],
          ),
        ),
        SectionCard(
          title: 'Tiền mặt',
          icon: Icons.payments_rounded,
          trailing: Text(money(a['cash_balance']), style: const TextStyle(fontWeight: FontWeight.w800)),
          child: ro
              ? const SizedBox.shrink()
              : Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.add_card_rounded, size: 18),
                      label: const Text('Nạp tiền'),
                      onPressed: () => _cashMove(context, deposit: true),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.output_rounded, size: 18),
                      label: const Text('Rút tiền'),
                      onPressed: () => _cashMove(context, deposit: false),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.redeem_rounded, size: 18),
                      label: const Text('Cổ tức'),
                      onPressed: () => _dividend(context),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.tune_rounded, size: 18),
                      label: const Text('Điều chỉnh số dư'),
                      onPressed: () => _setCash(context),
                    ),
                  ],
                ),
        ),
        SectionCard(
          title: 'Cổ phiếu',
          icon: Icons.show_chart_rounded,
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
          trailing: Text(money(a['stock_value']), style: const TextStyle(fontWeight: FontWeight.w800)),
          child: Column(
            children: [
              if (active.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text('Chưa có mã nào', style: TextStyle(color: cs.outline)),
                ),
              for (final h in active) _holdingTile(context, h),
              for (final h in closed) _holdingTile(context, h, closed: true),
              const SizedBox(height: 4),
              if (!ro)
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('Mua / thêm mã'),
                        onPressed: () => _buy(context),
                      ),
                    ),
                    if (active.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.tonalIcon(
                          icon: const Icon(Icons.trending_up),
                          label: const Text('Cập nhật giá'),
                          onPressed: () => _prices(context),
                        ),
                      ),
                    ],
                  ],
                ),
            ],
          ),
        ),
        _history(context),
      ],
    );
  }

  Widget _holdingTile(BuildContext context, dynamic h, {bool closed = false}) {
    final cs = Theme.of(context).colorScheme;
    final profit = toNum(h['profit']);
    final rate = h['profit_rate'];
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(
        h['symbol'],
        style: TextStyle(fontWeight: FontWeight.w800, color: closed ? cs.outline : null),
      ),
      subtitle: Text(
        closed
            ? 'Đã bán hết'
            : '${_qty(h['quantity'])} CP × ${number(h['current_price'])} · vốn ${number(h['avg_price'])}',
      ),
      trailing: closed
          ? const Icon(Icons.more_vert_rounded, size: 18)
          : Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(money(h['market_value']), style: const TextStyle(fontWeight: FontWeight.w700)),
                IconText(
                  profit >= 0 ? Icons.arrow_drop_up_rounded : Icons.arrow_drop_down_rounded,
                  rate != null ? '${toNum(rate).toStringAsFixed(1)}%' : moneyShort(profit),
                  color: profit == 0 ? cs.outline : (profit > 0 ? AppColors.income : AppColors.expense),
                ),
              ],
            ),
      onTap: context.read<AppState>().isMember ? null : () => _holdingActions(context, h),
    );
  }

  Future<void> _holdingActions(BuildContext context, dynamic h) async {
    final held = toNum(h['quantity']) > 0;
    final r = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(h['symbol'], style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
            ListTile(
              leading: const Icon(Icons.add_shopping_cart_rounded),
              title: const Text('Mua thêm'),
              onTap: () => Navigator.pop(c, 'buy'),
            ),
            if (held)
              ListTile(
                leading: const Icon(Icons.sell_rounded),
                title: const Text('Bán'),
                onTap: () => Navigator.pop(c, 'sell'),
              ),
            ListTile(
              leading: const Icon(Icons.edit_rounded),
              title: const Text('Sửa số lượng / giá'),
              onTap: () => Navigator.pop(c, 'edit'),
            ),
            ListTile(
              leading: Icon(Icons.delete_outline_rounded, color: Theme.of(c).colorScheme.error),
              title: const Text('Xoá mã'),
              onTap: () => Navigator.pop(c, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (r == null || !context.mounted) return;
    switch (r) {
      case 'buy':
        await _buy(context, symbol: h['symbol']);
      case 'sell':
        await _sell(context, h);
      case 'edit':
        await _editHolding(context, h);
      case 'delete':
        final ok = await confirm(
          context,
          'Xoá mã ${h['symbol']}?',
          'Chỉ xoá được khi mã không còn giao dịch (hoàn tác các lần mua/bán trước).',
          ok: 'Xoá',
        );
        if (!ok || !context.mounted) return;
        final s = context.read<AppState>();
        await runAction(context, () => s.api.delete(s.api.f('assets/$id/holdings/${h['id']}')), success: 'Đã xoá');
    }
  }

  /// Mua: trừ tiền mặt (mặc định). Bỏ chọn "Trừ tiền mặt" để ghi nhận mã đang có sẵn.
  Future<void> _buy(BuildContext context, {String? symbol}) async {
    final sym = TextEditingController(text: symbol ?? '');
    final qty = TextEditingController();
    final price = TextEditingController();
    final fee = TextEditingController(text: '0');
    var date = DateTime.now();
    var useCash = true;
    final cash = toNum(a['cash_balance']);
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          final total = _num(qty) * (parseMoney(price.text) ?? 0) + (parseMoney(fee.text) ?? 0);
          return AppDialog(
            icon: const Icon(Icons.add_shopping_cart_rounded),
            title: Text(symbol != null ? 'Mua thêm $symbol' : 'Mua / thêm mã'),
            content: Form(
              key: key,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (symbol == null)
                      TextFormField(
                        controller: sym,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(labelText: 'Mã cổ phiếu (vd FPT, VNM)'),
                        validator: (v) => (v ?? '').trim().isEmpty ? 'Bắt buộc' : null,
                      ),
                    DateField(label: 'Ngày', value: date, onChanged: (d) => set(() => date = d)),
                    TextFormField(
                      controller: qty,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Số lượng (CP)'),
                      onChanged: (_) => set(() {}),
                      validator: (_) => _num(qty) <= 0 ? 'Nhập số > 0' : null,
                    ),
                    Focus(
                      onFocusChange: (_) => set(() {}),
                      child: MoneyField(controller: price, label: 'Giá mua / CP', allowZero: true, decimal: true),
                    ),
                    Focus(
                      onFocusChange: (_) => set(() {}),
                      child: MoneyField(controller: fee, label: 'Phí, thuế', allowZero: true, required: false),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Trừ tiền mặt'),
                      subtitle: Text(
                        useCash ? 'Tiền mặt còn ${money(cash)}' : 'Ghi nhận mã đang có sẵn, không trừ tiền mặt',
                      ),
                      value: useCash,
                      onChanged: (v) => set(() => useCash = v),
                    ),
                    KV('Tổng tiền mua', money(total), bold: true),
                    if (useCash && total > cash)
                      const InfoNote('Tiền mặt không đủ — nạp tiền trước hoặc bỏ chọn "Trừ tiền mặt".', warning: true),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
              FilledButton(
                onPressed: () => key.currentState!.validate() ? Navigator.pop(c, true) : null,
                child: const Text('Lưu'),
              ),
            ],
          );
        },
      ),
    );
    if (ok != true || !context.mounted) return;
    final s = context.read<AppState>();
    await runAction(
      context,
      () => s.api.post(s.api.f('assets/$id/buy'), {
        'symbol': sym.text.trim().toUpperCase(),
        'quantity': _num(qty),
        'price': parseMoney(price.text) ?? 0,
        'fee': parseMoney(fee.text) ?? 0,
        'use_cash': useCash,
        'trade_date': dateIso(date),
      }),
      success: 'Đã ghi nhận',
    );
  }

  /// Bán: tiền về tiền mặt; lãi/lỗ = tiền thu − giá vốn bình quân.
  Future<void> _sell(BuildContext context, dynamic h) async {
    final held = toNum(h['quantity']);
    final qty = TextEditingController(text: _qty(held));
    final price = TextEditingController(text: numberInput(h['current_price']));
    final fee = TextEditingController(text: '0');
    var date = DateTime.now();
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          final proceeds = _num(qty) * (parseMoney(price.text) ?? 0) - (parseMoney(fee.text) ?? 0);
          final profit = proceeds - _num(qty) * toNum(h['avg_price']);
          return AppDialog(
            icon: const Icon(Icons.sell_rounded),
            title: Text('Bán ${h['symbol']}'),
            content: Form(
              key: key,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DateField(label: 'Ngày bán', value: date, onChanged: (d) => set(() => date = d)),
                    TextFormField(
                      controller: qty,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(labelText: 'Số lượng bán', helperText: 'Đang giữ ${_qty(held)} CP'),
                      onChanged: (_) => set(() {}),
                      validator: (_) => _num(qty) <= 0 || _num(qty) > held + 1e-9 ? 'Từ 0 đến ${_qty(held)}' : null,
                    ),
                    Focus(
                      onFocusChange: (_) => set(() {}),
                      child: MoneyField(controller: price, label: 'Giá bán / CP', allowZero: true, decimal: true),
                    ),
                    Focus(
                      onFocusChange: (_) => set(() {}),
                      child: MoneyField(controller: fee, label: 'Phí, thuế', allowZero: true, required: false),
                    ),
                    const SizedBox(height: 8),
                    KV('Tiền về tiền mặt', money(proceeds), bold: true),
                    KV(profit >= 0 ? 'Lãi' : 'Lỗ', money(profit.abs()), color: moneyColor(context, profit)),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
              FilledButton(
                onPressed: () => key.currentState!.validate() ? Navigator.pop(c, true) : null,
                child: const Text('Bán'),
              ),
            ],
          );
        },
      ),
    );
    if (ok != true || !context.mounted) return;
    final s = context.read<AppState>();
    await runAction(
      context,
      () => s.api.post(s.api.f('assets/$id/holdings/${h['id']}/sell'), {
        'quantity': _num(qty),
        'price': parseMoney(price.text) ?? 0,
        'fee': parseMoney(fee.text) ?? 0,
        'trade_date': dateIso(date),
      }),
      success: 'Đã ghi nhận bán',
    );
  }

  Future<void> _editHolding(BuildContext context, dynamic h) async {
    final sym = TextEditingController(text: h['symbol']);
    final qty = TextEditingController(text: _qty(h['quantity']));
    final avg = TextEditingController(text: numberInput(h['avg_price']));
    final cur = TextEditingController(text: numberInput(h['current_price']));
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AppDialog(
        title: Text('Sửa ${h['symbol']}'),
        content: Form(
          key: key,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const InfoNote('Sửa trực tiếp cho khớp với công ty chứng khoán; không ảnh hưởng tiền mặt.'),
                TextFormField(
                  controller: sym,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(labelText: 'Mã'),
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Bắt buộc' : null,
                ),
                TextFormField(
                  controller: qty,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Số lượng (CP)'),
                  validator: (_) => _num(qty) < 0 ? 'Nhập số' : null,
                ),
                MoneyField(controller: avg, label: 'Giá vốn bình quân', allowZero: true, decimal: true),
                MoneyField(controller: cur, label: 'Giá hiện tại', allowZero: true, decimal: true),
              ],
            ),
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
    final s = context.read<AppState>();
    await runAction(
      context,
      () => s.api.put(s.api.f('assets/$id/holdings/${h['id']}'), {
        'symbol': sym.text.trim().toUpperCase(),
        'quantity': _num(qty),
        'avg_price': parseMoney(avg.text) ?? 0,
        'current_price': parseMoney(cur.text) ?? 0,
      }),
      success: 'Đã lưu',
    );
  }

  /// Cập nhật giá hiện tại các mã đang giữ.
  Future<void> _prices(BuildContext context) async {
    final ctrls = {
      for (final h in active) h['id'] as int: TextEditingController(text: numberInput(h['current_price'])),
    };
    var date = DateTime.now();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AppDialog(
          title: const Text('Cập nhật giá'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DateField(label: 'Ngày', value: date, onChanged: (d) => set(() => date = d)),
                for (final h in active)
                  MoneyField(
                    controller: ctrls[h['id']]!,
                    label: '${h['symbol']} (${_qty(h['quantity'])} CP)',
                    allowZero: true,
                    decimal: true,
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
    final s = context.read<AppState>();
    await runAction(
      context,
      () => s.api.post(s.api.f('assets/$id/prices'), {
        'valuation_date': dateIso(date),
        'prices': [
          for (final e in ctrls.entries) {'id': e.key, 'current_price': parseMoney(e.value.text) ?? 0},
        ],
      }),
      success: 'Đã cập nhật giá',
    );
  }

  /// Nạp tiền (tài khoản → tiền mặt) hoặc rút tiền (tiền mặt → tài khoản).
  Future<void> _cashMove(BuildContext context, {required bool deposit}) async {
    final s = context.read<AppState>();
    List accounts = [];
    try {
      accounts = List.from(await s.api.get(s.api.f('accounts')));
    } catch (_) {}
    if (!context.mounted) return;
    final amount = TextEditingController();
    final note = TextEditingController();
    var date = DateTime.now();
    int? accountId = accounts.isNotEmpty ? accounts.first['id'] as int : null;
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AppDialog(
          icon: Icon(deposit ? Icons.add_card_rounded : Icons.output_rounded),
          title: Text(deposit ? 'Nạp tiền vào tiền mặt' : 'Rút tiền mặt'),
          content: Form(
            key: key,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<int>(
                    initialValue: accountId,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: deposit ? 'Từ tài khoản' : 'Về tài khoản'),
                    items: [
                      for (final acc in accounts) DropdownMenuItem(value: acc['id'] as int, child: Text(acc['name'])),
                    ],
                    validator: (v) => v == null ? 'Chọn tài khoản' : null,
                    onChanged: (v) => set(() => accountId = v),
                  ),
                  MoneyField(
                    controller: amount,
                    label: 'Số tiền',
                    // Rút: bấm để rút hết tiền mặt hiện có.
                    quick: [
                      if (!deposit && toNum(a['cash_balance']) > 0)
                        QuickAmount('Tiền mặt hiện có', toNum(a['cash_balance']).toDouble()),
                    ],
                  ),
                  DateField(label: 'Ngày', value: date, onChanged: (d) => set(() => date = d)),
                  TextField(
                    controller: note,
                    decoration: const InputDecoration(labelText: 'Ghi chú'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
            FilledButton(
              onPressed: () => key.currentState!.validate() ? Navigator.pop(c, true) : null,
              child: Text(deposit ? 'Nạp' : 'Rút'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    await runAction(
      context,
      () => s.api.post(s.api.f('assets/$id/${deposit ? 'deposits' : 'withdraw'}'), {
        'financial_account_id': accountId,
        'amount': parseMoney(amount.text) ?? 0,
        'trade_date': dateIso(date),
        'note': note.text.trim().isEmpty ? null : note.text.trim(),
      }),
      success: deposit ? 'Đã nạp tiền' : 'Đã rút tiền',
    );
  }

  Future<void> _dividend(BuildContext context) async {
    final amount = TextEditingController();
    var date = DateTime.now();
    int? holdingId;
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AppDialog(
          icon: const Icon(Icons.redeem_rounded),
          title: const Text('Cổ tức tiền mặt'),
          content: Form(
            key: key,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int?>(
                  initialValue: holdingId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Mã'),
                  items: [
                    const DropdownMenuItem<int?>(value: null, child: Text('— Không chọn —')),
                    for (final h in holdings) DropdownMenuItem<int?>(value: h['id'] as int, child: Text(h['symbol'])),
                  ],
                  onChanged: (v) => set(() => holdingId = v),
                ),
                MoneyField(controller: amount, label: 'Số tiền nhận'),
                DateField(label: 'Ngày', value: date, onChanged: (d) => set(() => date = d)),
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
      ),
    );
    if (ok != true || !context.mounted) return;
    final s = context.read<AppState>();
    await runAction(
      context,
      () => s.api.post(s.api.f('assets/$id/dividends'), {
        'asset_holding_id': holdingId,
        'amount': parseMoney(amount.text) ?? 0,
        'trade_date': dateIso(date),
      }),
      success: 'Đã ghi nhận cổ tức',
    );
  }

  Future<void> _setCash(BuildContext context) async {
    final amount = TextEditingController(text: numberInput(a['cash_balance']));
    var date = DateTime.now();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AppDialog(
          title: const Text('Điều chỉnh tiền mặt'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const InfoNote('Sửa số dư cho khớp với công ty chứng khoán; không ghi vào tài khoản thanh toán.'),
              MoneyField(controller: amount, label: 'Số dư tiền mặt', allowZero: true),
              DateField(label: 'Ngày', value: date, onChanged: (d) => set(() => date = d)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Lưu')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    final s = context.read<AppState>();
    await runAction(
      context,
      () => s.api.put(s.api.f('assets/$id/cash'), {
        'cash_balance': parseMoney(amount.text) ?? 0,
        'valuation_date': dateIso(date),
      }),
      success: 'Đã lưu',
    );
  }

  /// Lịch sử: nạp tiền + mua/bán/rút/cổ tức, mới nhất trước; hoàn tác được.
  Widget _history(BuildContext context) {
    final items = <Map<String, dynamic>>[
      for (final c in List.from(a['contributions'] ?? []))
        {
          'kind': 'deposit',
          'date': c['contribution_date'],
          'id': c['id'],
          'title': 'Nạp tiền${c['account'] != null ? ' từ ${c['account']['name']}' : ''}',
          'cash': toNum(c['amount']),
          'cancelled': c['status'] == 'cancelled',
          'recurring': c['recurring_expense_id'] != null,
          'note': c['note'],
        },
      for (final t in List.from(a['trades'] ?? []))
        {
          'kind': 'trade',
          'date': t['trade_date'],
          'id': t['id'],
          'title': _tradeTitle(t),
          'cash': toNum(t['cash_change']),
          'profit': t['profit'],
          'cancelled': t['status'] == 'cancelled',
          'note': t['note'],
        },
    ]..sort((x, y) => _sortKey(y).compareTo(_sortKey(x)));
    if (items.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return SectionCard(
      title: 'Lịch sử giao dịch',
      icon: Icons.history_rounded,
      padding: const EdgeInsets.fromLTRB(14, 14, 4, 4),
      child: Column(
        children: [
          for (final it in items)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                '${dateVn(it['date'])} · ${it['title']}',
                style: TextStyle(
                  decoration: it['cancelled'] ? TextDecoration.lineThrough : null,
                  color: it['cancelled'] ? cs.outline : null,
                ),
              ),
              subtitle: Text(
                [
                  'Tiền mặt ${it['cash'] >= 0 ? '+' : ''}${money(it['cash'])}',
                  if (it['profit'] != null)
                    '${toNum(it['profit']) >= 0 ? 'Lãi' : 'Lỗ'} ${money(toNum(it['profit']).abs())}',
                  if (it['cancelled']) 'Đã hoàn tác',
                  if (it['note'] != null) it['note'],
                ].join(' · '),
              ),
              trailing: it['cancelled'] || it['recurring'] == true || context.read<AppState>().isMember
                  ? null
                  : IconButton(
                      tooltip: 'Hoàn tác',
                      icon: const Icon(Icons.undo_rounded),
                      onPressed: () => _undo(context, it),
                    ),
            ),
        ],
      ),
    );
  }

  Future<void> _undo(BuildContext context, Map<String, dynamic> it) async {
    final ok = await confirm(context, 'Hoàn tác?', '${it['title']} sẽ được hoàn tác.', ok: 'Hoàn tác');
    if (!ok || !context.mounted) return;
    final s = context.read<AppState>();
    final path = it['kind'] == 'deposit' ? 'deposits/${it['id']}/cancel' : 'trades/${it['id']}/cancel';
    await runAction(context, () => s.api.post(s.api.f('assets/$id/$path')), success: 'Đã hoàn tác');
  }

  String _tradeTitle(dynamic t) {
    final sym = t['holding']?['symbol'] ?? '';
    switch (t['type']) {
      case 'buy':
        return '${toNum(t['cash_change']) == 0 ? 'Thêm' : 'Mua'} ${_qty(t['quantity'])} $sym × ${number(t['price'])}';
      case 'sell':
        return 'Bán ${_qty(t['quantity'])} $sym × ${number(t['price'])}';
      case 'withdraw':
        return 'Rút tiền${t['account'] != null ? ' về ${t['account']['name']}' : ''}';
      case 'dividend':
        return 'Cổ tức $sym'.trim();
    }
    return t['type'];
  }
}

String _sortKey(Map<String, dynamic> it) => '${it['date']}${it['id'].toString().padLeft(10, '0')}';

double _num(TextEditingController c) => double.tryParse(c.text.replaceAll(',', '.')) ?? 0;

String _qty(dynamic v) {
  final n = toNum(v);
  return n == n.roundToDouble() ? n.toStringAsFixed(0) : n.toString();
}
