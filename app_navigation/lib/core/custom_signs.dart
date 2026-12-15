import 'dart:math' as math;

import 'package:geolocator/geolocator.dart';

import 'keywords.dart';
import 'models.dart';
import 'sync.dart';

/// Kiểu giá trị của một loại biển: speed (km/h, bắt buộc), measure (t / m, bắt buộc), time (khung giờ, tùy chọn),
/// limit (giới hạn km/h, tùy chọn), lanes (hướng đi / loại xe từng làn, bắt buộc), none.
/// [type]: phân loại biển — [signTypeRegulatory] (1) hoặc [signTypeGuidance] (2).
typedef SignType = ({String code, String label, String kind, String? unit, int type});

/// Loại 1: biển báo (cấm, hiệu lệnh, tốc độ, dừng đỗ, camera...).
const signTypeRegulatory = 1;

/// Loại 2: biển chỉ dẫn làn đường (hướng đi, loại xe trên từng làn).
const signTypeGuidance = 2;

/// Tên các loại biển theo [SignType.type], theo thứ tự hiển thị.
const signTypeNames = {signTypeRegulatory: 'Biển báo', signTypeGuidance: 'Biển chỉ dẫn làn đường'};

/// Loại biển người dùng thêm / sửa được — cùng mã với máy chủ (RoadInfoService) và TrafficSign.
const List<SignType> signTypes = [
  (code: 'max_speed', label: 'Tốc độ tối đa', kind: 'speed', unit: 'km/h', type: signTypeRegulatory),
  (code: 'min_speed', label: 'Tốc độ tối thiểu', kind: 'speed', unit: 'km/h', type: signTypeRegulatory),
  (code: 'no_stopping', label: 'Cấm dừng và đỗ xe', kind: 'none', unit: null, type: signTypeRegulatory),
  (code: 'no_parking', label: 'Cấm đỗ xe', kind: 'none', unit: null, type: signTypeRegulatory),
  (code: 'allowed', label: 'Được đỗ xe', kind: 'none', unit: null, type: signTypeRegulatory),
  (code: 'speed_camera', label: 'Camera tốc độ', kind: 'limit', unit: 'km/h', type: signTypeRegulatory),
  (code: 'no_overtaking', label: 'Cấm vượt', kind: 'none', unit: null, type: signTypeRegulatory),
  (code: 'no_left_turn', label: 'Cấm rẽ trái', kind: 'time', unit: null, type: signTypeRegulatory),
  (code: 'no_right_turn', label: 'Cấm rẽ phải', kind: 'time', unit: null, type: signTypeRegulatory),
  (code: 'no_u_turn', label: 'Cấm quay đầu', kind: 'time', unit: null, type: signTypeRegulatory),
  (code: 'one_way', label: 'Đường một chiều', kind: 'none', unit: null, type: signTypeRegulatory),
  (code: 'no_cars', label: 'Cấm ô tô', kind: 'time', unit: null, type: signTypeRegulatory),
  (code: 'no_trucks', label: 'Cấm xe tải', kind: 'time', unit: null, type: signTypeRegulatory),
  (code: 'no_motorcycles', label: 'Cấm mô tô, xe máy', kind: 'time', unit: null, type: signTypeRegulatory),
  (code: 'no_motor_vehicles', label: 'Cấm xe cơ giới', kind: 'time', unit: null, type: signTypeRegulatory),
  (code: 'max_weight', label: 'Hạn chế tải trọng', kind: 'measure', unit: 't', type: signTypeRegulatory),
  (code: 'max_height', label: 'Hạn chế chiều cao', kind: 'measure', unit: 'm', type: signTypeRegulatory),
  (code: 'max_width', label: 'Hạn chế chiều rộng', kind: 'measure', unit: 'm', type: signTypeRegulatory),
  (code: 'toll', label: 'Đường thu phí', kind: 'none', unit: null, type: signTypeRegulatory),
  // Biển làn đường theo QCVN 41:2024/BGTVT.
  // R.411 hướng đi từng làn, R.415 loại xe từng làn, kèm tốc độ từng làn. Cùng mã "lanes" với biển chia làn của
  // OpenStreetMap (RoadInfoService::lanes) để biển của bạn thay được biển OSM.
  (code: 'lanes', label: 'Hướng đi, loại xe, tốc độ trên từng làn', kind: 'lanes', unit: null, type: signTypeGuidance),
  // R.412a–h: làn đường dành riêng cho từng loại xe (value = mã trong [reservedLaneVehicles]).
  (code: 'reserved_lane', label: 'Làn đường dành riêng', kind: 'vehicle', unit: null, type: signTypeGuidance),
  // R.412i–p: hết làn đường dành riêng.
  (code: 'reserved_lane_end', label: 'Hết làn đường dành riêng', kind: 'vehicle', unit: null, type: signTypeGuidance),
];

