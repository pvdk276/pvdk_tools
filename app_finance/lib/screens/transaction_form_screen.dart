import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/icons.dart';
import '../core/theme.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import 'expense_group_screens.dart';

/// Form thêm/sửa giao dịch Thu / Chi / Chuyển khoản nội bộ.
class TransactionFormScreen extends StatefulWidget {
  const TransactionFormScreen({super.key, this.existing, this.initialKind = 'expense', this.initialGroupId});

  final dynamic existing;
  final String initialKind;

  /// Mở từ màn "Khoản chi có chi tiết": chi tiết mới tự thuộc khoản chi này.
  final int? initialGroupId;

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
  bool _recurring = false;
  int? _groupId;
  List _groups = [];

  /// Thành viên thực hiện giao dịch.
  int? _performerId;
  List _members = [];
  bool _busy = false;

  List _categories = [];
  List _accounts = [];
  List _cards = [];
  bool _loaded = false;

  bool get _isEdit => widget.existing != null;

  /// Đã thực chi/thu thì khóa số tiền/tài khoản. Khoản chi chưa tích "Đã thanh toán" vẫn sửa được.
  bool get _locked =>
      _isEdit &&
      widget.existing['status'] == 'confirmed' &&
      (widget.existing['kind'] != 'expense' || widget.existing['paid_at'] != null);

