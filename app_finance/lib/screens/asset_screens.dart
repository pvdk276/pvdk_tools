import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/icons.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/responsive.dart';
import 'stock_portfolio.dart';

class AssetsTab extends StatelessWidget {
  const AssetsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return AsyncView(
      watchMonth: false,
      load: () => s.api.get(s.api.f('assets')),
      builder: (context, d, reload) {
        // Lọc theo thành viên (người tạo): tính lại tổng trên danh sách đã lọc.
        final scoped = context.select<AppState, int?>((s) => s.memberFilter) != null;
        final list = List.from(d['data']).where((a) => s.matchesMember(a, field: 'assignee_id')).toList();
        double sum(String k) => list.fold<double>(0, (a, x) => a + toNum(x[k]));
        final t = scoped
            ? {
                'original_value': sum('original_value'),
                'current_value': sum('current_value'),
                'profit': sum('profit'),
                'realized_profit': sum('realized_profit'),
              }
            : d['totals'];
        final profit = toNum(t['profit']);
        final cs = Theme.of(context).colorScheme;
        if (list.isNotEmpty) {
          DetailPane.selectDefault(
            context,
            'asset',
            '${list.first['id']}',
            (_) => AssetDetailScreen(id: list.first['id']),
          );
        }
        return ListView(
          padding: const EdgeInsets.only(bottom: 120),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Card(
                color: const Color(0xFFF59E0B).withValues(alpha: .1),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      const IconBubble(Icons.diamond_rounded, color: Color(0xFFF59E0B), size: 48, filled: true),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                money(t['current_value']),
                                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -.5),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 12,
                              children: [
                                IconText(Icons.shopping_basket_rounded, moneyShort(t['original_value'])),
                                IconText(
                                  profit >= 0 ? Icons.trending_up_rounded : Icons.trending_down_rounded,
                                  '${profit >= 0 ? '+' : ''}${moneyShort(profit)}',
                                  color: moneyColor(context, profit),
                                ),
                                if (toNum(t['realized_profit']) != 0)
                                  IconText(
                                    Icons.sell_rounded,
                                    'Đã chốt ${toNum(t['realized_profit']) > 0 ? '+' : ''}${moneyShort(t['realized_profit'])}',
                                    color: moneyColor(context, toNum(t['realized_profit'])),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const HintButton(
                        'Tài sản',
                        'Tài khoản thanh toán quản lý ở tab Tài khoản; tiền gửi có kỳ hạn nhập ở đây để tránh cộng trùng.',
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (list.isEmpty) const EmptyState('Chưa có tài sản', icon: Icons.diamond_outlined),
            if (list.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Card(
                  child: Column(
                    children: [
                      for (var i = 0; i < list.length; i++) ...[
                        if (i > 0) const Divider(indent: 68),
                        _tile(context, list[i], cs),
                      ],
                    ],
                  ),
                ),
              ),
            if (!context.read<AppState>().isMember)
              AddButton(
                'Tài sản',
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AssetFormScreen())),
              ),
          ],
        );
      },
    );
  }

  Widget _tile(BuildContext context, dynamic a, ColorScheme cs) {
    final sold = a['status'] == 'sold';
    final profit = toNum(a['profit']);
    final rate = a['profit_rate'];
    return ListTile(
      selected: DetailPane.isSelected(context, 'asset', '${a['id']}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      leading: WithAssignee(
        a['assignee_id'],
        child: IconBubble(
          assetTypeIcons[a['asset_type']] ?? Icons.category_rounded,
          color: sold ? cs.outline : colorFor(a['asset_type']),
          size: 42,
        ),
      ),
      title: Text(
        a['name'],
        style: TextStyle(fontWeight: FontWeight.w600, decoration: sold ? TextDecoration.lineThrough : null),
      ),
      subtitle: Text(
        [
          if (a['asset_type'] == 'stock')
            'Tiền mặt ${moneyShort(a['cash_balance'])}'
          else if (sold)
            'Đã bán${a['sold_at'] != null ? ' ${dateVn(a['sold_at'])}' : ''}'
          else
            '${_qty(a['quantity'])} ${a['unit'] ?? ''}',
          if (!sold && toNum(a['sold_quantity']) > 0) 'đã bán ${_qty(a['sold_quantity'])}',
        ].join(' · '),
        style: const TextStyle(fontSize: 12),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(money(a['current_value']), style: const TextStyle(fontWeight: FontWeight.w800)),
          if (sold)
            IconText(
              Icons.sell_rounded,
              '${toNum(a['realized_profit']) >= 0 ? '+' : ''}${moneyShort(a['realized_profit'])}',
              color: moneyColor(context, toNum(a['realized_profit'])),
            )
          else
            IconText(
              profit >= 0 ? Icons.arrow_drop_up_rounded : Icons.arrow_drop_down_rounded,
              rate != null ? '${toNum(rate).toStringAsFixed(1)}%' : moneyShort(profit),
              color: profit == 0 ? cs.outline : (profit > 0 ? AppColors.income : AppColors.expense),
            ),
        ],
      ),
      onTap: () => DetailPane.open(context, 'asset', '${a['id']}', (_) => AssetDetailScreen(id: a['id'])),
    );
  }
}

