import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api_client.dart';

class AppState extends ChangeNotifier {
  AppState(this._prefs, {ApiClient? api})
    : api =
          api ?? ApiClient(baseUrl: _prefs.getString('base_url') ?? defaultBaseUrl, token: _prefs.getString('token')) {
    this.api.familyId ??= _prefs.getInt('family_id');
    this.api.onUnauthorized = () => logout();
    _loadLookLocal();
    // Mở app khi đã bật mã khóa → khóa ngay.
    locked = passcodeOn && loggedIn;
  }

  // ───────── Mã khóa ứng dụng (lưu trên máy, chỉ lưu bản băm có muối) ─────────

  /// Số chữ số của mã khóa.
  static const passcodeLength = 4;

  /// Các lựa chọn "tự khóa sau" (giây) khi app chạy nền.
  static const lockAfterOptions = {0: 'Ngay lập tức', 60: 'Sau 1 phút', 300: 'Sau 5 phút', 900: 'Sau 15 phút'};

  /// App đang bị khóa (che toàn bộ nội dung, trợ lý không hiện).
  bool locked = false;

  bool get passcodeOn => _prefs.getString('passcode_hash') != null;

  /// Tự khóa khi app ở nền quá số giây này.
  int get lockAfter => _prefs.getInt('passcode_lock_after') ?? 60;

  Future<void> setLockAfter(int seconds) async {
    await _prefs.setInt('passcode_lock_after', seconds);
    notifyListeners();
  }

  String _hash(String code, String salt) {
    List<int> h = utf8.encode('$salt:$code');
    // Băm lặp để dò mã trên bản sao dữ liệu máy chậm hơn.
    for (var i = 0; i < 5000; i++) {
      h = sha256.convert(h).bytes;
    }
    return base64Encode(h);
  }

  Future<void> setPasscode(String code) async {
    final rnd = Random.secure();
    final salt = base64Encode(List.generate(16, (_) => rnd.nextInt(256)));
    await _prefs.setString('passcode_salt', salt);
    await _prefs.setString('passcode_hash', _hash(code, salt));
    await _prefs.remove('passcode_failed');
    notifyListeners();
  }

  bool checkPasscode(String code) {
    final salt = _prefs.getString('passcode_salt');
    final hash = _prefs.getString('passcode_hash');
    return salt != null && hash != null && _hash(code, salt) == hash;
  }

  Future<void> clearPasscode() async {
    await _prefs.remove('passcode_hash');
    await _prefs.remove('passcode_salt');
    await _prefs.remove('passcode_failed');
    locked = false;
    notifyListeners();
  }

  /// Số lần nhập sai liên tiếp (lưu lại để tắt app mở lại không reset được).
  int get passcodeFailed => _prefs.getInt('passcode_failed') ?? 0;

  Future<void> setPasscodeFailed(int n) => _prefs.setInt('passcode_failed', n);

  void lock() {
    if (!passcodeOn || !loggedIn || locked) return;
    locked = true;
    notifyListeners();
  }

  /// Mở khóa bằng mã: đúng → mở, đặt lại số lần sai.
  bool unlock(String code) {
    if (!checkPasscode(code)) return false;
    locked = false;
    setPasscodeFailed(0);
    notifyListeners();
    return true;
  }

  /// Có thể ghi đè khi build: flutter run --dart-define=API_URL=http://host:port/api
  static const defaultBaseUrl = String.fromEnvironment('API_URL', defaultValue: 'http://163.223.211.117:8010/api');

  final SharedPreferences _prefs;
  final ApiClient api;

  // ───────── Giao diện theo từng hộ (đồng bộ server: family_members.appearance) ─────────
  //  Lưu bản sao trên máy (look_<familyId>, look_img_<familyId>) để mở app có ngay; vào hộ → tải từ server.
  //  Chưa có trên máy → lấy cài đặt chung cũ (trước khi tách theo hộ) làm mặc định.

  Map<String, dynamic> _look = {};
  String? _lookImage;

  String get _lookKey => 'look_${api.familyId ?? 0}';
  String get _lookImageKey => 'look_img_${api.familyId ?? 0}';

