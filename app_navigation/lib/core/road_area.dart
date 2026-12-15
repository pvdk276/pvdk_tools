import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:geolocator/geolocator.dart';
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'models.dart';
import 'settings.dart';

class _Way {
  _Way(this.g, this.street, this.ref, this.fwd, this.bwd);

  factory _Way.fromJson(Map j) => _Way(
    [for (final p in j['g'] as List) (((p as List)[0] as num).toDouble(), (p[1] as num).toDouble())],
    j['street'] as String?,
    j['ref'] as String?,
    j['fwd'] as Map?,
    j['bwd'] as Map?,
  );

  final List<(double, double)> g;
  final String? street;
  final String? ref;

  /// Thông tin theo chiều vẽ đường / ngược chiều (null = đường một chiều không đi được chiều đó).
  final Map? fwd;
  final Map? bwd;
}

class _Tile {
  _Tile(this.ways, this.cameras);

  final List<_Way> ways;

  /// (lat, lng, giới hạn km/h)
  final List<(double, double, int?)> cameras;
}

/// Tải trước dữ liệu đường chính (tên, biển tốc độ, dừng đỗ, biển khác, camera) theo ô ~2,2 km quanh xe và ô phía
/// trước theo hướng đi, để khi mất mạng (hầm, đèo, vùng sóng yếu) vẫn tự tra được thông tin đoạn đường trên máy.
///
/// Ô đã tải lưu vào bộ nhớ máy (road_tiles, làm mới sau 7 ngày, tối đa 300 ô): đi lại tuyến quen thì không cần
/// tải lại. Vùng bản đồ tải về từ màn "Vùng đã lưu" nằm riêng ở road_saved: không hết hạn, không bị dọn bớt.
/// Có bản trên đĩa (kể cả bản cũ) thì dùng ngay, làm mới qua mạng sau — tra đường không phải chờ mạng.
class RoadArea {
  RoadArea._();

  static final instance = RoadArea._();

  /// Cùng kích thước ô với RoadInfoService::TILE trên máy chủ.
  static const _tile = 0.02;

  /// Đủ cho các ô phía trước (tới 20 km) + vài ô vừa đi qua.
  static const _maxMemory = 32;
  static const _maxDisk = 300;
  static const _diskAge = Duration(days: 7);
  static const _savedAge = Duration(days: 30);

  final _tiles = <String, _Tile>{}; // Giữ thứ tự chèn: bỏ ô cũ nhất khi đầy.
  final _loading = <String>{};
  final _failedAt = <String, DateTime>{};
  Directory? _dir;
  Directory? _savedDir;

  static String _id(double lat, double lng) => '${(lat / _tile).floor()}_${(lng / _tile).floor()}';

  bool has(double lat, double lng) => _tiles.containsKey(_id(lat, lng));

  /// Vừa có mạng lại: cho tải lại ngay các ô vừa lỗi.
  void retryFailed() => _failedAt.clear();

  /// Gọi mỗi khi có vị trí mới (rẻ: chỉ tải ô chưa có). Tải ô hiện tại và các ô xe sắp đi vào.
  void prefetch(Position p) {
    if (!AppSettings.instance.offlineRoads) return;
    _ensure(p.latitude, p.longitude);
    final moving = p.speed > 2 && p.heading >= 0;
    if (!moving) return;
    // Lấy mẫu mỗi ~1,5 km (ô rộng ~2,2 km) tới khoảng cách đặt trong Cài đặt, theo hướng đi.
    final maxKm = AppSettings.instance.prefetchKm.toDouble();
    for (var km = 1.0; km <= maxKm; km += 1.5) {
      final (lat, lng) = _offset(p.latitude, p.longitude, p.heading, km * 1000);
      _ensure(lat, lng);
    }
  }