/// Loại xe của biển làn đường dành riêng: mã (value), tên, số hiệu biển bắt đầu / hết làn (QCVN 41:2024/BGTVT).
typedef ReservedLaneVehicle = ({String code, String label, String start, String end});

const List<ReservedLaneVehicle> reservedLaneVehicles = [
  (code: 'coach', label: 'ô tô khách', start: 'R.412a', end: 'R.412i'),
  (code: 'car', label: 'ô tô con', start: 'R.412b', end: 'R.412j'),
  (code: 'truck', label: 'ô tô tải', start: 'R.412c', end: 'R.412k'),
  (code: 'motorcycle', label: 'xe máy', start: 'R.412d', end: 'R.412l'),
  (code: 'bus', label: 'xe buýt', start: 'R.412e', end: 'R.412m'),
  (code: 'motorcar', label: 'ô tô', start: 'R.412f', end: 'R.412n'),
  (code: 'motorcycle_bicycle', label: 'xe máy và xe đạp', start: 'R.412g', end: 'R.412o'),
  (code: 'bicycle', label: 'xe đạp', start: 'R.412h', end: 'R.412p'),
];

ReservedLaneVehicle? reservedLaneVehicle(String? code) => reservedLaneVehicles.where((v) => v.code == code).firstOrNull;

/// "Làn đường dành riêng cho xe buýt (R.412e)" / "Hết làn đường dành riêng cho xe buýt (R.412m)".
String reservedLaneLabel(String code, String? vehicle) {
  final v = reservedLaneVehicle(vehicle);
  final end = code == 'reserved_lane_end';
  final base = end ? 'Hết làn đường dành riêng' : 'Làn đường dành riêng';
  return v == null ? base : '$base cho ${v.label} (${end ? v.end : v.start})';
}

SignType signType(String code) => signTypes.firstWhere(
  (t) => t.code == code,
  orElse: () => (code: code, label: code, kind: 'none', unit: null, type: signTypeRegulatory),
);

/// Các loại biển thuộc nhóm [type].
List<SignType> signTypesOf(int type) => [
  for (final t in signTypes)
    if (t.type == type) t,
];

/// Một làn của biển chỉ dẫn làn đường: hướng đi (L, SL, S, SR, R, U), tốc độ tối đa (km/h, null = không ghi)
/// và loại xe dành riêng (c, m, t, b).
typedef Lane = ({List<String> turns, int? speed, String vehicles});

/// Tốc độ chọn được cho từng làn.
const laneSpeeds = [30, 40, 50, 60, 70, 80, 90, 100, 110, 120];

/// Thứ tự hướng đi trong một làn (trái → phải, quay đầu cuối).
const laneTurns = ['L', 'SL', 'S', 'SR', 'R', 'U'];

const laneTurnLabels = {'L': 'rẽ trái', 'SL': 'chếch trái', 'S': 'đi thẳng', 'SR': 'chếch phải', 'R': 'rẽ phải', 'U': 'quay đầu'};

const laneVehicleLabels = {'c': 'ô tô', 'm': 'xe máy', 't': 'xe tải', 'b': 'xe buýt'};

/// Số làn tối đa của biển chỉ dẫn làn đường tự thêm.
const maxLanes = 6;

/// "L|S@80|S,R@60:m" → các làn. Cùng định dạng với RoadInfoService::lanes.
List<Lane> parseLanes(String? v) => [
  for (final lane in (v ?? '').split('|'))
    if (RegExp(r'^([A-Z,]*)(?:@(\d+))?(?::([a-z]+))?$').firstMatch(lane.trim()) case final m?)
      (
        turns: [
          for (final t in laneTurns)
            if ((m[1] ?? '').split(',').contains(t)) t,
        ],
        speed: int.tryParse(m[2] ?? ''),
        vehicles: m[3] ?? '',
      ),
];

