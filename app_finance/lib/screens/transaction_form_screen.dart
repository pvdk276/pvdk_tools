import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';

/// Form thêm/sửa giao dịch Thu / Chi / Chuyển khoản nội bộ.
class TransactionFormScreen extends StatefulWidget {
  const TransactionFormScreen({super.key, this.existing, this.initialKind = 'expense'});

  final dynamic existing;
  final String initialKind;

  @override
  State<TransactionFormScreen> createState() => _TransactionFormScreenState();
}

class _TransactionFormScreenState extends State<TransactionFormScreen> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _desc = TextEditingController();
  final _ref = TextEditingController();
  final _note = TextEditingController();

  late String _kind;
  String _nature = 'consumption';
  String _method = 'cash';
  DateTime _date = DateTime.now();
  int? _categoryId;
  int? _accountId;
  int? _toAccountId;
  int? _cardId;
  bool _draft = false;
  bool _busy = false;

  List _categories = [];
  List _accounts = [];
  List _cards = [];
  bool _loaded = false;

  bool get _isEdit => widget.existing != null;
  bool get _confirmedEdit => _isEdit && widget.existing['status'] == 'confirmed';

  @override
  void initState() {
    super.initState();
    _kind = widget.initialKind;
    final e = widget.existing;
    if (e != null) {
      _kind = e['kind'];
      _nature = e['expense_nature'] ?? 'consumption';
      _method = e['payment_method'] ?? 'cash';
      _date = DateTime.parse(e['transaction_date']);
      _categoryId = e['category_id'];
      _accountId = e['financial_account_id'];
      _toAccountId = e['to_account_id'];
      _cardId = e['credit_card_id'];
      _amount.text = moneyInput(e['amount']);
      _desc.text = e['description'] ?? '';
      _ref.text = e['reference_no'] ?? '';
      _note.text = e['note'] ?? '';
      _draft = e['status'] == 'draft';
    }
    _load();
  }

  Future<void> _load() async {
    final api = context.read<AppState>().api;
    try {
      final r = await Future.wait([
        api.get(api.f('categories')),
        api.get(api.f('accounts')),
        api.get(api.f('credit-cards')),
      ]);
      setState(() {
        _categories = r[0] as List;
        _accounts = r[1] as List;
        _cards = r[2] as List;
        _loaded = true;
        if (!_isEdit) {
          _accountId = _accounts.isNotEmpty ? _accounts.first['id'] : null;
          _cardId = _cards.isNotEmpty ? _cards.first['id'] : null;
        }
      });
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  List get _catsForKind => _categories.where((c) => c['type'] == _kind).toList();

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final s = context.read<AppState>();
    final body = <String, dynamic>{
      'kind': _kind,
      'transaction_date': dateIso(_date),
      'amount': parseMoney(_amount.text),
      'description': _desc.text.trim().isEmpty ? null : _desc.text.trim(),
      'reference_no': _ref.text.trim().isEmpty ? null : _ref.text.trim(),
      'note': _note.text.trim().isEmpty ? null : _note.text.trim(),
      'category_id': _kind == 'transfer' ? null : _categoryId,
      if (_kind == 'expense') 'expense_nature': _nature,
      if (_kind == 'expense') 'payment_method': _method,
      'financial_account_id': (_kind == 'expense' && _method == 'credit_card') ? null : _accountId,
      if (_kind == 'transfer') 'to_account_id': _toAccountId,
      if (_kind == 'expense' && _method == 'credit_card') 'credit_card_id': _cardId,
      if (!_isEdit) 'status': _draft ? 'draft' : 'confirmed',
    };
    setState(() => _busy = true);
    try {
      if (_isEdit) {
        await s.api.put(s.api.f('transactions/${widget.existing['id']}'), body);
      } else {
        final res = await s.api.post(s.api.f('transactions'), body);
        final warnings = List<String>.from(res['warnings'] ?? []);
        if (warnings.isNotEmpty && mounted) {
          await showDialog(
            context: context,
            builder: (c) => AlertDialog(
              icon: const Icon(Icons.warning_amber),
              title: const Text('Có thể trùng giao dịch'),
              content: Text(
                '${warnings.join('\n')}\n\nGiao dịch đã được lưu. Nếu trùng, hãy hủy giao dịch trong danh sách.',
              ),
              actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Đã hiểu'))],
            ),
          );
        }
      }
      s.changed();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = _confirmedEdit; // giao dịch đã xác nhận chỉ sửa mô tả/danh mục
    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'Sửa giao dịch' : 'Thêm giao dịch')),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (!_isEdit)
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'expense', label: Text('Chi'), icon: Icon(Icons.north_east)),
                        ButtonSegment(value: 'income', label: Text('Thu'), icon: Icon(Icons.south_west)),
                        ButtonSegment(value: 'transfer', label: Text('Chuyển'), icon: Icon(Icons.swap_horiz)),
                      ],
                      selected: {_kind},
                      onSelectionChanged: (v) => setState(() {
                        _kind = v.first;
                        _categoryId = null;
                      }),
                    ),
                  if (locked)
                    const InfoNote(
                      'Giao dịch đã xác nhận chỉ được sửa danh mục, nội dung, ghi chú. '
                      'Muốn đổi số tiền/tài khoản, hãy hủy và tạo giao dịch mới.',
                    ),
                  const SizedBox(height: 12),
                  IgnorePointer(
                    ignoring: locked,
                    child: Opacity(
                      opacity: locked ? .5 : 1,
                      child: Column(
                        children: [
                          MoneyField(controller: _amount, label: 'Số tiền'),
                          DateField(label: 'Ngày giao dịch', value: _date, onChanged: (d) => setState(() => _date = d)),
                        ],
                      ),
                    ),
                  ),
                  if (_kind != 'transfer')
                    DropdownButtonFormField<int>(
                      initialValue: _catsForKind.any((c) => c['id'] == _categoryId) ? _categoryId : null,
                      decoration: const InputDecoration(labelText: 'Danh mục'),
                      items: [
                        for (final c in _catsForKind) DropdownMenuItem(value: c['id'] as int, child: Text(c['name'])),
                      ],
                      onChanged: (v) => setState(() {
                        _categoryId = v;
                        final name = _catsForKind.firstWhere((c) => c['id'] == v)['name'].toString();
                        if (_kind == 'expense' && name.contains('Phí & lãi')) _nature = 'financial';
                      }),
                      validator: (v) => v == null ? 'Chọn danh mục' : null,
                    ),
                  TextFormField(
                    controller: _desc,
                    decoration: const InputDecoration(labelText: 'Nội dung'),
                  ),
                  IgnorePointer(
                    ignoring: locked,
                    child: Opacity(opacity: locked ? .5 : 1, child: _sourceFields()),
                  ),
                  TextFormField(
                    controller: _ref,
                    decoration: const InputDecoration(labelText: 'Mã giao dịch / số hóa đơn (nếu có)'),
                  ),
                  TextFormField(
                    controller: _note,
                    decoration: const InputDecoration(labelText: 'Ghi chú'),
                    maxLines: 2,
                  ),
                  if (!_isEdit)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Lưu nháp'),
                      subtitle: const Text('Nháp chưa ảnh hưởng số dư, dư nợ và báo cáo'),
                      value: _draft,
                      onChanged: (v) => setState(() => _draft = v),
                    ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _busy ? null : _save,
                    child: Padding(padding: const EdgeInsets.all(12), child: Text(_busy ? 'Đang lưu...' : 'Lưu')),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _accountDropdown(String label, int? value, ValueChanged<int?> onChanged) {
    return DropdownButtonFormField<int>(
      initialValue: _accounts.any((a) => a['id'] == value) ? value : null,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final a in _accounts)
          DropdownMenuItem(value: a['id'] as int, child: Text('${a['name']} (${money(a['current_balance'])})')),
      ],
      onChanged: onChanged,
      validator: (v) => v == null ? 'Chọn tài khoản' : null,
    );
  }

  Widget _sourceFields() {
    if (_kind == 'income') {
      return _accountDropdown('Tài khoản nhận', _accountId, (v) => setState(() => _accountId = v));
    }
    if (_kind == 'transfer') {
      return Column(
        children: [
          _accountDropdown('Từ tài khoản', _accountId, (v) => setState(() => _accountId = v)),
          _accountDropdown('Đến tài khoản', _toAccountId, (v) => setState(() => _toAccountId = v)),
          const InfoNote('Chuyển tiền nội bộ không phải thu nhập hay chi tiêu.'),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Text('Phương thức thanh toán', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          children: [
            for (final m in ['cash', 'bank', 'ewallet', 'credit_card', 'other'])
              ChoiceChip(
                label: Text(paymentMethodLabels[m]!),
                selected: _method == m,
                onSelected: (_) => setState(() => _method = m),
              ),
          ],
        ),
        if (_method == 'credit_card') ...[
          if (_cards.isEmpty)
            const InfoNote('Chưa có thẻ tín dụng. Hãy thêm thẻ ở mục Ví & Nợ.', warning: true)
          else
            DropdownButtonFormField<int>(
              initialValue: _cards.any((c) => c['id'] == _cardId) ? _cardId : null,
              decoration: const InputDecoration(labelText: 'Thẻ tín dụng'),
              items: [
                for (final c in _cards)
                  DropdownMenuItem(
                    value: c['id'] as int,
                    child: Text(
                      '${c['card_name']} ${c['last_four_digits'] != null ? '•••• ${c['last_four_digits']}' : ''}',
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _cardId = v),
              validator: (v) => v == null ? 'Chọn thẻ' : null,
            ),
          const InfoNote('Chi tiêu được ghi nhận ngay; tiền tài khoản chưa bị trừ. Dư nợ thẻ tăng tương ứng.'),
        ] else if (_method != 'other')
          _accountDropdown('Tài khoản trả', _accountId, (v) => setState(() => _accountId = v)),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Chi phí tài chính'),
          subtitle: const Text('Lãi, phí ngân hàng, phí thường niên, phí chuyển đổi ngoại tệ...'),
          value: _nature == 'financial',
          onChanged: (v) => setState(() => _nature = v ? 'financial' : 'consumption'),
        ),
      ],
    );
  }
}