  /// Tải ngay các ô trong bán kính [radiusKm] quanh (lat, lng) — vd trước khi vào vùng sóng yếu.
  /// Gọi [onProgress] (đã xong, tổng); trả số ô tải được.
  Future<int> downloadAround(double lat, double lng, double radiusKm, void Function(int done, int total) onProgress) async {
    final step = _tile;
    final dLat = radiusKm * 1000 / 110540;
    final dLng = radiusKm * 1000 / (111320 * math.cos(lat * math.pi / 180));
    final points = <String, (double, double)>{};
    for (var y = lat - dLat; y <= lat + dLat + step; y += step) {
      for (var x = lng - dLng; x <= lng + dLng + step; x += step) {
        final cy = y.clamp(lat - dLat, lat + dLat), cx = x.clamp(lng - dLng, lng + dLng);
        points[_id(cy, cx)] = (cy, cx);
      }
    }
    var done = 0, ok = 0;
    onProgress(0, points.length);
    // Lần lượt từng ô: không dồn máy chủ dữ liệu đường.
    for (final MapEntry(key: id, value: (y, x)) in points.entries) {
      if (!_tiles.containsKey(id)) {
        _failedAt.remove(id);
        await _load(id, y, x);
      }
      if (_tiles.containsKey(id) || await _file(id).exists()) ok++;
      onProgress(++done, points.length);
    }
    return ok;
  }

  Future<Directory> _directory() async {
    final base = (await getApplicationSupportDirectory()).path;
    _savedDir ??= Directory('$base/road_saved');
    return _dir ??= Directory('$base/road_tiles');
  }

  File _file(String id) => File('${_dir!.path}/$id.json');
  File _savedFile(String id) => File('${_savedDir!.path}/$id.json');

  /// (số ô, dung lượng byte) đã lưu trên máy (cả ô tải khi lái và vùng đã tải về).
  Future<(int, int)> diskUsage() async {
    await _directory();
    var count = 0, bytes = 0;
    for (final dir in [_dir!, _savedDir!]) {
      if (!await dir.exists()) continue;
      await for (final f in dir.list()) {
        if (f is File) {
          count++;
          bytes += await f.length();
        }
      }
    }
    return (count, bytes);
  }

  Future<void> clear() async {
    _tiles.clear();
    _failedAt.clear();
    await _directory();
    for (final dir in [_dir!, _savedDir!]) {
      if (await dir.exists()) await dir.delete(recursive: true);
    }
  }

  /// Tải về máy toàn bộ dữ liệu đường máy chủ đã lưu cho [region] (từng trang 20 ô). Trả số ô đã lưu.
  Future<int> downloadRegion(RoadRegion region, void Function(int done, int total) onProgress) async {
    await _directory();
    await _savedDir!.create(recursive: true);
    int? offset = 0;
    var done = 0;
    while (offset != null) {
      final page = await NavApi.instance.regionTiles(region.id, offset);
      final total = (page['total'] as num?)?.toInt() ?? 0;
      for (final t in page['tiles'] as List? ?? const []) {
        final tile = Map<String, dynamic>.from(t as Map);
        final id = '${tile['tile']}'.replaceAll(':', '_');
        await _savedFile(id).writeAsString(jsonEncode(tile));
        // Ô đang dùng trong bộ nhớ: thay bằng bản mới.
        if (_tiles.containsKey(id)) _put(id, _parse(tile));
        _failedAt.remove(id);
        done++;
      }
      onProgress(done, total);
      offset = (page['next'] as num?)?.toInt();
    }
    return done;
  }

  void _ensure(double lat, double lng) {
    final id = _id(lat, lng);
    if (_tiles.containsKey(id) || _loading.contains(id)) return;
    final failed = _failedAt[id];
    if (failed != null && DateTime.now().difference(failed) < const Duration(minutes: 1)) return;
    _loading.add(id);
    _load(id, lat, lng).whenComplete(() => _loading.remove(id));
  }