String formatLanes(List<Lane> lanes) =>
    lanes.map((l) => l.turns.join(',') + (l.speed == null ? '' : '@${l.speed}') + (l.vehicles.isEmpty ? '' : ':${l.vehicles}')).join('|');

/// "Chia làn 3 làn: rẽ trái | đi thẳng | đi thẳng, rẽ phải (xe máy)" — như nhãn của máy chủ.
String lanesLabel(String? value) {
  final lanes = parseLanes(value);
  final texts = [
    for (final l in lanes)
      [
        l.turns.map((t) => laneTurnLabels[t]).join(', '),
        if (l.vehicles.isNotEmpty) '(${l.vehicles.split('').map((v) => laneVehicleLabels[v] ?? v).join(', ')})',
        if (l.speed != null) '${l.speed} km/h',
      ].where((s) => s.isNotEmpty).join(' '),
  ];
  return 'Chia làn ${lanes.length} làn: ${texts.map((s) => s.isEmpty ? '–' : s).join(' | ')}';
}

const _stoppingCodes = {'no_stopping', 'no_parking', 'allowed'};

/// Biển báo người dùng tự thêm / sửa / ẩn tại một đoạn đường (bổ sung khi OpenStreetMap thiếu hoặc sai).
///
/// - [action] "set": thêm biển (hoặc thay biển cùng loại của OSM, vd sửa tốc độ 50 → 60);
///   "hide": xóa biển loại này của OSM ở đoạn đó (biển sai / đã dỡ).
/// - [scope] "point": trong bán kính [radius] m quanh vị trí, chỉ chiều đi [heading] (null = cả hai chiều);
///   "street": cả tuyến đường tên [street] (trong 20 km quanh vị trí, vì tên đường trùng ở nhiều tỉnh).
class CustomSign {
  const CustomSign({
    required this.id,
    required this.code,
    this.value,
    this.action = 'set',
    required this.lat,
    required this.lng,
    this.heading,
    this.street,
    this.scope = 'point',
    this.radius = 300,
    this.hours,
    required this.createdAt,
    required this.updatedAt,
  });

  /// "06:00-21:00" → (360, 1260) phút trong ngày; null nếu sai dạng.
  static (int, int)? parseHours(String? h) {
    final m = RegExp(r'^(\d{2}):(\d{2})-(\d{2}):(\d{2})$').firstMatch(h ?? '');
    if (m == null) return null;
    final a = int.parse(m[1]!) * 60 + int.parse(m[2]!), b = int.parse(m[3]!) * 60 + int.parse(m[4]!);
    if (a >= 24 * 60 || b > 24 * 60 || a == b) return null;
    return (a, b);
  }

  factory CustomSign.fromJson(Map<String, dynamic> j) => CustomSign(
    id: '${j['uid'] ?? j['id']}',
    code: '${j['code']}',
    value: (j['value'] as String?)?.isNotEmpty == true ? j['value'] as String : null,
    action: j['action'] == 'hide' ? 'hide' : 'set',
    lat: (j['lat'] as num).toDouble(),
    lng: (j['lng'] as num).toDouble(),
    heading: (j['heading'] as num?)?.toDouble(),
    street: j['street'] as String?,
    scope: j['scope'] == 'street' ? 'street' : 'point',
    radius: (j['radius'] as num?)?.toInt() ?? 300,
    hours: parseHours(j['hours'] as String?) == null ? null : j['hours'] as String,
    createdAt: DateTime.tryParse('${j['created_at']}')?.toLocal() ?? DateTime.now(),
    updatedAt: DateTime.tryParse('${j['updated_at']}')?.toUtc() ?? DateTime.now().toUtc(),
  );

  final String id;
  final String code;

  /// "60" (km/h), "3,5" (t / m), "06:00–21:00" (khung giờ cấm) — null khi loại biển không cần.
  final String? value;
  final String action;
  final double lat;
  final double lng;
  final double? heading;
  final String? street;
  final String scope;
  final int radius;

