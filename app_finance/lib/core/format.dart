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

final _number = NumberFormat('#,##0.######', 'vi_VN');

/// Số bất kỳ (có phần lẻ, tối đa 6 chữ số): 1.234,5
String number(dynamic v) => _number.format(toNum(v));

String numberInput(dynamic v) => v == null ? '' : number(v);

/// Ô nhập số có phần lẻ: chấm phân tách nghìn, phẩy thập phân (gõ "." ở cuối cũng thành ",").
class DecimalFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    var t = newValue.text;
    if (t.length == oldValue.text.length + 1 && t.endsWith('.')) t = '${t.substring(0, t.length - 1)},';
    t = t.replaceAll('.', '');
    final i = t.indexOf(',');
    final intDigits = (i < 0 ? t : t.substring(0, i)).replaceAll(RegExp(r'[^0-9]'), '');
    var dec = i < 0 ? null : t.substring(i + 1).replaceAll(RegExp(r'[^0-9]'), '');
    if (intDigits.isEmpty && dec == null) return const TextEditingValue(text: '');
    if (dec != null && dec.length > 6) dec = dec.substring(0, 6);
    final whole = intDigits.isEmpty ? '0' : _money.format(BigInt.parse(intDigits).toInt());
    final out = dec == null ? whole : '$whole,$dec';
    return TextEditingValue(
      text: out,
      selection: TextSelection.collapsed(offset: out.length),
    );
  }
}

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

const scheduleStatusLabels = {
  'unpaid': 'Chưa trả',
  'partial': 'Trả một phần',
  'paid': 'Đã trả',
  'locked': 'Đã trả trước khi theo dõi',
};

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

/// Số kỳ trả hàng tháng từ kỳ đầu [first] đến ngày đáo hạn [maturity] (tính cả hai đầu).
int periodsUntil(DateTime first, DateTime maturity) {
  final n = (maturity.year - first.year) * 12 + maturity.month - first.month + 1;
  return n < 1 ? 1 : n;
}

/// Ngày đáo hạn (kỳ cuối) khi trả [periods] kỳ hàng tháng bắt đầu từ [first].
DateTime maturityFrom(DateTime first, int periods) {
  final m = DateTime(first.year, first.month + periods - 1);
  final days = DateTime(m.year, m.month + 1, 0).day;
  return DateTime(m.year, m.month, first.day > days ? days : first.day);
}

/// Các trường tiền đã sửa trong form: chỉ gửi trường thay đổi (ô trống = null).
/// Dùng cho "Còn lại" lũy kế: không gửi = giữ số chuyển từ tháng trước.
Map<String, dynamic> changedMoney(Map<String, (dynamic, String)> fields) => {
  for (final e in fields.entries)
    if (e.value.$2.trim() != moneyInput(e.value.$1)) e.key: parseMoney(e.value.$2),
};
