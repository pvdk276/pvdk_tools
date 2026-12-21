import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/lunar.dart';
import '../data/api.dart';

/// Hồ sơ tử vi (từ API /vietlott/profile).
class FortuneProfile {
  FortuneProfile.fromJson(Map<String, dynamic> j)
    : birthDate = DateTime.parse('${j['birth_date']}'),
      birthTime = j['birth_time'] as String?,
      gender = '${j['gender']}',
      fortuneText = j['fortune_text'] as String?,
      fortuneCustom = j['fortune_custom'] == true,
      scheduleText = j['schedule_text'] as String?,
      schedule = [
        for (final x in (j['schedule'] as List? ?? const []))
          if (x is Map) ScheduleItem.fromJson(x.cast<String, dynamic>()),
      ],
      scheduleAt = DateTime.tryParse('${j['schedule_at']}')?.toLocal();

  final DateTime birthDate;

  /// "HH:MM" hoặc null.
  final String? birthTime;

  /// male | female | other
  final String gender;
  final String? fortuneText;
  final bool fortuneCustom;
  final String? scheduleText;
  final List<ScheduleItem> schedule;
  final DateTime? scheduleAt;

  /// Năm âm lịch của ngày sinh (sinh trước Tết thuộc năm âm trước).
  int get lunarYear => toLunar(birthDate).year;
  String get canChi => yearCanChi(lunarYear);
  String get menh => napAm(lunarYear);
  int get ageChi => yearChi(lunarYear);
  String get genderLabel => const {'male': 'Nam', 'female': 'Nữ'}[gender] ?? 'Khác';
}

/// Một lần mua vé trong lịch AI lập (hoặc lịch lập trên máy từ ngày tốt xấu).
class ScheduleItem {
  ScheduleItem({required this.date, required this.time, required this.game, required this.drawTime, this.reason = ''});

  ScheduleItem.fromJson(Map<String, dynamic> j)
    : date = DateTime.parse('${j['date']}'),
      time = '${j['time']}',
      game = '${j['game']}',
      drawTime = '${j['draw_time']}',
      reason = '${j['reason'] ?? ''}';

  final DateTime date;

  /// Giờ mua "HH:MM".
  final String time;

  /// Mã loại hình (mega645 | power655 | lotto535).
  final String game;

  /// Giờ quay "HH:MM".
  final String drawTime;
  final String reason;

  int _min(String s) => int.parse(s.substring(0, 2)) * 60 + int.parse(s.substring(3, 5));
  int get buyMinutes => _min(time);
  DateTime get drawAt => DateTime(date.year, date.month, date.day).add(Duration(minutes: _min(drawTime)));
}

/// Đăng nhập (tài khoản dùng chung backend_tools) + hồ sơ tử vi + AI xem bói / lập lịch.
class AccountState extends ChangeNotifier {
  late final SharedPreferences _prefs;
  late final ApiClient api;

  Map<String, dynamic>? user;
  FortuneProfile? profile;
  bool profileLoaded = false;
  bool aiOnline = false;

  /// Thao tác đang chạy: 'profile' | 'fortune' | 'schedule' | 'save'.
  String? busy;
  String? error;

  bool get loggedIn => api.token != null;

  /// Gọi sau khi đăng nhập / đăng xuất (AppState dùng để đồng bộ Ví vé + lịch).
  VoidCallback? onLogin;
  VoidCallback? onLogout;
  String get userName => '${user?['name'] ?? ''}';

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    api = ApiClient(baseUrl: _prefs.getString('base_url') ?? ApiClient.defaultBaseUrl, token: _prefs.getString('token'))
      ..onUnauthorized = _clearSession;
    final name = _prefs.getString('user_name');
    if (name != null) user = {'name': name};
    if (loggedIn) loadProfile();
  }

  Future<void> setBaseUrl(String url) async {
    api.baseUrl = url.trim();
    await _prefs.setString('base_url', api.baseUrl);
  }

  Future<void> login(String email, String password) =>
      _auth('auth/login', {'email': email, 'password': password, 'device_name': 'app_vietlot'});

  Future<void> register(String name, String email, String password) =>
      _auth('auth/register', {'name': name, 'email': email, 'password': password, 'device_name': 'app_vietlot'});

  Future<void> _auth(String path, Map<String, dynamic> body) async {
    final res = await api.post(path, body) as Map;
    api.token = '${res['token']}';
    user = (res['user'] as Map).cast<String, dynamic>();
    await _prefs.setString('token', api.token!);
    await _prefs.setString('user_name', userName);
    notifyListeners();
    onLogin?.call();
    await loadProfile();
  }

  Future<void> logout() async {
    try {
      await api.post('auth/logout');
    } catch (_) {
      // Token hết hạn / mất mạng: vẫn xóa phiên trên máy.
    }
    _clearSession();
  }

  void _clearSession() {
    if (api.token != null) onLogout?.call();
    api.token = null;
    user = null;
    profile = null;
    profileLoaded = false;
    _prefs.remove('token');
    _prefs.remove('user_name');
    notifyListeners();
  }

  Future<void> loadProfile() => _run('profile', () async {
    final res = await api.get('vietlott/profile') as Map;
    _setProfile(res);
    aiOnline = res['ai_online'] == true;
    profileLoaded = true;
  });

  Future<void> saveProfile({required DateTime birthDate, String? birthTime, required String gender}) => _run(
    'save',
    () async => _setProfile(
      await api.put('vietlott/profile', {
        'birth_date': '${birthDate.year}-${pad2(birthDate.month)}-${pad2(birthDate.day)}',
        'birth_time': birthTime,
        'gender': gender,
      }),
    ),
    rethrowError: true,
  );

  /// AI (Ollama) viết lời bói mới.
  Future<void> generateFortune() => _run(
    'fortune',
    () async => _setProfile(await api.post('vietlott/fortune', null, const Duration(minutes: 3))),
  );

  /// Lưu đoạn lời bói người dùng sửa / tự viết.
  Future<void> saveFortune(String text) =>
      _run('save', () async => _setProfile(await api.put('vietlott/fortune', {'text': text})), rethrowError: true);

  /// AI viết tiếp lời bói và lập lịch mua vé.
  Future<void> generateSchedule({required int days, required List<String> games, int? max}) => _run(
    'schedule',
    () async => _setProfile(
      await api.post('vietlott/schedule', {'days': days, 'games': games, 'max': ?max}, const Duration(minutes: 3)),
    ),
  );

  void _setProfile(dynamic res) {
    final p = res is Map ? res['profile'] : null;
    profile = p is Map ? FortuneProfile.fromJson(p.cast<String, dynamic>()) : null;
  }

  Future<void> _run(String what, Future<void> Function() fn, {bool rethrowError = false}) async {
    busy = what;
    error = null;
    notifyListeners();
    try {
      await fn();
    } catch (e) {
      error = '$e';
      if (rethrowError) rethrow;
    } finally {
      busy = null;
      notifyListeners();
    }
  }

  static String pad2(int n) => n.toString().padLeft(2, '0');
}