  /// Khung giờ biển có hiệu lực, "06:00-21:00" (qua nửa đêm được: "22:00-05:00"); null = cả ngày.
  /// Ngoài khung giờ biển không áp dụng (như không có).
  final String? hours;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get hides => action == 'hide';

  /// "06:00–21:00" để hiển thị.
  String? get hoursText => hours?.replaceAll('-', '–');

  /// Biển đang trong khung giờ có hiệu lực (không đặt khung giờ = luôn có hiệu lực).
  bool activeAtTime([DateTime? t]) {
    final h = parseHours(hours);
    if (h == null) return true;
    final now = t ?? DateTime.now();
    final m = now.hour * 60 + now.minute;
    final (a, b) = h;
    return a < b ? m >= a && m < b : m >= a || m < b;
  }

  /// Giá trị hiển thị kèm đơn vị: "3,5 t"; tốc độ giữ số trơn như dữ liệu máy chủ.
  String? get displayValue {
    final t = signType(code);
    if (value == null) return null;
    return t.kind == 'measure' ? '$value ${t.unit}' : value;
  }

  String get label {
    final base = _baseLabel;
    final h = hoursText;
    return h == null || base.contains(h) ? base : '$base $h';
  }

  String get _baseLabel {
    final t = signType(code);
    final v = value;
    return switch (t.kind) {
      'speed' when v != null => '${t.label} $v km/h',
      'measure' when v != null => '${t.label} $v ${t.unit}',
      'time' when v != null => '${t.label} $v',
      'limit' when v != null => '${t.label} (giới hạn $v km/h)',
      'lanes' when v != null => lanesLabel(v),
      'vehicle' => reservedLaneLabel(code, v),
      _ => t.label,
    };
  }

  CustomSign copyWith({
    String? code,
    String? value,
    bool clearValue = false,
    String? action,
    double? heading,
    bool clearHeading = false,
    String? street,
    String? scope,
    int? radius,
    String? hours,
    bool clearHours = false,
  }) => CustomSign(
    id: id,
    code: code ?? this.code,
    value: clearValue ? null : (value ?? this.value),
    action: action ?? this.action,
    lat: lat,
    lng: lng,
    heading: clearHeading ? null : (heading ?? this.heading),
    street: street ?? this.street,
    scope: scope ?? this.scope,
    radius: radius ?? this.radius,
    hours: clearHours ? null : (hours ?? this.hours),
    createdAt: createdAt,
    updatedAt: syncNow(),
  );

  Map<String, dynamic> toJson() => {
    'uid': id,
    'code': code,
    'value': value,
    'action': action,
    // Android Auto (CustomSignsStore.kt) dùng nhãn này, không phải tự ghép lại.
    'label': label,
    'lat': lat,
    'lng': lng,
    'heading': heading,
    'street': street,
    'scope': scope,
    'radius': radius,
    // Android Auto (CustomSignsStore.kt) cũng chỉ áp biển trong khung giờ này.
    'hours': hours,
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(),
  };
}

/// Biển báo tự thêm: lưu trên máy (dùng được khi mất mạng; Android Auto đọc khóa "flutter.custom_signs")
/// và đồng bộ lên tài khoản khi đã đăng nhập. Áp lên thông tin đường trong RoadTracker.
class CustomSigns extends SyncedList<CustomSign> {
  CustomSigns._();

  static final instance = CustomSigns._();

  /// Phạm vi "cả tuyến đường": chỉ áp trong bán kính này quanh vị trí đã đặt.
  static const streetRange = 20000.0;

  static const radiusOptions = [100, 200, 300, 500, 1000, 2000];

  @override
  String get prefsKey => 'custom_signs';

  @override
  String uidOf(CustomSign x) => x.id;

  @override
  DateTime updatedOf(CustomSign x) => x.updatedAt;

  @override
  Map<String, dynamic> encode(CustomSign x) => x.toJson();

  @override
  CustomSign decode(Map<String, dynamic> j) => CustomSign.fromJson(j);

  @override
  void sortEntries() => entries.sort((a, b) => b.createdAt.compareTo(a.createdAt));

  List<CustomSign> get items => List.unmodifiable(entries);

  Future<void> upsert(CustomSign s) async {
    await load();
    await put(s);
  }

  Future<void> remove(CustomSign s) => delete(s.id);