  void _loadLookLocal() {
    final raw = _prefs.getString(_lookKey);
    if (raw != null) {
      try {
        _look = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      } catch (_) {
        _look = {};
      }
      _lookImage = _prefs.getString(_lookImageKey);
      return;
    }
    // Cài đặt chung cũ.
    _look = {
      'theme_color': ?_prefs.getInt('theme_color'),
      'theme_mode': ?_prefs.getString('theme_mode'),
      'hero_style': ?_prefs.getString('hero_style'),
      'hero_overlay': ?_prefs.getDouble('hero_overlay'),
      'hero_align_x': ?_prefs.getDouble('hero_align_x'),
      'hero_align_y': ?_prefs.getDouble('hero_align_y'),
      'hero_zoom': ?_prefs.getDouble('hero_zoom'),
    };
    _lookImage = _prefs.getString('hero_image');
  }

  Future<void> _saveLookLocal() async {
    await _prefs.setString(_lookKey, jsonEncode(_look));
    _lookImage == null ? await _prefs.remove(_lookImageKey) : await _prefs.setString(_lookImageKey, _lookImage!);
  }

  /// Gửi thay đổi giao diện lên server (không chặn giao diện; lỗi mạng → lần vào hộ sau tự đồng bộ lại).
  void _pushLook(Map<String, dynamic> appearance, {bool image = false}) {
    if (api.familyId == null || !loggedIn) return;
    api
        .put(api.f('appearance'), {
          if (appearance.isNotEmpty) 'appearance': appearance,
          if (image) 'hero_image': _lookImage,
        })
        .then((_) => _prefs.remove('${_lookKey}_dirty'), onError: (_) => _prefs.setBool('${_lookKey}_dirty', true));
  }

  /// Vào hộ: lấy giao diện từ server. Server chưa có (lần đầu) hoặc máy còn thay đổi chưa gửi → gửi bản trên máy lên.
  Future<void> _syncLook() async {
    if (api.familyId == null) return;
    final key = _lookKey;
    try {
      final r = Map<String, dynamic>.from(await api.get(api.f('appearance')) as Map);
      if (key != _lookKey) return; // đã đổi hộ
      final server = r['appearance'] is Map ? Map<String, dynamic>.from(r['appearance']) : null;
      if (server == null || server.isEmpty || (_prefs.getBool('${key}_dirty') ?? false)) {
        if (_look.isNotEmpty || _lookImage != null) _pushLook(_look, image: true);
        return;
      }
      _look = server;
      _lookImage = r['hero_image'] as String?;
      await _saveLookLocal();
      notifyListeners();
    } catch (_) {}
  }

  /// Màu theme (màu gốc ARGB) và chế độ sáng/tối của hộ hiện tại.
  int? get themeColor => (_look['theme_color'] as num?)?.toInt();
  String get themeMode => _look['theme_mode'] as String? ?? 'system';

  Future<void> setTheme({int? color, String? mode}) async {
    final change = {'theme_color': ?color, 'theme_mode': ?mode};
    _look.addAll(change);
    notifyListeners();
    await _saveLookLocal();
    _pushLook(change);
  }

  /// Nền thẻ "Còn lại" ở Tổng quan: 'gradient' (mặc định), tên hoa văn (stripes, dots… — xem markPatterns) hoặc 'image'.
  String get heroStyle => _look['hero_style'] as String? ?? 'gradient';

  /// Ảnh nền thẻ "Còn lại" (JPG đã thu nhỏ, base64). Giải mã một lần rồi nhớ.
  Uint8List? get heroImage {
    final raw = _lookImage;
    if (raw == null) return null;
    if (_heroImageRaw != raw) {
      _heroImageRaw = raw;
      try {
        _heroImage = base64Decode(raw);
      } catch (_) {
        _heroImage = null;
      }
    }
    return _heroImage;
  }

  String? _heroImageRaw;
  Uint8List? _heroImage;

  double _lookNum(String k, double d) => (_look[k] as num?)?.toDouble() ?? d;