  Future<void> _load(String id, double lat, double lng) async {
    try {
      final dir = await _directory();
      final cached = await _read(_file(id));
      final saved = await _read(_savedFile(id));
      // Bản mới nhất trên đĩa dùng ngay; còn mới thì không cần gọi mạng.
      final disk = [cached, saved].whereType<(Map<String, dynamic>, Duration)>().fold<(Map<String, dynamic>, Duration)?>(
        null,
        (a, b) => a == null || b.$2 < a.$2 ? b : a,
      );
      if (disk != null) _put(id, _parse(disk.$1));
      final fresh = (cached != null && cached.$2 < _diskAge) || (saved != null && saved.$2 < _savedAge);
      if (fresh) return;
      // Mất mạng mà đã có bản cũ: không gọi (tránh chờ timeout), lần sau có mạng sẽ làm mới.
      if (disk != null && !NavApi.instance.online.value) return;
      final data = await NavApi.instance.roadArea(lat, lng);
      if (data['source'] != 'osm') throw ApiException('Máy chủ dữ liệu đường đang lỗi');
      await dir.create(recursive: true);
      await _file(id).writeAsString(jsonEncode(data));
      _trimDisk(dir);
      _put(id, _parse(data));
    } catch (_) {
      if (!_tiles.containsKey(id)) _failedAt[id] = DateTime.now();
    }
  }

  /// (nội dung, tuổi) của file ô; null nếu chưa có / hỏng.
  static Future<(Map<String, dynamic>, Duration)?> _read(File f) async {
    try {
      if (!await f.exists()) return null;
      final age = DateTime.now().difference(await f.lastModified());
      return (Map<String, dynamic>.from(jsonDecode(await f.readAsString()) as Map), age);
    } catch (_) {
      return null;
    }
  }

  static _Tile _parse(Map<String, dynamic> data) => _Tile(
    [for (final w in data['ways'] as List? ?? const []) _Way.fromJson(w as Map)],
    [
      for (final c in data['cameras'] as List? ?? const [])
        (((c as List)[0] as num).toDouble(), (c[1] as num).toDouble(), (c[2] as num?)?.toInt()),
    ],
  );

  void _put(String id, _Tile t) {
    _tiles.remove(id);
    _tiles[id] = t;
    while (_tiles.length > _maxMemory) {
      _tiles.remove(_tiles.keys.first);
    }
  }

  Future<void> _trimDisk(Directory dir) async {
    try {
      final files = await dir.list().where((e) => e is File).cast<File>().toList();
      if (files.length <= _maxDisk) return;
      final stats = {for (final f in files) f: await f.lastModified()};
      files.sort((a, b) => stats[a]!.compareTo(stats[b]!));
      for (final f in files.take(files.length - _maxDisk)) {
        await f.delete();
      }
    } catch (_) {}
  }

  /// Tra thông tin đoạn đường từ dữ liệu đã tải trước. null = chưa tải ô này;
  /// RoadInfo không có tên đường = không khớp đường chính nào (có thể đang ở đường nhỏ).
  RoadInfo? match(double lat, double lng, double? heading) {
    final tile = _tiles[_id(lat, lng)];
    if (tile == null) return null;
    _Way? best;
    var bestForward = true;
    var bestScore = double.infinity;
    var bestDist = double.infinity;
    for (final w in tile.ways) {
      for (var i = 0; i < w.g.length - 1; i++) {
        final (d, bearing) = _segment(lat, lng, w.g[i], w.g[i + 1]);
        var score = d;
        var forward = true;
        if (heading != null) {
          final diff = ((heading - bearing + 540) % 360 - 180).abs();
          forward = diff <= 90;
          score += math.min(diff, 180 - diff) / 90 * 25;
        }
        if (score < bestScore) {
          bestScore = score;
          best = w;
          bestForward = forward;
          bestDist = d;
        }
      }
    }
    if (best == null || bestDist > 35) return const RoadInfo(source: 'offline');
    final dir = Map<String, dynamic>.from((bestForward ? best.fwd : best.bwd) ?? best.fwd ?? best.bwd ?? const {});
    return RoadInfo.fromJson({
      ...dir,
      'street': best.street,
      'ref': best.ref,
      'signs': [...(dir['signs'] as List? ?? const []), ..._cameraAhead(tile, lat, lng, heading)],
      'source': 'offline',
    });
  }

