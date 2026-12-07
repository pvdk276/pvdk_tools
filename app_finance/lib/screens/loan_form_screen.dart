import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import '../widgets/responsive.dart';
import '../widgets/rate_periods_editor.dart';

class LoanFormScreen extends StatefulWidget {
  const LoanFormScreen({super.key});

  @override
  State<LoanFormScreen> createState() => _LoanFormScreenState();
}

class _LoanFormScreenState extends State<LoanFormScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _lender = TextEditingController();
  final _contract = TextEditingController();
  final _principal = TextEditingController();
  final _tracking = TextEditingController();
  final _rate = TextEditingController();
  final _feeRate = TextEditingController();
  DateTime _disbursed = DateTime.now();
  DateTime _firstPayment = DateTime(DateTime.now().year, DateTime.now().month + 1, DateTime.now().day);
  DateTime? _trackingStart;

  /// Ngày đáo hạn (kỳ trả cuối cùng); số kỳ được tính từ ngày trả kỳ đầu đến ngày này.
  late DateTime _maturity = maturityFrom(_firstPayment, 120);
  String _method = 'equal_principal';
  String _interestType = 'fixed';
  String _interestMethod = 'reducing_balance';
  final List<RatePeriodInput> _ratePeriods = [];
  String _dayCount = 'actual_365';
  bool _existingLoan = false;
  bool _recordDisbursement = false;
  int? _receiveAccount;
  late int? _assigneeId = context.read<AppState>().memberFilter ?? context.read<AppState>().myId;
  List _accounts = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final api = context.read<AppState>().api;
    api.get(api.f('accounts')).then((v) => setState(() => _accounts = v as List)).catchError((_) {});
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_maturity.isBefore(_firstPayment)) {
      showError(context, 'Ngày đáo hạn phải sau ngày trả kỳ đầu');
      return;
    }
    final s = context.read<AppState>();
    final body = {
      'name': _name.text.trim(),
      'lender': _lender.text.trim(),
      'contract_no': _contract.text.trim().isEmpty ? null : _contract.text.trim(),
      'disbursed_at': dateIso(_disbursed),
      'original_principal': parseMoney(_principal.text),
      if (_existingLoan) 'tracking_principal': parseMoney(_tracking.text),
      if (_existingLoan && _trackingStart != null) 'tracking_start_date': dateIso(_trackingStart!),
      'annual_interest_rate': double.parse(_rate.text.replaceAll(',', '.')),
      'interest_type': _interestType,
      'day_count': _dayCount,
      'repayment_method': _method,
      'interest_method': _interestMethod,
      if (_ratePeriods.isNotEmpty) 'rate_periods': _ratePeriods.map((r) => r.toJson()).toList(),
      'payment_day': _firstPayment.day,
      'first_payment_date': dateIso(_firstPayment),
      'term_periods': periodsUntil(_firstPayment, _maturity),
      'maturity_date': dateIso(_maturity),
      'prepayment_fee_rate': _feeRate.text.trim().isEmpty ? null : double.tryParse(_feeRate.text.replaceAll(',', '.')),
      if (_recordDisbursement && !_existingLoan) 'receive_account_id': _receiveAccount,
      'assignee_id': _assigneeId,
    };
    setState(() => _busy = true);
    final r = await runAction(
      context,
      () => s.api.post(s.api.f('loans'), body),
      success: 'Đã tạo khoản vay và lịch trả nợ',
    );
    if (mounted) setState(() => _busy = false);
    if (r != null && mounted) Navigator.pop(context, true);
  }

  String? _req(String? v) => (v ?? '').trim().isEmpty ? 'Bắt buộc' : null;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Thêm khoản vay')),
      body: ContentWidth(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Tên khoản vay (vd: Vay mua nhà)'),
                validator: _req,
              ),
              TextFormField(
                controller: _lender,
                decoration: const InputDecoration(labelText: 'Ngân hàng / bên cho vay'),
                validator: _req,
              ),
              TextFormField(
                controller: _contract,
                decoration: const InputDecoration(labelText: 'Mã hợp đồng (không bắt buộc)'),
              ),
              DateField(label: 'Ngày giải ngân', value: _disbursed, onChanged: (d) => setState(() => _disbursed = d)),
              MoneyField(controller: _principal, label: 'Số tiền vay ban đầu'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Khoản vay đã trả một phần'),
                subtitle: const Text('Bắt đầu theo dõi từ dư nợ gốc hiện tại'),
                value: _existingLoan,
                onChanged: (v) => setState(() => _existingLoan = v),
              ),
              if (_existingLoan) ...[
                MoneyField(controller: _tracking, label: 'Dư nợ gốc hiện tại'),
                DateField(
                  label: 'Tính lãi từ ngày (kỳ trả gần nhất)',
                  value: _trackingStart ?? DateTime.now(),
                  onChanged: (d) => setState(() => _trackingStart = d),
                ),
              ],
              TextFormField(
                controller: _rate,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Lãi suất (%/năm)',
                  helperText: 'Mức cơ sở; dùng cho các tháng chưa thiết lập lãi riêng',
                ),
                validator: (v) => double.tryParse((v ?? '').replaceAll(',', '.')) == null ? 'Nhập số' : null,
              ),
              DropdownButtonFormField<String>(
                initialValue: _interestType,
                decoration: const InputDecoration(labelText: 'Loại lãi suất'),
                items: const [
                  DropdownMenuItem(value: 'fixed', child: Text('Cố định')),
                  DropdownMenuItem(value: 'floating', child: Text('Thả nổi')),
                ],
                onChanged: (v) => setState(() => _interestType = v!),
              ),
              DropdownButtonFormField<String>(
                initialValue: _method,
                decoration: const InputDecoration(labelText: 'Phương thức trả gốc'),
                items: [
                  for (final e in loanMethodLabels.entries.where((e) => e.key != 'custom'))
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() {
                  _method = v!;
                  if (_method == 'annuity') _interestMethod = 'reducing_balance';
                }),
              ),
              DropdownButtonFormField<String>(
                key: ValueKey('im-$_method'),
                initialValue: _interestMethod,
                decoration: InputDecoration(
                  labelText: 'Phương pháp tính lãi',
                  helperText: _interestMethod == 'flat'
                      ? 'Lãi mỗi kỳ tính trên số tiền vay ban đầu, không giảm khi trả gốc'
                      : 'Lãi mỗi kỳ tính trên dư nợ gốc còn lại',
                ),
                items: [
                  for (final e in interestMethodLabels.entries)
                    DropdownMenuItem(
                      value: e.key,
                      enabled: !(e.key == 'flat' && _method == 'annuity'),
                      child: Text(e.value),
                    ),
                ],
                onChanged: (v) => setState(() => _interestMethod = v!),
              ),
              DropdownButtonFormField<String>(
                initialValue: _dayCount,
                decoration: const InputDecoration(labelText: 'Quy tắc tính ngày'),
                items: const [
                  DropdownMenuItem(value: 'actual_365', child: Text('Thực tế/365')),
                  DropdownMenuItem(value: 'actual_360', child: Text('Thực tế/360')),
                  DropdownMenuItem(value: '30_360', child: Text('30/360')),
                ],
                onChanged: (v) => setState(() => _dayCount = v!),
              ),
              DateField(
                label: 'Ngày trả kỳ đầu tiên',
                value: _firstPayment,
                onChanged: (d) => setState(() => _firstPayment = d),
              ),
              DateField(label: 'Ngày đáo hạn', value: _maturity, onChanged: (d) => setState(() => _maturity = d)),
              if (_maturity.isBefore(_firstPayment))
                const InfoNote('Ngày đáo hạn phải sau ngày trả kỳ đầu.', warning: true),
              const SizedBox(height: 16),
              Text('Lãi suất theo từng tháng', style: Theme.of(context).textTheme.titleSmall),
              Text(
                'Ví dụ: ưu đãi 7% từ tháng đầu, thả nổi 10,5% từ tháng thứ 13. '
                'Mỗi mức áp dụng cho các kỳ đến hạn từ tháng đó trở đi.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              RatePeriodsEditor(items: _ratePeriods, defaultMonth: _firstPayment),
              TextFormField(
                controller: _feeRate,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Phí trả nợ trước hạn (% trên gốc trả trước)'),
              ),
              if (!_existingLoan) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ghi nhận tiền giải ngân vào tài khoản'),
                  subtitle: const Text('Tài khoản tăng, nợ tăng — không tính là thu nhập'),
                  value: _recordDisbursement,
                  onChanged: (v) => setState(() => _recordDisbursement = v),
                ),
                if (_recordDisbursement)
                  DropdownButtonFormField<int>(
                    initialValue: _receiveAccount,
                    decoration: const InputDecoration(labelText: 'Tài khoản nhận'),
                    items: [for (final a in _accounts) DropdownMenuItem(value: a['id'] as int, child: Text(a['name']))],
                    onChanged: (v) => setState(() => _receiveAccount = v),
                    validator: (v) => v == null ? 'Chọn tài khoản' : null,
                  ),
              ],
              AssigneeField(value: _assigneeId, onChanged: (v) => setState(() => _assigneeId = v)),
              const InfoNote(
                'Lịch trả nợ hệ thống tạo là số dự kiến. Nếu ngân hàng có lịch chính thức khác, '
                'bạn có thể chỉnh từng kỳ hoặc nhập lại lịch.',
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _busy ? null : _save,
                child: const Padding(padding: EdgeInsets.all(12), child: Text('Tạo khoản vay')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