String _qty(dynamic v) {
  final n = toNum(v);
  return n == n.roundToDouble() ? n.toStringAsFixed(0) : n.toString();
}

class AssetFormScreen extends StatefulWidget {
  const AssetFormScreen({super.key, this.existing});

  final dynamic existing;

  @override
  State<AssetFormScreen> createState() => _AssetFormScreenState();
}

class _AssetFormScreenState extends State<AssetFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?['name'] ?? '');
  late final _unit = TextEditingController(text: widget.existing?['unit'] ?? '');
  late final _qtyCtrl = TextEditingController(text: widget.existing != null ? _qty(widget.existing['quantity']) : '1');
  late final _price = TextEditingController(text: numberInput(widget.existing?['original_unit_price']));
  late final _note = TextEditingController(text: widget.existing?['note'] ?? '');
  final _cash = TextEditingController(text: '0');
  late String _type = widget.existing?['asset_type'] ?? 'gold';
  late DateTime _acquired = DateTime.tryParse(widget.existing?['acquired_at'] ?? '') ?? DateTime.now();
  late bool _include = widget.existing?['include_in_net_worth'] ?? true;
  late int? _assigneeId = widget.existing != null
      ? widget.existing['assignee_id']
      : (context.read<AppState>().memberFilter ?? context.read<AppState>().myId);
  late bool _sold = widget.existing?['status'] == 'sold';
  late DateTime _soldAt = DateTime.tryParse(widget.existing?['sold_at'] ?? '') ?? DateTime.now();
  bool get _hasSales => toNum(widget.existing?['sold_quantity']) > 0;

  bool get _isEdit => widget.existing != null;
  bool get _stock => _type == 'stock';

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final s = context.read<AppState>();
    final body = {
      'name': _name.text.trim(),
      'asset_type': _type,
      if (!_stock) 'unit': _unit.text.trim().isEmpty ? null : _unit.text.trim(),
      if (!_isEdit && !_stock) 'quantity': double.parse(_qtyCtrl.text.replaceAll(',', '.')),
      if (!_stock) 'original_unit_price': parseMoney(_price.text),
      if (!_isEdit && _stock) 'cash_balance': parseMoney(_cash.text) ?? 0,
      'acquired_at': dateIso(_acquired),
      'include_in_net_worth': _include,
      'assignee_id': _assigneeId,
      'note': _note.text.trim().isEmpty ? null : _note.text.trim(),
      if (_isEdit && !_hasSales && !_stock) 'status': _sold ? 'sold' : 'holding',
      if (_isEdit && !_hasSales && !_stock && _sold) 'sold_at': dateIso(_soldAt),
    };
    final r = await runAction(
      context,
      () => _isEdit ? s.api.put(s.api.f('assets/${widget.existing['id']}'), body) : s.api.post(s.api.f('assets'), body),
    );
    if (r != null && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'Sửa tài sản' : 'Thêm tài sản')),
      body: ContentWidth(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Tên tài sản'),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Bắt buộc' : null,
              ),
              DropdownButtonFormField<String>(
                initialValue: _type,
                decoration: const InputDecoration(labelText: 'Loại tài sản'),
                items: [
                  for (final e in assetTypeLabels.entries)
                    // Không đổi được sang/từ cổ phiếu khi sửa (cấu trúc khác: tiền mặt + nhiều mã).
                    if (!_isEdit || (e.key == 'stock') == (widget.existing['asset_type'] == 'stock'))
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() => _type = v!),
              ),
              if (_stock && !_isEdit) ...[
                MoneyField(controller: _cash, label: 'Tiền mặt hiện có', allowZero: true),
                const InfoNote(
                  'Tài khoản chứng khoán gồm Tiền mặt và Cổ phiếu. Tiền nạp vào (gửi tích lũy, nạp tiền) mặc định vào '
                  'Tiền mặt. Thêm các mã cổ phiếu ở màn chi tiết sau khi lưu.',
                ),
              ],
              if (!_stock)
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _qtyCtrl,
                        enabled: !_isEdit,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: 'Số lượng',
                          helperText: _isEdit ? 'Đổi số lượng qua "Cập nhật giá"' : null,
                        ),
                        validator: (v) => double.tryParse((v ?? '').replaceAll(',', '.')) == null ? 'Nhập số' : null,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _unit,
                        decoration: const InputDecoration(labelText: 'Đơn vị (chỉ, USD, CP...)'),
                      ),
                    ),
                  ],
                ),
              if (!_stock) MoneyField(controller: _price, label: 'Đơn giá gốc', allowZero: true, decimal: true),
              DateField(label: 'Ngày mua/ghi nhận', value: _acquired, onChanged: (d) => setState(() => _acquired = d)),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Tính vào tài sản ròng'),
                value: _include,
                onChanged: (v) => setState(() => _include = v),
              ),
              if (_isEdit && !_hasSales && !_stock) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Đã bán hết (không ghi giá bán)'),
                  subtitle: const Text('Muốn ghi giá bán, bán một phần: dùng nút "Bán" ở màn chi tiết'),
                  value: _sold,
                  onChanged: (v) => setState(() => _sold = v),
                ),
                if (_sold) DateField(label: 'Ngày bán', value: _soldAt, onChanged: (d) => setState(() => _soldAt = d)),
              ],
              AssigneeField(value: _assigneeId, onChanged: (v) => setState(() => _assigneeId = v)),
              TextFormField(
                controller: _note,
                decoration: const InputDecoration(labelText: 'Ghi chú'),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _save,
                child: const Padding(padding: EdgeInsets.all(12), child: Text('Lưu')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AssetDetailScreen extends StatelessWidget {
  const AssetDetailScreen({super.key, required this.id});

  final int id;

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tài sản'),
        actions: [
          // Thành viên: chỉ xem tài sản.
          if (!s.isMember)
            IconButton(
              tooltip: 'Xoá tài sản',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () => _delete(context),
            ),
        ],
      ),
      body: ContentWidth(
        child: AsyncView(
          watchMonth: false,
          load: () => s.api.get(s.api.f('assets/$id')),
          builder: (context, a, reload) => ListView(
            children: [
              if (a['asset_type'] == 'stock')
                StockPortfolioView(
                  a: a,
                  onEdit: () =>
                      Navigator.push(context, MaterialPageRoute(builder: (_) => AssetFormScreen(existing: a))),
                )
              else
                SectionCard(
                  title: a['name'],
                  trailing: s.isMember
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.edit),
                          onPressed: () =>
                              Navigator.push(context, MaterialPageRoute(builder: (_) => AssetFormScreen(existing: a))),
                        ),
                  child: Column(
                    children: [
                      KV('Loại', assetTypeLabels[a['asset_type']] ?? ''),
                      KV('Số lượng', '${_qty(a['quantity'])} ${a['unit'] ?? ''}'),
                      KV('Đơn giá gốc', number(a['original_unit_price'])),
                      KV('Đơn giá hiện tại', number(a['current_unit_price'])),
                      KV('Giá trị gốc', money(a['original_value'])),
                      KV('Giá trị hiện tại', money(a['current_value']), bold: true),
                      KV('Lãi/lỗ', money(a['profit']), color: moneyColor(context, toNum(a['profit']))),
                      if (a['profit_rate'] != null) KV('Tỷ suất', '${toNum(a['profit_rate']).toStringAsFixed(2)}%'),
                      if (toNum(a['sold_quantity']) > 0) ...[
                        const Divider(height: 16),
                        KV('Đã bán', '${_qty(a['sold_quantity'])} ${a['unit'] ?? ''}', icon: Icons.sell_rounded),
                        KV(
                          'Lãi/lỗ đã chốt',
                          '${toNum(a['realized_profit']) > 0 ? '+' : ''}${money(a['realized_profit'])}',
                          color: moneyColor(context, toNum(a['realized_profit'])),
                          bold: true,
                        ),
                      ],
                      if (a['sold_at'] != null)
                        KV('Ngày bán hết', dateVn(a['sold_at']), icon: Icons.event_busy_rounded),
                      const SizedBox(height: 8),
                      if (!s.isMember)
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.tonalIcon(
                                icon: const Icon(Icons.trending_up),
                                label: const Text('Cập nhật giá'),
                                onPressed: () => _revalue(context, a),
                              ),
                            ),
                            if (toNum(a['quantity']) > 0) ...[
                              const SizedBox(width: 8),
                              Expanded(
                                child: FilledButton.icon(
                                  icon: const Icon(Icons.sell_rounded),
                                  label: const Text('Bán'),
                                  onPressed: () => _sell(context, a),
                                ),
                              ),
                            ],
                          ],
                        ),
                    ],
                  ),
                ),
              if (List.from(a['sales'] ?? []).isNotEmpty)
                SectionCard(
                  title: 'Lịch sử bán',
                  icon: Icons.sell_rounded,
                  padding: const EdgeInsets.fromLTRB(14, 14, 4, 4),
                  child: Column(children: [for (final sale in List.from(a['sales'])) _saleTile(context, a, sale)]),
                ),
              SectionCard(
                title: 'Lịch sử định giá',
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
                child: Column(
                  children: [
                    for (final v in List.from(a['valuations']))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(dateVn(v['valuation_date'])),
                        subtitle: Text(
                          a['asset_type'] == 'stock'
                              ? (v['note'] ?? '')
                              : '${_qty(v['quantity'])} × ${number(v['unit_price'])}${v['note'] != null ? ' · ${v['note']}' : ''}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(money(v['total_value'])),
                            const SizedBox(width: 4),
                            Icon(
                              a['asset_type'] == 'stock' ? Icons.delete_outline_rounded : Icons.edit_rounded,
                              size: 16,
                            ),
                          ],
                        ),
                        onTap: s.isMember
                            ? null
                            : () => a['asset_type'] == 'stock'
                                  ? _deleteValuation(context, v, List.from(a['valuations']).length)
                                  : _revalue(context, a, existing: v),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Xoá một lần định giá (tài khoản chứng khoán: chỉ xoá điểm lịch sử, giá trị hiện tại không đổi).
  Future<void> _deleteValuation(BuildContext context, dynamic v, int total) async {
    if (total <= 1) {
      showError(context, 'Phải giữ lại ít nhất một lần định giá.');
      return;
    }
    final ok = await confirm(
      context,
      'Xoá lần định giá ${dateVn(v['valuation_date'])}?',
      'Chỉ xoá điểm lịch sử (ảnh hưởng giá trị các tháng trước); giá trị hiện tại không đổi.',
      ok: 'Xoá',
    );
    if (!ok || !context.mounted) return;
    final s = context.read<AppState>();
    await runAction(context, () => s.api.delete(s.api.f('assets/$id/valuations/${v['id']}')), success: 'Đã xoá');
  }

  /// Xoá tài sản; mặc định hoàn lại các giao dịch tiền liên quan (nạp, bán, rút) vào tài khoản.
  Future<void> _delete(BuildContext context) async {
    var revert = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AppDialog(
          icon: Icon(Icons.delete_outline_rounded, color: Theme.of(c).colorScheme.error),
          title: const Text('Xoá tài sản?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Tài sản và lịch sử định giá sẽ bị xoá khỏi tổng tài sản và tích lũy (kể cả các tháng trước). '
                'Nếu đã bán thật, nên dùng "Bán" thay vì xoá.',
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: revert,
                onChanged: (v) => set(() => revert = v ?? true),
                title: const Text('Hoàn lại tiền vào tài khoản'),
                subtitle: const Text('Huỷ các lần nạp/gửi thêm, bán, rút tiền đã ghi vào tài khoản'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Xoá'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    final s = context.read<AppState>();
    final r = await runAction(context, () async {
      await s.api.delete(s.api.f('assets/$id'), query: {'revert_money': revert ? '1' : '0'});
      return true;
    }, success: 'Đã xoá tài sản');
    // Màn hình lớn (chi tiết ở cột 2 của Ví & Nợ): đóng cột chi tiết thay vì đóng màn.
    if (r == true && context.mounted && !DetailPane.close(context, 'asset')) Navigator.pop(context, true);
  }

  Widget _saleTile(BuildContext context, dynamic a, dynamic sale) {
    final cancelled = sale['status'] == 'cancelled';
    final profit = toNum(sale['profit']);
    final cs = Theme.of(context).colorScheme;
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(
        '${dateVn(sale['sale_date'])} · ${_qty(sale['quantity'])} ${a['unit'] ?? ''} × ${number(sale['unit_price'])}',
        style: TextStyle(
          decoration: cancelled ? TextDecoration.lineThrough : null,
          color: cancelled ? cs.outline : null,
        ),
      ),
      subtitle: Text(
        [
          'Thu ${money(sale['total_amount'])}',
          '${profit >= 0 ? 'Lãi' : 'Lỗ'} ${money(profit.abs())}',
          if (sale['account'] != null) '→ ${sale['account']['name']}',
          if (cancelled) 'Đã hoàn tác',
          if (sale['note'] != null) sale['note'],
        ].join(' · '),
      ),
      trailing: cancelled || context.read<AppState>().isMember
          ? null
          : IconButton(
              tooltip: 'Hoàn tác lần bán',
              icon: const Icon(Icons.undo_rounded),
              onPressed: () async {
                final ok = await confirm(
                  context,
                  'Hoàn tác lần bán?',
                  'Trả lại ${_qty(sale['quantity'])} ${a['unit'] ?? ''}'
                      '${sale['account'] != null ? ' và trừ ${money(sale['total_amount'])} khỏi ${sale['account']['name']}' : ''}.',
                  ok: 'Hoàn tác',
                );
                if (!ok || !context.mounted) return;
                final s = context.read<AppState>();
                await runAction(context, () => s.api.post(s.api.f('assets/$id/sales/${sale['id']}/cancel')));
              },
            ),
    );
  }

  /// Bán một phần hoặc toàn bộ: ngày bán, số lượng, đơn giá bán, tài khoản nhận tiền (không bắt buộc).
  Future<void> _sell(BuildContext context, dynamic a) async {
    final s = context.read<AppState>();
    List accounts = [];
    try {
      accounts = List.from(await s.api.get(s.api.f('accounts')));
    } catch (_) {}
    if (!context.mounted) return;
    final held = toNum(a['quantity']);
    final qty = TextEditingController(text: _qty(held));
    final price = TextEditingController(text: numberInput(a['current_unit_price']));
    final note = TextEditingController();
    var date = DateTime.now();
    int? accountId;
    final key = GlobalKey<FormState>();
    double q() => double.tryParse(qty.text.replaceAll(',', '.')) ?? 0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          final total = q() * (parseMoney(price.text) ?? 0);
          final profit = total - q() * toNum(a['original_unit_price']);
          return AppDialog(
            icon: const Icon(Icons.sell_rounded),
            title: Text('Bán ${a['name']}'),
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
                      decoration: InputDecoration(
                        labelText: 'Số lượng bán',
                        helperText: 'Đang giữ ${_qty(held)} ${a['unit'] ?? ''} — bán một phần hoặc toàn bộ',
                      ),
                      onChanged: (_) => set(() {}),
                      validator: (_) => q() <= 0 || q() > held + 1e-9 ? 'Từ 0 đến ${_qty(held)}' : null,
                    ),
                    Focus(
                      onFocusChange: (_) => set(() {}),
                      child: MoneyField(controller: price, label: 'Đơn giá bán', allowZero: true, decimal: true),
                    ),
                    DropdownButtonFormField<int?>(
                      initialValue: accountId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Nhận tiền vào'),
                      items: [
                        const DropdownMenuItem<int?>(value: null, child: Text('— Không ghi vào tài khoản —')),
                        for (final acc in accounts)
                          DropdownMenuItem<int?>(value: acc['id'] as int, child: Text(acc['name'])),
                      ],
                      onChanged: (v) => set(() => accountId = v),
                    ),
                    TextField(
                      controller: note,
                      decoration: const InputDecoration(labelText: 'Ghi chú'),
                    ),
                    const SizedBox(height: 10),
                    KV('Thu về', money(total), bold: true),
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
    await runAction(
      context,
      () => s.api.post(s.api.f('assets/$id/sales'), {
        'sale_date': dateIso(date),
        'quantity': q(),
        'unit_price': parseMoney(price.text) ?? 0,
        'financial_account_id': accountId,
        'note': note.text.trim().isEmpty ? null : note.text.trim(),
      }),
      success: 'Đã ghi nhận bán',
    );
  }

  /// Cập nhật giá mới, hoặc sửa/xoá một lần định giá đã ghi ([existing]).
  Future<void> _revalue(BuildContext context, dynamic a, {dynamic existing}) async {
    final s = context.read<AppState>();
    final edit = existing != null;
    final price = TextEditingController(text: numberInput(edit ? existing['unit_price'] : a['current_unit_price']));
    final qty = TextEditingController(text: _qty(edit ? existing['quantity'] : a['quantity']));
    final note = TextEditingController(text: edit ? existing['note'] ?? '' : '');
    var date = edit ? DateTime.parse(existing['valuation_date']) : DateTime.now();
    final ok = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AppDialog(
          title: Text(edit ? 'Sửa lần định giá' : 'Cập nhật định giá'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DateField(label: 'Ngày định giá', value: date, onChanged: (d) => set(() => date = d)),
              MoneyField(
                controller: price,
                label: edit ? 'Đơn giá' : 'Đơn giá hiện tại',
                allowZero: true,
                decimal: true,
              ),
              TextField(
                controller: qty,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Số lượng'),
              ),
              TextField(
                controller: note,
                decoration: const InputDecoration(labelText: 'Ghi chú'),
              ),
            ],
          ),
          actions: [
            if (edit && List.from(a['valuations']).length > 1)
              TextButton(
                onPressed: () => Navigator.pop(c, 'delete'),
                child: Text('Xoá', style: TextStyle(color: Theme.of(c).colorScheme.error)),
              ),
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(c, 'save'), child: const Text('Lưu')),
          ],
        ),
      ),
    );
    if (ok == null || !context.mounted) return;
    if (ok == 'delete') {
      final sure = await confirm(
        context,
        'Xoá lần định giá?',
        'Giá hiện tại sẽ lấy theo lần định giá mới nhất còn lại. Nếu lần này tạo từ khoản gửi thêm, khoản gửi vẫn giữ.',
        ok: 'Xoá',
      );
      if (!sure || !context.mounted) return;
      await runAction(
        context,
        () => s.api.delete(s.api.f('assets/$id/valuations/${existing['id']}')),
        success: 'Đã xoá',
      );
      return;
    }
    final body = {
      'valuation_date': dateIso(date),
      'unit_price': parseMoney(price.text) ?? 0,
      'quantity': double.tryParse(qty.text.replaceAll(',', '.')),
      'note': note.text.trim().isEmpty ? null : note.text.trim(),
    };
    await runAction(
      context,
      () => edit
          ? s.api.put(s.api.f('assets/$id/valuations/${existing['id']}'), body)
          : s.api.post(s.api.f('assets/$id/valuations'), body),
      success: edit ? 'Đã sửa' : 'Đã cập nhật giá',
    );
  }
}
