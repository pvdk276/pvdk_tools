import 'dart:math' as math;

import 'package:geolocator/geolocator.dart';

import 'location.dart';
import 'settings.dart';
import 'sync.dart';

/// Ghi chú về một đoạn đường (ổ gà, đường hẹp, hay ngập...), gắn với vị trí lúc ghi.
class RoadNote {
  const RoadNote({
    required this.id,
    required this.text,
    required this.lat,
    required this.lng,
    this.street,
    this.heading,
    required this.createdAt,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? createdAt;

  factory RoadNote.fromJson(Map<String, dynamic> j) => RoadNote(
    id: '${j['id']}',
    text: '${j['text'] ?? ''}',
    lat: (j['lat'] as num).toDouble(),
    lng: (j['lng'] as num).toDouble(),
    street: j['street'] as String?,
    heading: (j['heading'] as num?)?.toDouble(),
    createdAt: DateTime.tryParse('${j['created_at']}')?.toLocal() ?? DateTime.now(),
    updatedAt: DateTime.tryParse('${j['updated_at']}')?.toUtc(),
  );

  final String id;
  final String text;
  final double lat;
  final double lng;
  final String? street;

  /// Hướng xe lúc ghi (độ) — chỉ nhắc khi đi cùng chiều; null = nhắc mọi chiều.
  final double? heading;
  final DateTime createdAt;

  /// Lần sửa cuối (UTC) — bản mới hơn thắng khi đồng bộ.
  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'text': text,
    'lat': lat,
    'lng': lng,
    'street': street,
    'heading': heading,
    'created_at': createdAt.toUtc().toIso8601String(),
    'uid': id,
    'updated_at': updatedAt.toUtc().toIso8601String(),
  };
}

/// Ghi chú đang ở phía trước xe và khoảng cách (m).
typedef NoteAhead = ({RoadNote note, int distance});

/// Ghi chú đường: lưu trên máy (dùng được khi mất mạng; Android Auto đọc khóa "flutter.road_notes" trong
/// NotesStore.kt) và đồng bộ lên tài khoản khi đã đăng nhập.
class Notes extends SyncedList<RoadNote> {
  Notes._();

  static final instance = Notes._();

  /// Nhắc khi còn cách ≤ bao nhiêu mét (Cài đặt, mặc định 200 m).
  static double get alertDistance => AppSettings.instance.noteDistance.toDouble();

  @override
  String get prefsKey => 'road_notes';

  @override
  String uidOf(RoadNote x) => x.id;

  @override
  DateTime updatedOf(RoadNote x) => x.updatedAt;

  @override
  Map<String, dynamic> encode(RoadNote x) => x.toJson();

  @override
  RoadNote decode(Map<String, dynamic> j) => RoadNote.fromJson(j);

  @override
  void sortEntries() => entries.sort((a, b) => b.createdAt.compareTo(a.createdAt));

  List<RoadNote> get items => List.unmodifiable(entries);

  /// Ghi chú tại vị trí hiện tại.
  Future<RoadNote> addHere(String text, {String? street}) async {
    await load();
    final pos = LocationService.last ?? await LocationService.current();
    final note = RoadNote(
      id: newUid(),
      text: text.trim(),
      lat: pos.latitude,
      lng: pos.longitude,
      street: street,
      // Hướng chỉ tin được khi xe đang chạy.
      heading: pos.speed > 2 && pos.heading >= 0 ? pos.heading : null,
      createdAt: DateTime.now(),
      updatedAt: syncNow(),
    );
    await put(note);
    return note;
  }

  /// Ghi chú tại điểm chọn trên bản đồ: không biết chiều đi → nhắc mọi chiều.
  Future<RoadNote> addAt(String text, {required double lat, required double lng, String? street}) async {
    await load();
    final note = RoadNote(
      id: newUid(),
      text: text.trim(),
      lat: lat,
      lng: lng,
      street: street,
      createdAt: DateTime.now(),
      updatedAt: syncNow(),
    );
    await put(note);
    return note;
  }

  Future<void> remove(RoadNote n) => delete(n.id);

  /// Hoàn tác xóa: đưa ghi chú trở lại (bản mới hơn lệnh xóa nên thắng khi đồng bộ).
  Future<void> restore(RoadNote n) async {
    await put(
      RoadNote(
        id: n.id,
        text: n.text,
        lat: n.lat,
        lng: n.lng,
        street: n.street,
        heading: n.heading,
        createdAt: n.createdAt,
        updatedAt: syncNow(),
      ),
    );
    sortEntries();
    await save();
  }

