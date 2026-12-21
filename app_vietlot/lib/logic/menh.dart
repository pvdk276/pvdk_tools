import '../core/lunar.dart';

/// Ngũ hành và chữ số theo Hà Đồ: Thủy 1-6, Hỏa 2-7, Mộc 3-8, Kim 4-9, Thổ 5-10 (đuôi 0).
enum Hanh {
  kim('Kim', {4, 9}),
  moc('Mộc', {3, 8}),
  thuy('Thủy', {1, 6}),
  hoa('Hỏa', {2, 7}),
  tho('Thổ', {5, 0});

  const Hanh(this.label, this.digits);
  final String label;

  /// Chữ số tận cùng hợp hành.
  final Set<int> digits;

  /// Hành sinh ra hành này (tương sinh: Thổ→Kim→Thủy→Mộc→Hỏa→Thổ).
  Hanh get mother => switch (this) {
    kim => tho,
    thuy => kim,
    moc => thuy,
    hoa => moc,
    tho => hoa,
  };

  static Hanh of(String napAmName) => Hanh.values.firstWhere(
    (h) => napAmName.endsWith(h.label),
    orElse: () => Hanh.tho,
  );
}

/// Chữ số may mắn của một người theo mệnh nạp âm của năm sinh âm lịch.
class LuckyDigits {
  LuckyDigits(int lunarBirthYear) : menh = Hanh.of(napAm(lunarBirthYear));

  final Hanh menh;
  Hanh get support => menh.mother;

  /// Đuôi số của bản mệnh (hợp nhất) và của hành tương sinh (hợp).
  Set<int> get primary => menh.digits;
  Set<int> get secondary => support.digits;

  bool isLucky(int n) => primary.contains(n % 10) || secondary.contains(n % 10);

  /// Trọng số khi lấy mẫu: bản mệnh 4, tương sinh 2.5, còn lại 1.
  double weight(int n) => primary.contains(n % 10)
      ? 4
      : secondary.contains(n % 10)
      ? 2.5
      : 1;

  String get explain =>
      'Mệnh ${menh.label}: số đuôi ${primary.join(', ')} (bản mệnh) và ${secondary.join(', ')} '
      '(${support.label} sinh ${menh.label})';
}
