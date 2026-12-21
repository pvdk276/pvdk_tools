import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'draw.dart';
import 'games.dart';

class DrawData {
  const DrawData(this.draws, this.fetchedAt, {this.fromCache = false});

  /// Các kỳ quay, sắp xếp theo mã kỳ tăng dần (cũ → mới).
  final List<Draw> draws;
  final DateTime fetchedAt;
  final bool fromCache;
}

/// Tải kết quả từ kho dữ liệu mở và lưu đệm cục bộ để dùng khi offline.
class DrawRepository {
  static const _ttl = Duration(minutes: 30);

  String _rawKey(Game g) => 'raw_${g.file}';
  String _timeKey(Game g) => 'time_${g.file}';

  Future<DrawData?> cached(Game g) async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_rawKey(g));
    final t = p.getInt(_timeKey(g));
    if (raw == null || t == null) return null;
    final draws = _parse(raw, g);
    if (draws.isEmpty) return null;
    return DrawData(draws, DateTime.fromMillisecondsSinceEpoch(t), fromCache: true);
  }

  /// Trả về dữ liệu đệm nếu còn mới, nếu không thì tải lại (lỗi mạng → dùng đệm cũ).
  Future<DrawData> load(Game g, {bool force = false}) async {
    final cache = await cached(g);
    if (!force && cache != null && DateTime.now().difference(cache.fetchedAt) < _ttl) return cache;
    try {
      final res = await http.get(Uri.parse(g.dataUrl)).timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final raw = utf8.decode(res.bodyBytes);
      final draws = _parse(raw, g);
      if (draws.isEmpty) throw Exception('Dữ liệu trống');
      final now = DateTime.now();
      final p = await SharedPreferences.getInstance();
      await p.setString(_rawKey(g), raw);
      await p.setInt(_timeKey(g), now.millisecondsSinceEpoch);
      return DrawData(draws, now);
    } catch (e) {
      if (cache != null) return cache;
      rethrow;
    }
  }

  List<Draw> _parse(String raw, Game g) {
    final byId = <int, Draw>{};
    for (final line in const LineSplitter().convert(raw)) {
      if (line.trim().isEmpty) continue;
      try {
        final d = Draw.tryParse(jsonDecode(line) as Map<String, dynamic>, g);
        if (d != null) byId[d.id] = d;
      } catch (_) {
        // Bỏ qua dòng lỗi.
      }
    }
    return byId.values.toList()..sort((a, b) => a.id.compareTo(b.id));
  }
}
