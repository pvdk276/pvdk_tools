import 'games.dart';

/// Kết quả một kỳ quay.
class Draw {
  const Draw({required this.id, required this.date, required this.main, this.special});

  final int id;
  final DateTime date;

  /// Các số chính, đã sắp xếp tăng dần.
  final List<int> main;
  final int? special;

  String get key => main.join('-');

  /// Dòng JSON: {"date":"2026-12-20","id":"01604","result":[8,13,16,33,36,43]}
  /// Với Power 6/55 và Lotto 5/35, phần tử cuối của result là số đặc biệt.
  static Draw? tryParse(Map<String, dynamic> j, Game g) {
    final r = j['result'];
    if (r is! List) return null;
    final nums = r.whereType<num>().map((e) => e.toInt()).toList();
    final need = g.mainCount + (g.hasSpecial ? 1 : 0);
    if (nums.length < need) return null;
    final main = nums.sublist(0, g.mainCount)..sort();
    if (main.any((n) => n < 1 || n > g.maxNumber)) return null;
    final id = int.tryParse('${j['id']}'.replaceAll(RegExp(r'\D'), ''));
    final date = DateTime.tryParse('${j['date']}');
    if (id == null || date == null) return null;
    return Draw(id: id, date: date, main: main, special: g.hasSpecial ? nums[g.mainCount] : null);
  }
}