  /// Xóa toàn bộ ghi chú.
  Future<void> removeAll() async {
    for (final n in List.of(entries)) {
      forget(n.id);
    }
    await save();
    SyncService.instance.schedule();
  }

  /// Sửa nội dung và (tùy chọn) vị trí ghi chú — vị trí chọn lại trên bản đồ. [street] chỉ ghi đè khi [newStreet]
  /// (đã tra tên đường tại vị trí mới; null = đường chưa có tên).
  Future<void> edit(RoadNote n, String text, {double? lat, double? lng, bool newStreet = false, String? street}) async {
    if (text.trim().isEmpty) return;
    await put(
      RoadNote(
        id: n.id,
        text: text.trim(),
        lat: lat ?? n.lat,
        lng: lng ?? n.lng,
        street: newStreet ? street : n.street,
        heading: n.heading,
        createdAt: n.createdAt,
        updatedAt: syncNow(),
      ),
    );
  }

  /// Ghi chú gần nhất phía trước (≤ [alertDistance]): cùng chiều lúc ghi (nếu biết) và nằm trong ±60° hướng đi.
  /// Rất gần (< 40 m) thì nhắc luôn. Xe đứng yên (không có hướng) thì chỉ xét khoảng cách.
  NoteAhead? ahead(Position p) {
    final heading = p.speed > 2 && p.heading >= 0 ? p.heading : null;
    NoteAhead? best;
    for (final n in entries) {
      final d = Geolocator.distanceBetween(p.latitude, p.longitude, n.lat, n.lng);
      if (d > alertDistance) continue;
      if (heading != null && d >= 40) {
        if (n.heading != null && _diff(heading, n.heading!) > 75) continue;
        if (_diff(heading, Geolocator.bearingBetween(p.latitude, p.longitude, n.lat, n.lng)) > 60) continue;
      }
      if (best == null || d < best.distance) best = (note: n, distance: d.round());
    }
    return best;
  }

  static double _diff(double a, double b) {
    final d = ((a - b) % 360 + 360) % 360;
    return math.min(d, 360 - d);
  }

  /// Nhận lệnh ghi chú trong câu nói / gõ: "note / ghi chú giúp tôi đoạn đường này hay có ổ gà" → "Hay có ổ gà".
  /// Trả null nếu không phải lệnh ghi chú; trả '' nếu là lệnh nhưng chưa có nội dung.
  static String? parseCommand(String input) {
    var rest = input.trim();
    final m = _command.firstMatch(rest);
    if (m == null) return null;
    rest = rest.substring(m.end).trim();
    // "note / ghi chú giúp tôi ..." — có thể có hai từ lệnh liền nhau.
    final again = _command.firstMatch(rest);
    if (again != null) rest = rest.substring(again.end).trim();
    rest = rest.replaceFirst(_place, '').trim();
    rest = rest.replaceFirst(RegExp(r'^(là|la|rằng|rang)\s+', caseSensitive: false), '').trim();
    rest = rest.replaceAll(RegExp(r'[.!]+$'), '').trim();
    if (rest.isEmpty) return '';
    return rest[0].toUpperCase() + rest.substring(1);
  }

  // Có dấu và không dấu (gõ nhanh / bàn phím không dấu).
  static final _command = RegExp(
    r'^(note|ghi\s*chú|ghi\s*chu|ghi\s*lại|ghi\s*lai|đánh\s*dấu|danh\s*dau|lưu\s*ý|luu\s*y)\s*[:/,\-]?\s*'
    r'((giúp|giup|giùm|gium|hộ|dùm|dum)(\s*(tôi|toi|mình|minh|em|anh))?\s*|(cho\s*(tôi|toi|mình|minh))\s*|(lại|lai)\s+)?'
    r'[:,\-]?\s*',
    caseSensitive: false,
    unicode: true,
  );

  static final _place = RegExp(
    r'^(ở\s*)?(đoạn\s*đường\s*này|doan\s*duong\s*nay|đường\s*này|duong\s*nay|đoạn\s*này|doan\s*nay|chỗ\s*này|cho\s*nay|'
    r'ở\s*đây|o\s*day|tại\s*đây|tai\s*day|khúc\s*này|khuc\s*nay)\s*[:,\-]?',
    caseSensitive: false,
    unicode: true,
  );
}
