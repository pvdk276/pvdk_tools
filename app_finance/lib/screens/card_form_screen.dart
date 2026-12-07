import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/responsive.dart';
import '../widgets/style_mark.dart';
import 'wallets_screen.dart';

class CardFormScreen extends StatefulWidget {
  const CardFormScreen({super.key, this.existing});

  final dynamic existing;

  @override
  State<CardFormScreen> createState() => _CardFormScreenState();
}

class _CardFormScreenState extends State<CardFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?['card_name'] ?? '');
  late final _bank = TextEditingController(text: widget.existing?['bank_name'] ?? '');
  late final _last4 = TextEditingController(text: widget.existing?['last_four_digits'] ?? '');
  late final _limit = TextEditingController(text: moneyInput(widget.existing?['credit_limit']));
  late final _statementDay = TextEditingController(text: '${widget.existing?['statement_day'] ?? 20}');
  late final _dueDay = TextEditingController(text: '${widget.existing?['payment_due_day'] ?? 5}');
  late final _rate = TextEditingController(
    text: widget.existing?['interest_rate'] != null ? '${toNum(widget.existing['interest_rate'])}' : '',
  );
  late final _openingDebt = TextEditingController(text: moneyInput(widget.existing?['opening_debt']));
  late String _network = widget.existing?['network'] ?? 'visa';
  late bool _active = (widget.existing?['status'] ?? 'active') == 'active';
  late String? _color = widget.existing?['color'];
  late String _pattern = widget.existing?['pattern'] ?? 'none';
  bool _busy = false;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final s = context.read<AppState>();
    final body = {
      'card_name': _name.text.trim(),
      'bank_name': _bank.text.trim(),
      'network': _network,
      'last_four_digits': _last4.text.trim().isEmpty ? null : _last4.text.trim(),
      'credit_limit': parseMoney(_limit.text) ?? 0,
      'statement_day': int.parse(_statementDay.text),
      'payment_due_day': int.parse(_dueDay.text),
      'interest_rate': _rate.text.trim().isEmpty ? null : double.tryParse(_rate.text.replaceAll(',', '.')),
      'opening_debt': parseMoney(_openingDebt.text) ?? 0,
      'color': _color,
      'pattern': _pattern,
      if (widget.existing != null) 'status': _active ? 'active' : 'inactive',
    };
    setState(() => _busy = true);
    final r = await runAction(
      context,
      () => widget.existing == null
          ? s.api.post(s.api.f('credit-cards'), body)
          : s.api.put(s.api.f('credit-cards/${widget.existing['id']}'), body),
    );
    if (mounted) setState(() => _busy = false);
    if (r != null && mounted) Navigator.pop(context, true);
  }

  String? _req(String? v) => (v ?? '').trim().isEmpty ? 'Bắt buộc' : null;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.existing == null ? 'Thêm thẻ tín dụng' : 'Sửa thẻ')),
      body: ContentWidth(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Tên thẻ'),
                validator: _req,
              ),
              TextFormField(
                controller: _bank,
                decoration: const InputDecoration(labelText: 'Ngân hàng phát hành'),
                validator: _req,
              ),
              DropdownButtonFormField<String>(
                initialValue: _network,
                decoration: const InputDecoration(labelText: 'Mạng lưới'),
                items: const [
                  DropdownMenuItem(value: 'visa', child: Text('Visa')),
                  DropdownMenuItem(value: 'mastercard', child: Text('Mastercard')),
                  DropdownMenuItem(value: 'jcb', child: Text('JCB')),
                  DropdownMenuItem(value: 'amex', child: Text('Amex')),
                  DropdownMenuItem(value: 'napas', child: Text('Napas')),
                  DropdownMenuItem(value: 'other', child: Text('Khác')),
                ],
                onChanged: (v) => setState(() => _network = v!),
              ),
              TextFormField(
                controller: _last4,
                keyboardType: TextInputType.number,
                maxLength: 4,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: '4 số cuối (không bắt buộc)',
                  helperText: 'Không nhập số thẻ đầy đủ, CVV hoặc PIN',
                ),
                validator: (v) => (v ?? '').isNotEmpty && v!.length != 4 ? 'Nhập đúng 4 số' : null,
              ),
              MoneyField(controller: _limit, label: 'Hạn mức'),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _statementDay,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: 'Ngày chốt sao kê'),
                      validator: (v) {
                        final n = int.tryParse(v ?? '');
                        return n == null || n < 1 || n > 31 ? '1–31' : null;
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _dueDay,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: 'Ngày thanh toán sao kê'),
                      validator: (v) {
                        final n = int.tryParse(v ?? '');
                        return n == null || n < 1 || n > 31 ? '1–31' : null;
                      },
                    ),
                  ),
                ],
              ),
              TextFormField(
                controller: _rate,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Lãi suất (%/năm, không bắt buộc)'),
              ),
              MoneyField(
                controller: _openingDebt,
                label: 'Dư nợ hiện có khi bắt đầu theo dõi',
                required: false,
                helper: 'Dư nợ chưa thanh toán trước khi dùng app',
              ),
              if (widget.existing != null)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Đang sử dụng'),
                  value: _active,
                  onChanged: (v) => setState(() => _active = v),
                ),
              MarkPicker(
                color: _color,
                pattern: _pattern,
                icon: Icons.credit_card_rounded,
                autoColor: CreditCardVisual.baseColor({'network': _network}),
                onChanged: (c, p) => setState(() {
                  _color = c;
                  _pattern = p;
                }),
              ),
              const SizedBox(height: 12),
              const InfoNote('Giao dịch sau ngày chốt sẽ thuộc kỳ sao kê tháng tiếp theo.'),
              const SizedBox(height: 12),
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