  /// Độ đậm lớp phủ trên ảnh nền (0.2–0.85) để chữ trắng luôn đọc rõ.
  double get heroOverlay => _lookNum('hero_overlay', .5);

  /// Vị trí ảnh trong thẻ (điểm neo -1…1 theo mỗi chiều) và mức phóng to (1 = vừa khít thẻ).
  double get heroAlignX => _lookNum('hero_align_x', 0);
  double get heroAlignY => _lookNum('hero_align_y', 0);
  double get heroZoom => _lookNum('hero_zoom', 1);

  /// Đổi nền thẻ "Còn lại". [image] chỉ dùng khi chọn ảnh mới.
  Future<void> setHero({
    String? style,
    Uint8List? image,
    double? overlay,
    double? alignX,
    double? alignY,
    double? zoom,
  }) async {
    if (image != null) _lookImage = base64Encode(image);
    final change = <String, dynamic>{
      'hero_style': ?style,
      'hero_overlay': ?overlay?.clamp(.2, .85),
      'hero_align_x': ?alignX?.clamp(-1, 1),
      'hero_align_y': ?alignY?.clamp(-1, 1),
      'hero_zoom': ?zoom?.clamp(1, 4),
    };
    _look.addAll(change);
    notifyListeners();
    await _saveLookLocal();
    _pushLook(change, image: image != null);
  }

  /// Bỏ ảnh nền (về nền mặc định).
  Future<void> clearHeroImage() async {
    _lookImage = null;
    final change = <String, dynamic>{if (heroStyle == 'image') 'hero_style': 'gradient'};
    _look.addAll(change);
    notifyListeners();
    await _saveLookLocal();
    _pushLook(change, image: true);
  }

  /// Bật / tắt trợ lý AI (lưu trên máy). Tắt: ẩn icon + bong bóng trợ lý, nhấn giữ để hỏi, quét hóa đơn.
  bool get aiEnabled => _prefs.getBool('ai_enabled') ?? true;

  Future<void> setAiEnabled(bool v) async {
    await _prefs.setBool('ai_enabled', v);
    if (v) _aiCheckedAt = null; // bật lại: kiểm tra kết nối ngay
    notifyListeners();
    if (v) checkAi();
  }

  /// Máy chủ Ollama kết nối được (null: chưa kiểm tra xong → chưa hiện trợ lý).
  bool? _aiOnline;
  DateTime? _aiCheckedAt;
  bool _aiChecking = false;

  /// Kết quả kiểm tra kết nối Ollama gần nhất (null: chưa kiểm tra).
  bool? get aiOnline => _aiOnline;

  /// Trợ lý AI dùng được: đang bật và Ollama kết nối được.
  bool get aiAvailable => aiEnabled && _aiOnline == true;

  /// Kiểm tra Ollama qua máy chủ (ai/health). Đang kết nối được: kiểm tra lại mỗi 5 phút; không được: mỗi 1 phút.
  Future<void> checkAi() async {
    if (!aiEnabled || !loggedIn || !hasFamily || _aiChecking) return;
    final at = _aiCheckedAt;
    final every = _aiOnline == true ? const Duration(minutes: 5) : const Duration(minutes: 1);
    if (at != null && DateTime.now().difference(at) < every) return;
    _aiChecking = true;
    bool online;
    try {
      final r = await api.get(api.f('ai/health'));
      online = r is Map && r['online'] == true;
    } catch (_) {
      online = false;
    } finally {
      _aiChecking = false;
    }
    _aiCheckedAt = DateTime.now();
    _setAiOnline(online);
  }

  /// Gọi AI bị lỗi "không kết nối được Ollama" (503) → ẩn trợ lý tới lần kiểm tra sau.
  void markAiOffline() {
    _aiCheckedAt = DateTime.now();
    _setAiOnline(false);
  }

  void _setAiOnline(bool v) {
    if (_aiOnline == v) return;
    _aiOnline = v;
    notifyListeners();
  }

  /// Tự hiện hướng dẫn, lời nhắc và câu hỏi mẫu của trợ lý (lưu trên máy).
  bool get aiSuggest => _prefs.getBool('ai_suggest') ?? true;

