import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

final _money = NumberFormat.decimalPattern('vi_VN');
final _date = DateFormat('dd/MM/yyyy');

double toNum(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? 0;
}

/// 1.250.000 ₫
String money(dynamic v, {bool symbol = true}) {
  final s = _money.format(toNum(v).round());
  return symbol ? '$s ₫' : s;
}

/// Rút gọn: 1,2 tr / 3,5 tỷ
String moneyShort(dynamic v) {
  final n = toNum(v);
  final a = n.abs();
  if (a >= 1e9) return '${(n / 1e9).toStringAsFixed(1).replaceAll('.', ',')} tỷ';
  if (a >= 1e6) return '${(n / 1e6).toStringAsFixed(1).replaceAll('.', ',')} tr';
  if (a >= 1e3) return '${(n / 1e3).toStringAsFixed(0)} k';
  return n.toStringAsFixed(0);
}

String dateVn(dynamic v) {
  if (v == null) return '';
  final d = v is DateTime ? v : DateTime.tryParse(v.toString());
  return d == null ? v.toString() : _date.format(d);
}

String dateIso(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

/// Bỏ dấu chấm phân tách nghìn khi đọc ô nhập tiền.
double? parseMoney(String s) {
  final clean = s.replaceAll('.', '').replaceAll(' ', '').replaceAll(',', '.');
  if (clean.isEmpty) return null;
  return double.tryParse(clean);
}

/// Tự chèn dấu chấm phân tách hàng nghìn khi nhập tiền.
class ThousandsFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return const TextEditingValue(text: '');
    final formatted = _money.format(int.parse(digits));
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

String moneyInput(dynamic v) => v == null ? '' : _money.format(toNum(v).round());

const paymentMethodLabels = {
  'cash': 'Tiền mặt',
  'bank': 'Ngân hàng',
  'ewallet': 'Ví điện tử',
  'credit_card': 'Thẻ tín dụng',
  'other': 'Khác',
};

const accountTypeLabels = {'cash': 'Tiền mặt', 'bank': 'Ngân hàng', 'ewallet': 'Ví điện tử'};

const assetTypeLabels = {
  'term_deposit': 'Tiền gửi có kỳ hạn',
  'gold': 'Vàng',
  'foreign_currency': 'Ngoại tệ',
  'stock': 'Cổ phiếu',
  'real_estate': 'Bất động sản',
  'other': 'Khác',
};

const statementStatusLabels = {
  'closed': 'Đã chốt',
  'partial': 'Thanh toán một phần',
  'paid': 'Đã thanh toán',
  'overdue': 'Quá hạn',
};

const scheduleStatusLabels = {'unpaid': 'Chưa trả', 'partial': 'Trả một phần', 'paid': 'Đã trả', 'locked': 'Đã khóa'};

/// Phương thức trả gốc.
const loanMethodLabels = {
  'equal_principal': 'Gốc đều hàng tháng',
  'annuity': 'Gốc + lãi đều hàng tháng (annuity)',
  'custom': 'Lịch tùy chỉnh',
};

/// Phương pháp tính lãi.
const interestMethodLabels = {'reducing_balance': 'Dư nợ giảm dần', 'flat': 'Dư nợ ban đầu (lãi phẳng)'};

String monthVn(dynamic v) {
  final d = v is DateTime ? v : DateTime.tryParse(v.toString());
  return d == null ? '' : '${d.month.toString().padLeft(2, '0')}/${d.year}';
}

const loanStatusLabels = {'active': 'Đang vay', 'settled': 'Đã tất toán', 'paused': 'Tạm ngừng', 'closed': 'Đã đóng'};

const txStatusLabels = {'draft': 'Nháp', 'confirmed': 'Đã xác nhận', 'cancelled': 'Đã hủy'};