  Color get _color => switch (_kind) {
    'income' => AppColors.income,
    'expense' => AppColors.expense,
    _ => Theme.of(context).colorScheme.primary,
  };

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
      _groupId = e['expense_group_id'];
      _performerId = e['performed_by'];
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
        api.get(api.f('expense-groups'), query: {'status': 'open'}),
        api.get(api.f('')),
      ]);
      setState(() {
        _categories = r[0] as List;
        _accounts = r[1] as List;
        _cards = r[2] as List;
        _groups = r[3] as List;
        final fam = r[4] as Map;
        _members = List.from(fam['members'] ?? []);
        _performerId ??= fam['me'] as int?;
        _groupId ??= widget.initialGroupId;
        // Khoản chi đã đóng nhưng giao dịch đang thuộc về nó vẫn phải hiển thị được.
        if (_groupId != null && !_groups.any((g) => g['id'] == _groupId)) {
          _groups = [
            ..._groups,
            {'id': _groupId, 'name': widget.existing?['group']?['name'] ?? 'Khoản chi #$_groupId'},
          ];
        }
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
    if (_kind != 'transfer' && _categoryId == null) {
      showError(context, 'Chọn danh mục');
      return;
    }
    final s = context.read<AppState>();
    final card = _kind == 'expense' && _method == 'credit_card';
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
      'financial_account_id': card || (_kind == 'expense' && _method == 'other') ? null : _accountId,
      if (_kind == 'transfer') 'to_account_id': _toAccountId,
      if (card) 'credit_card_id': _cardId,
      if (!_isEdit) 'status': _draft ? 'draft' : 'confirmed',
      if (_kind == 'expense') 'expense_group_id': _groupId,
      if (_performerId != null) 'performed_by': _performerId,
      if (!_isEdit && (_kind == 'expense' || _kind == 'income') && _recurring) 'make_recurring': true,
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
              icon: const Icon(Icons.content_copy_rounded, color: AppColors.warning),
              title: const Text('Có thể trùng'),
              content: Text('${warnings.join('\n')}\n\nĐã lưu. Nếu trùng, hãy hủy giao dịch.'),
              actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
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
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'Sửa giao dịch' : 'Giao dịch mới')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: _color, minimumSize: const Size.fromHeight(54)),
            onPressed: _busy || !_loaded ? null : _save,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.check_rounded),
            label: const Text('Lưu'),
          ),
        ),
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  if (!_isEdit)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                      child: SegmentedButton<String>(
                        style: SegmentedButton.styleFrom(selectedBackgroundColor: _color),
                        segments: [
                          for (final k in ['expense', 'income', 'transfer'])
                            ButtonSegment(
                              value: k,
                              icon: Icon(kindIcons[k]),
                              label: Text(const {'expense': 'Chi', 'income': 'Thu', 'transfer': 'Chuyển'}[k]!),
                            ),
                        ],
                        selected: {_kind},
                        showSelectedIcon: false,
                        onSelectionChanged: (v) => setState(() {
                          _kind = v.first;
                          _categoryId = null;
                        }),
                      ),
                    ),
                  if (_locked)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: InfoNote(
                        'Đã thanh toán/xác nhận: chỉ sửa danh mục, nội dung, ghi chú. Muốn đổi số tiền/tài khoản, hãy bỏ thanh toán hoặc hủy và tạo mới.',
                        warning: true,
                      ),
                    ),
                  _amountField(),
                  if (_kind != 'transfer') _categoryGrid(),
                  _section([
                    IgnorePointer(
                      ignoring: _locked,
                      child: DateField(label: 'Ngày', value: _date, onChanged: (d) => setState(() => _date = d)),
                    ),
                    TextFormField(
                      controller: _desc,
                      decoration: const InputDecoration(labelText: 'Nội dung', prefixIcon: Icon(Icons.notes_rounded)),
                    ),
                  ]),
                  IgnorePointer(
                    ignoring: _locked,
                    child: Opacity(opacity: _locked ? .45 : 1, child: _sourceSection()),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        if (_kind == 'expense')
                          FilterChip(
                            avatar: Icon(
                              Icons.percent_rounded,
                              size: 18,
                              color: _nature == 'financial' ? cs.onPrimary : cs.primary,
                            ),
                            label: const Text('CP tài chính'),
                            selected: _nature == 'financial',
                            selectedColor: cs.primary,
                            labelStyle: TextStyle(color: _nature == 'financial' ? cs.onPrimary : null),
                            tooltip: 'Lãi, phí ngân hàng, phí thường niên, phí chuyển đổi ngoại tệ...',
                            onSelected: _locked
                                ? null
                                : (v) => setState(() => _nature = v ? 'financial' : 'consumption'),
                          ),
                        if (!_isEdit)
                          FilterChip(
                            avatar: Icon(
                              Icons.edit_note_rounded,
                              size: 18,
                              color: _draft ? Colors.white : AppColors.warning,
                            ),
                            label: const Text('Nháp'),
                            selected: _draft,
                            selectedColor: AppColors.warning,
                            labelStyle: TextStyle(color: _draft ? Colors.white : null),
                            tooltip: 'Nháp chưa ảnh hưởng số dư và báo cáo',
                            onSelected: (v) => setState(() => _draft = v),
                          ),
                      ],
                    ),
                  ),
                  if (_members.length > 1 && _kind != 'transfer') _memberSection(),
                  if (_kind == 'expense' && !_isEdit)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: InfoNote(
                        'Khoản chi chỉ được lưu. Tích "Đã thanh toán" ở danh sách giao dịch/Tổng quan '
                        'để tính vào thực tế đã chi và trừ Còn lại.',
                      ),
                    ),
                  if (_kind == 'expense') _planSection(),
                  if (_kind == 'income' && !_isEdit)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Card(
                        child: CheckboxListTile(
                          secondary: IconBubble(
                            Icons.repeat_rounded,
                            color: _recurring
                                ? Theme.of(context).colorScheme.primary
                                : Theme.of(context).colorScheme.outline,
                            size: 36,
                          ),
                          title: const Text('Thu cố định hàng tháng', style: TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: const Text(
                            'vd Lương — tự đưa vào kế hoạch thu các tháng sau',
                            style: TextStyle(fontSize: 12),
                          ),
                          value: _recurring,
                          onChanged: (v) => setState(() => _recurring = v ?? false),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Card(
                      child: ExpansionTile(
                        leading: const Icon(Icons.more_horiz_rounded),
                        title: const Text('Thêm'),
                        shape: const Border(),
                        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        initiallyExpanded: _ref.text.isNotEmpty || _note.text.isNotEmpty,
                        children: [
                          TextFormField(
                            controller: _ref,
                            decoration: const InputDecoration(
                              labelText: 'Mã GD / số hóa đơn',
                              prefixIcon: Icon(Icons.tag_rounded),
                            ),
                          ),
                          TextFormField(
                            controller: _note,
                            maxLines: 2,
                            decoration: const InputDecoration(
                              labelText: 'Ghi chú',
                              prefixIcon: Icon(Icons.sticky_note_2_outlined),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  /// Chọn thành viên thực hiện khoản thu/chi.
  Widget _memberSection() {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.person_pin_rounded, size: 18, color: cs.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Text(
                    'Thành viên',
                    style: TextStyle(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final m in _members)
                    ChoiceChip(
                      avatar: MemberAvatar(m['name'], size: 22),
                      label: Text(m['name']),
                      selected: _performerId == m['id'],
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _performerId = m['id'] as int),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Chi cố định hàng tháng + thuộc khoản chi có chi tiết.
  Widget _planSection() {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Card(
        child: Column(
          children: [
            if (!_isEdit)
              CheckboxListTile(
                secondary: IconBubble(Icons.repeat_rounded, color: _recurring ? cs.primary : cs.outline, size: 36),
                title: const Text('Chi cố định hàng tháng', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text('Tự đưa vào dự kiến các tháng sau', style: TextStyle(fontSize: 12)),
                value: _recurring,
                onChanged: (v) => setState(() {
                  _recurring = v ?? false;
                  if (_recurring) _draft = false;
                }),
              ),
            if (!_isEdit) const Divider(indent: 68),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: DropdownButtonFormField<int>(
                initialValue: _groupId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Thuộc khoản chi (có chi tiết)',
                  prefixIcon: Icon(Icons.folder_open_rounded, color: groupColor),
                ),
                items: [
                  const DropdownMenuItem<int>(value: null, child: Text('— Không —')),
                  for (final g in _groups) DropdownMenuItem<int>(value: g['id'] as int, child: Text(g['name'])),
                  const DropdownMenuItem<int>(
                    value: -1,
                    child: Row(
                      children: [
                        Icon(Icons.create_new_folder_rounded, size: 18, color: groupColor),
                        SizedBox(width: 8),
                        Text('Tạo khoản chi mới…'),
                      ],
                    ),
                  ),
                ],
                onChanged: (v) async {
                  if (v != -1) {
                    setState(() => _groupId = v);
                    return;
                  }
                  final g = await showGroupForm(context);
                  if (!mounted) return;
                  setState(() {
                    if (g != null) {
                      _groups = [..._groups, g];
                      _groupId = g['id'];
                    }
                  });
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(List<Widget> children) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
    child: Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        child: Column(children: children),
      ),
    ),
  );

  Widget _amountField() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: IgnorePointer(
        ignoring: _locked,
        child: TextFormField(
          controller: _amount,
          autofocus: !_isEdit,
          textAlign: TextAlign.center,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, ThousandsFormatter()],
          style: TextStyle(fontSize: 38, fontWeight: FontWeight.w800, color: _color, letterSpacing: -1),
          decoration: InputDecoration(
            hintText: '0',
            hintStyle: TextStyle(color: _color.withValues(alpha: .35)),
            suffixText: '₫',
            suffixStyle: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: _color),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
          validator: (v) => (parseMoney(v ?? '') ?? 0) <= 0 ? 'Nhập số tiền' : null,
        ),
      ),
    );
  }

  Widget _categoryGrid() {
    final cats = _catsForKind;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: LayoutBuilder(
            builder: (context, c) {
              final w = (c.maxWidth / 4).floorToDouble();
              return Wrap(
                children: [
                  for (final cat in cats)
                    SizedBox(
                      width: w,
                      child: _CategoryChoice(
                        name: cat['name'],
                        type: _kind,
                        selected: _categoryId == cat['id'],
                        onTap: () => setState(() {
                          _categoryId = cat['id'];
                          if (_kind == 'expense' && cat['name'].toString().contains('Phí & lãi')) _nature = 'financial';
                        }),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _accountDropdown(
    String label,
    int? value,
    ValueChanged<int?> onChanged, {
    IconData icon = Icons.account_balance_wallet_rounded,
  }) {
    return DropdownButtonFormField<int>(
      initialValue: _accounts.any((a) => a['id'] == value) ? value : null,
      isExpanded: true,
      decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon)),
      items: [
        for (final a in _accounts)
          DropdownMenuItem(
            value: a['id'] as int,
            child: Row(
              children: [
                Icon(accountTypeIcons[a['type']], size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text(a['name'], overflow: TextOverflow.ellipsis)),
                Text(moneyShort(a['current_balance']), style: const TextStyle(fontSize: 12)),
              ],
            ),
          ),
      ],
      onChanged: onChanged,
      validator: (v) => v == null ? 'Chọn tài khoản' : null,
    );
  }

  Widget _sourceSection() {
    if (_kind == 'income') {
      return _section([
        _accountDropdown('Vào tài khoản', _accountId, (v) => setState(() => _accountId = v), icon: Icons.login_rounded),
      ]);
    }
    if (_kind == 'transfer') {
      return _section([
        _accountDropdown('Từ', _accountId, (v) => setState(() => _accountId = v), icon: Icons.logout_rounded),
        _accountDropdown('Đến', _toAccountId, (v) => setState(() => _toAccountId = v), icon: Icons.login_rounded),
        const InfoNote('Chuyển tiền nội bộ không phải thu nhập hay chi tiêu.'),
      ]);
    }
    final cs = Theme.of(context).colorScheme;
    return _section([
      const SizedBox(height: 10),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (final m in ['cash', 'bank', 'ewallet', 'credit_card', 'other'])
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => setState(() => _method = m),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    children: [
                      IconBubble(
                        paymentMethodIcons[m]!,
                        color: _method == m ? cs.primary : cs.outline,
                        size: 42,
                        filled: _method == m,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        paymentMethodLabels[m]!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: _method == m ? FontWeight.w700 : FontWeight.w500,
                          color: _method == m ? cs.primary : cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
      if (_method == 'credit_card') ...[
        if (_cards.isEmpty)
          const InfoNote('Chưa có thẻ tín dụng — thêm ở Ví & Nợ.', warning: true)
        else
          DropdownButtonFormField<int>(
            initialValue: _cards.any((c) => c['id'] == _cardId) ? _cardId : null,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Thẻ', prefixIcon: Icon(Icons.credit_card_rounded)),
            items: [
              for (final c in _cards)
                DropdownMenuItem(
                  value: c['id'] as int,
                  child: Text('${c['card_name']}${c['last_four_digits'] != null ? ' •${c['last_four_digits']}' : ''}'),
                ),
            ],
            onChanged: (v) => setState(() => _cardId = v),
            validator: (v) => v == null ? 'Chọn thẻ' : null,
          ),
        const InfoNote('Khi tích "Đã thanh toán" và chọn ghi nợ thẻ: dư nợ thẻ tăng; tiền tài khoản chưa bị trừ.'),
      ] else if (_method != 'other')
        _accountDropdown(
          'Tài khoản',
          _accountId,
          (v) => setState(() => _accountId = v),
          icon: paymentMethodIcons[_method]!,
        ),
    ]);
  }
}

class _CategoryChoice extends StatelessWidget {
  const _CategoryChoice({required this.name, required this.type, required this.selected, required this.onTap});

  final String name;
  final String type;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = colorFor(name);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: selected ? color : Colors.transparent, width: 2),
              ),
              padding: const EdgeInsets.all(2),
              child: IconBubble(
                categoryIcon(name, type: type),
                color: color,
                size: 44,
                filled: selected,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }
}