  /// Biển tự thêm đang áp dụng tại vị trí xe; "cả tuyến" trước, "tại điểm" sau (cụ thể hơn thì thắng).
  List<CustomSign> activeAt(Position p, double? heading, String? street) => activeNear(p.latitude, p.longitude, heading, street);

  /// Như [activeAt] nhưng cho một điểm bất kỳ (vd vị trí biển OSM trên bản đồ, [heading] = chiều của biển).
  List<CustomSign> activeNear(double lat, double lng, double? heading, String? street) {
    final out = <CustomSign>[];
    final name = street == null ? null : unaccent(street).trim();
    final now = DateTime.now();
    for (final s in entries) {
      // Ngoài khung giờ: biển không áp dụng.
      if (!s.activeAtTime(now)) continue;
      final d = Geolocator.distanceBetween(lat, lng, s.lat, s.lng);
      if (s.scope == 'street') {
        if (name == null || s.street == null || d > streetRange || unaccent(s.street!).trim() != name) continue;
      } else {
        if (d > s.radius) continue;
        if (s.heading != null && heading != null && _diff(heading, s.heading!) > 60) continue;
      }
      out.add(s);
    }
    out.sort((a, b) => (a.scope == 'street' ? 0 : 1).compareTo(b.scope == 'street' ? 0 : 1));
    return out;
  }

  /// Biển OSM ([code], [value]) tại điểm này bị biển của bạn vô hiệu (conflict): biển của bạn cùng nhóm khác loại /
  /// khác giá trị (vd OSM cấm đỗ, bạn thêm cấm dừng đỗ; OSM tối đa 50, bạn đặt 60) hoặc bạn đã ẩn đúng biển đó.
  /// Biển bị vô hiệu hiện xám ở bản đồ sửa biển và bảng thông tin đường, không hiện ở chỗ khác.
  bool disablesOsm(double lat, double lng, double? heading, String? street, String code, String? value) =>
      activeNear(lat, lng, heading, street).any((c) => overridesOsm(c, code, value));

  static bool overridesOsm(CustomSign c, String code, String? value) {
    String group(String x) => _stoppingCodes.contains(x) ? 'stopping' : x;
    if (group(c.code) != group(code)) return false;
    if (c.hides) return c.code == code;
    return c.code != code || normValue(c.value) != normValue(value);
  }

  /// "3,5 t" / "3.5" / "60 km/h" → "3,5" / "3,5" / "60" để so giá trị biển.
  static String? normValue(String? v) {
    if (v == null) return null;
    final s = v.replaceAll(RegExp(r'\s'), '').toLowerCase().replaceAll('.', ',').replaceFirst(RegExp(r'(km/h|t|m)$'), '');
    return s.isEmpty ? null : s;
  }

  /// Áp biển tự thêm lên thông tin đường. [base] null (chưa có dữ liệu) mà không có biển nào áp dụng → null.
  RoadInfo? apply(RoadInfo? base, Position p, double? heading) {
    final active = activeAt(p, heading, base?.street);
    if (active.isEmpty) return base;
    final b = base ?? const RoadInfo();
    int? max = b.maxSpeed, min = b.minSpeed;
    var stopping = b.stopping;
    final signs = [...b.signs];
    for (final s in active) {
      if (s.hides) {
        switch (s.code) {
          case 'max_speed':
            max = null;
          case 'min_speed':
            min = null;
          case _ when _stoppingCodes.contains(s.code):
            if (stopping == s.code) stopping = null;
          default:
            signs.removeWhere((x) => x.code == s.code);
        }
        continue;
      }
      switch (s.code) {
        case 'max_speed':
          max = int.tryParse(s.value ?? '') ?? max;
        case 'min_speed':
          min = int.tryParse(s.value ?? '') ?? min;
        case _ when _stoppingCodes.contains(s.code):
          stopping = s.code;
        default:
          signs.removeWhere((x) => x.code == s.code);
          signs.add(RoadSign(code: s.code, value: s.displayValue, label: s.label));
      }
    }
    return RoadInfo(street: b.street, ref: b.ref, maxSpeed: max, minSpeed: min, stopping: stopping, signs: signs, source: b.source);
  }

  static double _diff(double a, double b) {
    final d = ((a - b) % 360 + 360) % 360;
    return math.min(d, 360 - d);
  }
}