  Future<void> setAiSuggest(bool v) async {
    await _prefs.setBool('ai_suggest', v);
    notifyListeners();
  }

  /// Chọn thời gian im lặng khi bấm ✕; 0 = tắt đến khi bật lại.
  static const aiPauseOptions = {
    0: 'Đến khi bật lại',
    1: '1 phút',
    5: '5 phút',
    15: '15 phút',
    30: '30 phút',
    60: '1 giờ',
    240: '4 giờ',
  };

  int get aiPauseMinutes => _prefs.getInt('ai_pause_minutes') ?? 5;

  Future<void> setAiPauseMinutes(int minutes) async {
    await _prefs.setInt('ai_pause_minutes', minutes);
    notifyListeners();
  }

  /// Trạng thái hướng dẫn của trợ lý theo gia đình (đã thiết lập ban đầu, lời nhắc đã hiện hôm nay…) — lưu trên máy.
  String? guideValue(String key) => _prefs.getString('ai_guide_${api.familyId}_$key');

  Future<void> setGuideValue(String key, String? value) async {
    final k = 'ai_guide_${api.familyId}_$key';
    value == null ? await _prefs.remove(k) : await _prefs.setString(k, value);
  }

  /// Đã xem lời giới thiệu màn hình [screen] lần đầu (theo máy, không theo gia đình).
  bool introSeen(String screen) => _prefs.getBool('ai_intro_$screen') ?? false;

  Future<void> markIntroSeen(String screen) => _prefs.setBool('ai_intro_$screen', true);

  /// Danh mục nội bộ (không phải thu/chi thật) có thể bỏ khỏi thống kê.
  static const statsExcludable = {'Chênh lệch', 'Chuyển tiền'};

  /// Bỏ "Chênh lệch", "Chuyển tiền" khỏi thống kê (thẻ Theo danh mục, tổng ở màn Giao dịch) — lưu trên máy.
  bool get hideInternalStats => _prefs.getBool('stats_hide_internal') ?? false;

  Future<void> setHideInternalStats(bool v) async {
    await _prefs.setBool('stats_hide_internal', v);
    notifyListeners();
  }

  /// Danh mục [name] có bị bỏ khỏi thống kê không (theo cài đặt).
  bool excludedFromStats(String? name) => hideInternalStats && statsExcludable.contains(name);

