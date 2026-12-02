import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/icons.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';

class AssetsTab extends StatelessWidget {
  const AssetsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.read<AppState>();
    return AsyncView(
      watchMonth: false,
      load: () => s.api.get(s.api.f('assets')),
      builder: (context, d, reload) {
        final list = List.from(d['data']);
        final t = d['totals'];
        final profit = toNum(t['profit']);
        final cs = Theme.of(context).colorScheme;
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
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
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      leading: IconBubble(
        assetTypeIcons[a['asset_type']] ?? Icons.category_rounded,
        color: sold ? cs.outline : colorFor(a['asset_type']),
        size: 42,
      ),
      title: Text(
        a['name'],
        style: TextStyle(fontWeight: FontWeight.w600, decoration: sold ? TextDecoration.lineThrough : null),
      ),
      subtitle: Text('${_qty(a['quantity'])} ${a['unit'] ?? ''}', style: const TextStyle(fontSize: 12)),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(money(a['current_value']), style: const TextStyle(fontWeight: FontWeight.w800)),
          IconText(
            profit >= 0 ? Icons.arrow_drop_up_rounded : Icons.arrow_drop_down_rounded,
            rate != null ? '${toNum(rate).toStringAsFixed(1)}%' : moneyShort(profit),
            color: profit == 0 ? cs.outline : (profit > 0 ? AppColors.income : AppColors.expense),
          ),
        ],
      ),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AssetDetailScreen(id: a['id']))),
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
  late final _price = TextEditingController(text: moneyInput(widget.existing?['original_unit_price']));
  late final _note = TextEditingController(text: widget.existing?['note'] ?? '');
  late String _type = widget.existing?['asset_type'] ?? 'gold';
  late DateTime _acquired = DateTime.tryParse(widget.existing?['acquired_at'] ?? '') ?? DateTime.now();
  late bool _include = widget.existing?['include_in_net_worth'] ?? true;
  late bool _sold = widget.existing?['status'] == 'sold';

  bool get _isEdit => widget.existing != null;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final s = context.read<AppState>();
    final body = {
      'name': _name.text.trim(),
      'asset_type': _type,
      'unit': _unit.text.trim().isEmpty ? null : _unit.text.trim(),
      if (!_isEdit) 'quantity': double.parse(_qtyCtrl.text.replaceAll(',', '.')),
      'original_unit_price': parseMoney(_price.text),
      'acquired_at': dateIso(_acquired),
      'include_in_net_worth': _include,
      'note': _note.text.trim().isEmpty ? null : _note.text.trim(),
      if (_isEdit) 'status': _sold ? 'sold' : 'holding',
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
      body: Form(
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
              items: [for (final e in assetTypeLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => _type = v!),
            ),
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
            MoneyField(controller: _price, label: 'Đơn giá gốc', allowZero: true),
            DateField(label: 'Ngày mua/ghi nhận', value: _acquired, onChanged: (d) => setState(() => _acquired = d)),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Tính vào tài sản ròng'),
              value: _include,
              onChanged: (v) => setState(() => _include = v),
            ),
            if (_isEdit)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Đã bán'),
                value: _sold,
                onChanged: (v) => setState(() => _sold = v),
              ),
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
      appBar: AppBar(title: const Text('Tài sản')),
      body: AsyncView(
        watchMonth: false,
        load: () => s.api.get(s.api.f('assets/$id')),
        builder: (context, a, reload) => ListView(
          children: [
            SectionCard(
              title: a['name'],
              trailing: IconButton(
                icon: const Icon(Icons.edit),
                onPressed: () =>
                    Navigator.push(context, MaterialPageRoute(builder: (_) => AssetFormScreen(existing: a))),
              ),
              child: Column(
                children: [
                  KV('Loại', assetTypeLabels[a['asset_type']] ?? ''),
                  KV('Số lượng', '${_qty(a['quantity'])} ${a['unit'] ?? ''}'),
                  KV('Đơn giá gốc', money(a['original_unit_price'])),
                  KV('Đơn giá hiện tại', money(a['current_unit_price'])),
                  KV('Giá trị gốc', money(a['original_value'])),
                  KV('Giá trị hiện tại', money(a['current_value']), bold: true),
                  KV('Lãi/lỗ', money(a['profit']), color: moneyColor(context, toNum(a['profit']))),
                  if (a['profit_rate'] != null) KV('Tỷ suất', '${toNum(a['profit_rate']).toStringAsFixed(2)}%'),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    icon: const Icon(Icons.trending_up),
                    label: const Text('Cập nhật giá'),
                    onPressed: () => _revalue(context, a),
                  ),
                ],
              ),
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
                        '${_qty(v['quantity'])} × ${money(v['unit_price'])}${v['note'] != null ? ' · ${v['note']}' : ''}',
                      ),
                      trailing: Text(money(v['total_value'])),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _revalue(BuildContext context, dynamic a) async {
    final s = context.read<AppState>();
    final price = TextEditingController(text: moneyInput(a['current_unit_price']));
    final qty = TextEditingController(text: _qty(a['quantity']));
    final note = TextEditingController();
    var date = DateTime.now();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Cập nhật định giá'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DateField(label: 'Ngày định giá', value: date, onChanged: (d) => set(() => date = d)),
              MoneyField(controller: price, label: 'Đơn giá hiện tại', allowZero: true),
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
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Hủy')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Lưu')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    await runAction(
      context,
      () => s.api.post(s.api.f('assets/$id/valuations'), {
        'valuation_date': dateIso(date),
        'unit_price': parseMoney(price.text) ?? 0,
        'quantity': double.tryParse(qty.text.replaceAll(',', '.')),
        'note': note.text.trim().isEmpty ? null : note.text.trim(),
      }),
      success: 'Đã cập nhật giá',
    );
  }
}