  /// Đường chính gần điểm (lat, lng) nhất (≤ 35 m): tên + hướng vẽ đường (độ, 0 = Bắc) tại đó — để chọn chiều đi / về
  /// khi đặt biển trên bản đồ. Tải ô nếu chưa có (chờ tối đa vài giây); null nếu không có đường / không tải được.
  Future<({String? street, double bearing})?> roadAt(double lat, double lng) async {
    final id = _id(lat, lng);
    if (!_tiles.containsKey(id)) {
      _ensure(lat, lng);
      for (var i = 0; i < 40 && !_tiles.containsKey(id) && _loading.contains(id); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    final tile = _tiles[id];
    if (tile == null) return null;
    _Way? best;
    var bestDist = double.infinity, bestBearing = 0.0;
    for (final w in tile.ways) {
      for (var i = 0; i < w.g.length - 1; i++) {
        final (d, bearing) = _segment(lat, lng, w.g[i], w.g[i + 1]);
        if (d < bestDist) {
          bestDist = d;
          best = w;
          bestBearing = bearing;
        }
      }
    }
    if (best == null || bestDist > 35) return null;
    return (street: best.street, bearing: bestBearing);
  }

  /// Camera tốc độ phía trước (±40°, ≤ 600 m) — cùng quy tắc với máy chủ.
  List<Map<String, dynamic>> _cameraAhead(_Tile tile, double lat, double lng, double? heading) {
    if (heading == null) return const [];
    (double, int?)? best;
    for (final (clat, clng, limit) in tile.cameras) {
      final d = Geolocator.distanceBetween(lat, lng, clat, clng);
      if (d < 15 || d > 600) continue;
      final b = (Geolocator.bearingBetween(lat, lng, clat, clng) + 360) % 360;
      final diff = ((heading - b + 540) % 360 - 180).abs();
      if (diff <= 40 && (best == null || d < best.$1)) best = (d, limit);
    }
    if (best == null) return const [];
    final value = '${(best.$1 / 50).round() * 50} m';
    return [
      {
        'code': 'speed_camera',
        'value': value,
        'label': 'Camera tốc độ phía trước $value${best.$2 != null ? ' (giới hạn ${best.$2} km/h)' : ''}',
      },
    ];
  }

  /// (khoảng cách tới đoạn AB (m), hướng AB (độ)) — chiếu phẳng cục bộ như RoadInfoService::segment.
  static (double, double) _segment(double lat, double lng, (double, double) a, (double, double) b) {
    final k = math.cos(lat * math.pi / 180);
    final ax = (a.$2 - lng) * 111320 * k, ay = (a.$1 - lat) * 110540;
    final bx = (b.$2 - lng) * 111320 * k, by = (b.$1 - lat) * 110540;
    final dx = bx - ax, dy = by - ay;
    final len2 = dx * dx + dy * dy;
    final t = len2 > 0 ? (-(ax * dx + ay * dy) / len2).clamp(0.0, 1.0) : 0.0;
    final px = ax + t * dx, py = ay + t * dy;
    final bearing = (math.atan2(dx, dy) * 180 / math.pi + 360) % 360;
    return (math.sqrt(px * px + py * py), bearing);
  }

  /// Điểm cách (lat, lng) [meters] theo hướng [heading].
  static (double, double) _offset(double lat, double lng, double heading, double meters) {
    final h = heading * math.pi / 180;
    return (lat + meters * math.cos(h) / 110540, lng + meters * math.sin(h) / (111320 * math.cos(lat * math.pi / 180)));
  }
}