  Map<String, dynamic>? user;
  Map<String, dynamic>? family;
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);

  /// Tăng mỗi khi dữ liệu tài chính thay đổi để các màn hình tự tải lại.
  int revision = 0;

  /// Ghi chú theo tháng tài chính, khóa = năm*12 + tháng (chỉ tháng có ghi chú).
  Map<int, String> notes = {};

  String? noteOf(DateTime m) => notes[m.year * 12 + m.month];

  /// Tải ghi chú các tháng của gia đình hiện tại.
  Future<void> loadNotes() async {
    if (api.familyId == null) return;
    try {
      final list = await api.get(api.f('period-notes')) as List;
      notes = {
        for (final n in list)
          if ((n['note'] ?? '').toString().isNotEmpty)
            (n['year'] as num).toInt() * 12 + (n['month'] as num).toInt(): n['note'] as String,
      };
      notifyListeners();
    } catch (_) {}
  }

  /// Lưu ghi chú cho một tháng tài chính; rỗng = xóa ghi chú.
  Future<void> saveNote(DateTime m, String note) async {
    await api.put(api.f('period-notes'), {'year': m.year, 'month': m.month, 'note': note.trim()});
    final key = m.year * 12 + m.month;
    note.trim().isEmpty ? notes.remove(key) : notes[key] = note.trim();
    notifyListeners();
  }

  /// Xóa gia đình hiện tại (chỉ chủ hộ). [name] phải khớp tên gia đình để xác nhận.
  Future<void> deleteFamily(String name) async {
    await api.delete(api.f(''), query: {'name': name});
    await clearFamily();
  }

  bool get loggedIn => api.token != null;
  bool get hasFamily => api.familyId != null;

  /// Thành viên (không phải chủ hộ/quản trị): không có màn Kế hoạch; ngoài Giao dịch và ví/thẻ của mình thì chỉ xem.
  bool get isMember => family?['role'] == 'member';

  /// Chủ hộ: sửa được cả Còn lại thực tế của từng thành viên.
  bool get isOwner => family?['role'] == 'owner';

  /// Sửa được Còn lại thực tế: [memberId] null = số chung (không phải thành viên); có = chính mình hoặc chủ hộ.
  bool canEditRemaining(int? memberId) => memberId == null ? !isMember : (memberId == myId || isOwner);

  /// Id người dùng hiện tại (server trả kèm thông tin gia đình).
  int? get myId => family?['me'] as int?;

  /// Thành viên của gia đình hiện tại ({id, name, pivot.role}).
  List get members => (family?['members'] as List?) ?? const [];

  int? _memberFilter;
  bool _memberFilterSet = false;

  /// Bộ lọc thành viên dùng chung (Tổng quan, Kế hoạch, Ví & Nợ): null = cả nhà.
  /// Chưa chọn: mặc định xem của mình (cả chủ hộ/quản trị); chọn "Cả nhà" để xem toàn bộ.
  /// Thành viên bị chủ hộ giới hạn chỉ xem dữ liệu của mình → bộ lọc luôn là chính mình.
  int? get memberFilter => !canViewFamily ? myId : (_memberFilterSet ? _memberFilter : myId);

  /// Chủ hộ / quản trị luôn xem toàn bộ; thành viên tùy cài đặt của chủ hộ.
  bool get canViewFamily => !isMember || family?['can_view_family'] != false;

  void setMemberFilter(int? id) {
    if (!canViewFamily) return;
    _memberFilter = id;
    _memberFilterSet = true;
    notifyListeners();
  }

  /// Bản ghi (ví, thẻ, vay, tài sản…) thuộc thành viên đang lọc (theo người tạo).
  bool matchesMember(dynamic row, {String field = 'user_id'}) {
    final f = memberFilter;
    return f == null || row?[field] == f;
  }

  /// Tên hiển thị của thành viên ("Tôi" nếu là mình).
  String? memberName(int? id) {
    if (id == null) return null;
    if (id == myId) return 'Tôi';
    for (final m in members) {
      if (m['id'] == id) return m['name'] as String?;
    }
    return null;
  }

  /// Thành viên chỉ sửa được giao dịch do mình tạo; chủ hộ/quản trị sửa mọi giao dịch.
  bool canEditTx(dynamic tx) => !isMember || (tx?['user_id'] != null && tx['user_id'] == myId);
  int get year => month.year;
  int get monthNo => month.month;

  /// Ngày bắt đầu tháng tài chính của gia đình (VD 15: tháng 1 = 15/01 → 14/02).
  int get monthStartDay => (family?['month_start_day'] as int?) ?? 1;

  /// Ngày bắt đầu áp dụng cho tháng (năm*12+tháng), theo lịch sử đổi ngày bắt đầu (tháng cũ giữ ngày cũ).
  int startDayFor(int key) {
    int? day;
    for (final r in (family?['period_start_rules'] as List?) ?? const []) {
      if ((r['from'] as num).toInt() <= key) day = (r['day'] as num).toInt();
    }
    return day ?? monthStartDay;
  }

  DateTime periodStart(int y, int m) {
    final first = DateTime(y, m);
    final days = DateTime(first.year, first.month + 1, 0).day;
    return DateTime(first.year, first.month, startDayFor(first.year * 12 + first.month).clamp(1, days));
  }

  /// Khoảng ngày của tháng tài chính đang chọn.
  (DateTime, DateTime) get periodRange {
    final next = DateTime(year, monthNo + 1);
    return (periodStart(year, monthNo), periodStart(next.year, next.month).subtract(const Duration(days: 1)));
  }

  /// Tháng tài chính chứa một ngày (trả DateTime(năm, tháng)).
  DateTime periodOf(DateTime date) {
    final d = DateTime(date.year, date.month, date.day);
    return d.isBefore(periodStart(d.year, d.month)) ? DateTime(d.year, d.month - 1) : DateTime(d.year, d.month);
  }

  /// Tháng tài chính chứa ngày hôm nay.
  DateTime get currentPeriod => periodOf(DateTime.now());

  Future<void> setBaseUrl(String url) async {
    api.baseUrl = url.trim();
    await _prefs.setString('base_url', api.baseUrl);
  }

  Future<void> login(String email, String password) async {
    final res = await api.post('auth/login', {'email': email, 'password': password, 'device_name': 'app_finance'});
    await _saveSession(res);
  }

  Future<void> register(String name, String email, String password) async {
    final res = await api.post('auth/register', {
      'name': name,
      'email': email,
      'password': password,
      'device_name': 'app_finance',
    });
    await _saveSession(res);
  }

  Future<void> _saveSession(dynamic res) async {
    api.token = res['token'] as String;
    user = Map<String, dynamic>.from(res['user'] as Map);
    await _prefs.setString('token', api.token!);
    notifyListeners();
  }

  Future<void> logout() async {
    try {
      if (api.token != null) await api.post('auth/logout');
    } catch (_) {}
    api.token = null;
    api.familyId = null;
    user = null;
    // Mã khóa gắn với phiên đăng nhập trên máy: đăng xuất (hoặc "Quên mã") thì bỏ mã.
    await _prefs.remove('passcode_hash');
    await _prefs.remove('passcode_salt');
    await _prefs.remove('passcode_failed');
    locked = false;
    family = null;
    _memberFilterSet = false;
    await _prefs.remove('token');
    await _prefs.remove('family_id');
    notifyListeners();
  }

  /// Chọn / đổi hộ. Máy có mã khóa → khóa lại, phải nhập mã mới xem được dữ liệu hộ
  /// ([requirePasscode] = false khi vào hộ vừa tạo — chưa có dữ liệu).
  Future<void> selectFamily(Map<String, dynamic> f, {bool requirePasscode = true}) async {
    if (requirePasscode && passcodeOn && loggedIn) locked = true;
    family = f;
    api.familyId = f['id'] as int;
    await _prefs.setInt('family_id', api.familyId!);
    month = currentPeriod;
    notes = {};
    _memberFilterSet = false;
    // Giao diện của hộ: bản trên máy (hoặc màu trong danh sách hộ) ngay, rồi đồng bộ server.
    _loadLookLocal();
    if (f['appearance'] is Map && (f['appearance'] as Map).isNotEmpty) {
      _look = Map<String, dynamic>.from(f['appearance']);
    }
    revision++;
    notifyListeners();
    loadNotes();
    _loadMembers();
    _syncLook();
  }

  /// Danh sách gia đình không kèm thành viên → tải thêm để dùng cho bộ lọc / gán kế hoạch.
  Future<void> _loadMembers() async {
    try {
      final f = Map<String, dynamic>.from(await api.get(api.f('')) as Map);
      if (family?['id'] != f['id']) return;
      family = {...?family, 'members': f['members']};
      notifyListeners();
    } catch (_) {}
  }

  /// Tải lại thông tin gia đình (sau khi mở lại app hoặc đổi thiết lập).
  Future<void> loadFamily({bool resetMonth = true}) async {
    if (api.familyId == null) return;
    try {
      family = Map<String, dynamic>.from(await api.get(api.f('')) as Map);
      if (resetMonth) month = currentPeriod;
      revision++;
      notifyListeners();
      loadNotes();
      _syncLook();
    } catch (_) {}
  }

  Future<void> updateFamily(Map<String, dynamic> body) async {
    final res = await api.put(api.f(''), body);
    family = {...?family, ...Map<String, dynamic>.from(res as Map)};
    month = currentPeriod;
    revision++;
    notifyListeners();
  }

  Future<void> clearFamily() async {
    family = null;
    _memberFilterSet = false;
    notes = {};
    api.familyId = null;
    await _prefs.remove('family_id');
    _loadLookLocal();
    notifyListeners();
  }

  void setMonth(DateTime m) {
    month = DateTime(m.year, m.month);
    notifyListeners();
  }

  /// Gọi sau mỗi thao tác ghi dữ liệu.
  void changed() {
    revision++;
    notifyListeners();
  }
}
