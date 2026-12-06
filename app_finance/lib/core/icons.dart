import 'package:flutter/material.dart';

const _palette = [
  Color(0xFF0D9488),
  Color(0xFF3B82F6),
  Color(0xFFF59E0B),
  Color(0xFFEF4444),
  Color(0xFF8B5CF6),
  Color(0xFFEC4899),
  Color(0xFF10B981),
  Color(0xFF6366F1),
  Color(0xFFF97316),
  Color(0xFF0EA5E9),
];

/// Màu ổn định theo tên (cùng tên → cùng màu).
Color colorFor(String? key) {
  final k = key ?? '';
  var h = 0;
  for (final c in k.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return _palette[h % _palette.length];
}

/// Thứ tự quan trọng: quy tắc cụ thể đứng trước.
const _categoryRules = <(String, IconData)>[
  ('chuyển tiền', Icons.swap_horiz_rounded),
  ('xăng', Icons.local_gas_station_rounded),
  ('ăn uống', Icons.restaurant_rounded),
  ('ăn', Icons.restaurant_rounded),
  ('cà phê', Icons.local_cafe_rounded),
  ('điện', Icons.bolt_rounded),
  ('nước', Icons.water_drop_rounded),
  ('internet', Icons.wifi_rounded),
  ('học', Icons.school_rounded),
  ('nhà', Icons.home_rounded),
  ('vay', Icons.account_balance_rounded),
  ('xe', Icons.directions_car_rounded),
  ('bảo hiểm', Icons.health_and_safety_rounded),
  ('y tế', Icons.medical_services_rounded),
  ('giải trí', Icons.movie_rounded),
  ('mua sắm', Icons.shopping_bag_rounded),
  ('lãi tiền gửi', Icons.savings_rounded),
  ('đầu tư', Icons.trending_up_rounded),
  ('phí', Icons.percent_rounded),
  ('lương', Icons.work_rounded),
  ('freelance', Icons.laptop_mac_rounded),
  ('kinh doanh', Icons.storefront_rounded),
  ('chi tiêu', Icons.payments_rounded),
  ('du lịch', Icons.flight_rounded),
  ('con cái', Icons.child_care_rounded),
  ('quà', Icons.card_giftcard_rounded),
  ('thú cưng', Icons.pets_rounded),
  ('khác', Icons.more_horiz_rounded),
];

IconData categoryIcon(String? name, {String? type}) {
  final n = (name ?? '').toLowerCase();
  for (final (k, icon) in _categoryRules) {
    if (n.contains(k)) return icon;
  }
  return type == 'income' ? Icons.attach_money_rounded : Icons.receipt_long_rounded;
}

/// Icon khoản vay theo tên (vay mua xe → ô tô, còn lại → nhà/ngân hàng).
IconData loanIcon(String? name) {
  final n = (name ?? '').toLowerCase();
  if (n.contains('xe')) return Icons.directions_car_rounded;
  if (n.contains('nhà') || n.contains('căn hộ') || n.contains('đất')) return Icons.house_rounded;
  if (n.contains('học')) return Icons.school_rounded;
  return Icons.account_balance_rounded;
}

const paymentMethodIcons = {
  'cash': Icons.payments_rounded,
  'bank': Icons.account_balance_rounded,
  'ewallet': Icons.account_balance_wallet_rounded,
  'credit_card': Icons.credit_card_rounded,
  'other': Icons.more_horiz_rounded,
};

const accountTypeIcons = {
  'cash': Icons.payments_rounded,
  'bank': Icons.account_balance_rounded,
  'ewallet': Icons.account_balance_wallet_rounded,
};

const assetTypeIcons = {
  'term_deposit': Icons.savings_rounded,
  'gold': Icons.diamond_rounded,
  'foreign_currency': Icons.currency_exchange_rounded,
  'stock': Icons.candlestick_chart_rounded,
  'real_estate': Icons.apartment_rounded,
  'other': Icons.category_rounded,
};

const kindIcons = {
  'expense': Icons.north_east_rounded,
  'income': Icons.south_west_rounded,
  'transfer': Icons.swap_horiz_rounded,
};
