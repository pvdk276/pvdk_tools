import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Nhóm biển báo có thể ẩn trong Cài đặt: (mã nhóm, tên, các mã biển thuộc nhóm, loại biển).
/// [type]: 1 = biển báo, 2 = biển chỉ dẫn làn đường (signTypeRegulatory / signTypeGuidance ở custom_signs.dart).
typedef SignGroup = ({String id, String label, List<String> codes, int type});

/// Cài đặt của app (màn Cài đặt). Lưu bằng SharedPreferences cũ (legacy) có chủ ý: Android Auto (Kotlin) đọc
/// một số khóa trong "FlutterSharedPreferences" — "flutter.set_note_alerts", "flutter.set_note_distance"
/// (số nguyên lưu dạng Long), "flutter.set_hidden_signs" (mã biển cách nhau dấu phẩy).
class AppSettings extends ChangeNotifier {
  AppSettings._();

  static final instance = AppSettings._();

  // Hiển thị & thông báo
  /// Thanh thông tin đường ở đáy mọi màn hình.
  bool showRoadBar = true;

  /// Dòng chú thích nguồn dữ liệu ("Theo OpenStreetMap — luôn tuân theo biển báo thực tế", "Chưa có dữ liệu biển báo...").
  /// Thông báo quan trọng (mất mạng, lỗi máy chủ) vẫn luôn hiện.
  bool showDataNote = true;

  /// Mã các biển người dùng đã ẩn (vd "toll", "allowed"). Mặc định hiện tất cả.
  Set<String> hiddenSigns = {};

  static const List<SignGroup> signGroups = [
    (id: 'max_speed', label: 'Tốc độ tối đa', codes: ['max_speed'], type: 1),
    (id: 'min_speed', label: 'Tốc độ tối thiểu', codes: ['min_speed'], type: 1),
    (id: 'no_stopping', label: 'Cấm dừng, đỗ / cấm đỗ', codes: ['no_stopping', 'no_parking'], type: 1),
    (id: 'allowed', label: 'Được đỗ xe', codes: ['allowed'], type: 1),
    (id: 'speed_camera', label: 'Camera tốc độ phía trước', codes: ['speed_camera'], type: 1),
    (id: 'no_overtaking', label: 'Cấm vượt', codes: ['no_overtaking'], type: 1),
    (id: 'no_turns', label: 'Cấm rẽ trái, rẽ phải, quay đầu', codes: ['no_left_turn', 'no_right_turn', 'no_u_turn'], type: 1),
    (id: 'one_way', label: 'Đường một chiều', codes: ['one_way'], type: 1),
    (
      id: 'vehicle_bans',
      label: 'Cấm theo loại xe (ô tô, xe tải, mô tô, xe cơ giới)',
      codes: ['no_cars', 'no_trucks', 'no_motorcycles', 'no_motor_vehicles'],
      type: 1,
    ),
    (id: 'dimensions', label: 'Hạn chế tải trọng, chiều cao, chiều rộng', codes: ['max_weight', 'max_height', 'max_width'], type: 1),
    (id: 'toll', label: 'Đường thu phí', codes: ['toll'], type: 1),
    (id: 'lanes', label: 'Hướng đi, loại xe, tốc độ trên từng làn (R.411, R.415)', codes: ['lanes'], type: 2),
    (
      id: 'reserved_lane',
      label: 'Làn đường dành riêng / hết làn dành riêng (R.412)',
      codes: ['reserved_lane', 'reserved_lane_end'],
      type: 2,
    ),
  ];

  bool signVisible(String code) => !hiddenSigns.contains(code);

  bool groupVisible(SignGroup g) => g.codes.every(signVisible);

  /// Tốc độ chuyển đỏ khi vượt tốc độ tối đa.
  bool speedWarning = true;

  // Ghi chú đoạn đường
  bool noteAlerts = true;

  /// Đọc to ghi chú ở Chế độ lái xe.
  bool noteVoice = true;

  /// Nhắc khi còn cách ghi chú bao nhiêu mét.
  int noteDistance = 200;

  // Ngoại tuyến
  /// Tải trước dữ liệu đường để dùng khi mất mạng.
  bool offlineRoads = true;

  /// Tải trước dữ liệu đường phía trước bao xa (km).
  int prefetchKm = 5;

  /// Khi lái xe, tải sẵn cây xăng + trạm dừng nghỉ.
  bool prefetchPlaces = true;

  static const noteDistances = [100, 200, 300, 500];
  static const prefetchDistances = [2, 5, 10, 20];

  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final p = await SharedPreferences.getInstance();
    showRoadBar = p.getBool('set_road_bar') ?? showRoadBar;
    showDataNote = p.getBool('set_data_note') ?? showDataNote;
    hiddenSigns = (p.getString('set_hidden_signs') ?? '').split(',').where((c) => c.isNotEmpty).toSet();
    speedWarning = p.getBool('set_speed_warning') ?? speedWarning;
    noteAlerts = p.getBool('set_note_alerts') ?? noteAlerts;
    noteVoice = p.getBool('set_note_voice') ?? noteVoice;
    noteDistance = p.getInt('set_note_distance') ?? noteDistance;
    offlineRoads = p.getBool('set_offline_roads') ?? offlineRoads;
    prefetchKm = p.getInt('set_prefetch_km') ?? prefetchKm;
    prefetchPlaces = p.getBool('set_prefetch_places') ?? prefetchPlaces;
    notifyListeners();
  }

  Future<void> _setBool(String key, bool v, void Function(bool) apply) async {
    apply(v);
    notifyListeners();
    await (await SharedPreferences.getInstance()).setBool(key, v);
  }

  Future<void> _setInt(String key, int v, void Function(int) apply) async {
    apply(v);
    notifyListeners();
    await (await SharedPreferences.getInstance()).setInt(key, v);
  }

  Future<void> setShowRoadBar(bool v) => _setBool('set_road_bar', v, (v) => showRoadBar = v);
  Future<void> setShowDataNote(bool v) => _setBool('set_data_note', v, (v) => showDataNote = v);

  Future<void> setGroupVisible(SignGroup g, bool visible) async {
    visible ? hiddenSigns.removeAll(g.codes) : hiddenSigns.addAll(g.codes);
    notifyListeners();
    await (await SharedPreferences.getInstance()).setString('set_hidden_signs', hiddenSigns.join(','));
  }

  Future<void> setSpeedWarning(bool v) => _setBool('set_speed_warning', v, (v) => speedWarning = v);
  Future<void> setNoteAlerts(bool v) => _setBool('set_note_alerts', v, (v) => noteAlerts = v);
  Future<void> setNoteVoice(bool v) => _setBool('set_note_voice', v, (v) => noteVoice = v);
  Future<void> setNoteDistance(int v) => _setInt('set_note_distance', v, (v) => noteDistance = v);
  Future<void> setOfflineRoads(bool v) => _setBool('set_offline_roads', v, (v) => offlineRoads = v);
  Future<void> setPrefetchKm(int v) => _setInt('set_prefetch_km', v, (v) => prefetchKm = v);
  Future<void> setPrefetchPlaces(bool v) => _setBool('set_prefetch_places', v, (v) => prefetchPlaces = v);
}
