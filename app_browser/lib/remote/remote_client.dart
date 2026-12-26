import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';

import '../core/account.dart';
import '../core/api.dart';
import '../core/store.dart';
import 'link.dart';
import 'tv_device.dart';

/// Phía điện thoại: chọn TV (của mình hoặc của gia đình) và gửi lệnh điều khiển.
class RemoteClient extends ChangeNotifier with WidgetsBindingObserver {
  RemoteClient._();

  static final instance = RemoteClient._();

  List<TvDevice> devices = [];
  TvDevice? device;

  /// Trạng thái TV gửi về; null khi chưa kết nối được.
  Map<String, dynamic>? state;
  String? error;
  RemoteLink? _link;
  bool _wasOnline = false;
  Timer? _stale;

  /// Nhớ TV đang dùng để lần sau nối ngay; mỗi lần nối được thì tính lại từ đầu.
  static const _keep = Duration(days: 30);
  int _nextId = 0;
  final _waiting = <int, Completer<String?>>{};

  bool get connected => state != null;
  bool get locked => state?['locked'] == true;
  bool get hasPasscode => state?['passcode'] == true;
  String get url => state?['url'] as String? ?? '';
  String get title => state?['title'] as String? ?? '';

  /// Phim đang mở trên TV; null khi trang không có video.
  Map<String, dynamic>? get media => state?['media'] as Map<String, dynamic>?;
  bool get cinema => state?['fullscreen'] == true || media?['cin'] == true;
  bool get playing => media?['play'] == true;
  DateTime _stateAt = DateTime(2000);

  /// Giây, tự tính tiếp giữa hai lần TV báo.
  double get mediaPosition {
    final m = media;
    if (m == null) return 0;
    final pos = (m['pos'] as num?)?.toDouble() ?? 0;
    if (m['play'] != true) return pos;
    return pos + DateTime.now().difference(_stateAt).inMilliseconds / 1000 * ((m['rate'] as num?)?.toDouble() ?? 1);
  }

  Map<String, dynamic>? get input => state?['input'] as Map<String, dynamic>?;

  void start() {
    WidgetsBinding.instance.addObserver(this);
    Account.instance.addListener(() {
      if (!Account.instance.loggedIn) {
        devices = [];
        unawaited(_forget());
        unawaited(disconnect());
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Ra nền thì ngắt (hệ điều hành cũng sẽ cắt), quay lại thì nối tiếp TV đang chọn.
    if (state == AppLifecycleState.paused) {
      _close();
    } else if (state == AppLifecycleState.resumed && device != null && _link == null) {
      connect(device!);
    }
  }

  Future<void> refresh() async {
    final res = await Api.instance.get('browser/devices');
    devices = [for (final d in res['devices'] as List) TvDevice.fromJson(d as Map<String, dynamic>)];
    notifyListeners();
  }

  /// Nối lại TV đã dùng trong 30 ngày qua, hoặc TV duy nhất nếu chưa dùng TV nào.
  /// false: cần người dùng chọn / thêm TV.
  Future<bool> ensure() async {
    if (_link != null) return true;
    final raw = prefs.getString('tv_saved');
    if (raw != null) {
      final saved = jsonDecode(raw) as Map<String, dynamic>;
      final age = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(saved['at'] as int));
      if (age < _keep) {
        connect(TvDevice.fromJson(saved['tv'] as Map<String, dynamic>));
        unawaited(_verify());
        return true;
      }
      await _forget();
      await refresh();
      return false;
    }
    await refresh();
    if (devices.length != 1) return false;
    connect(devices.first);
    return true;
  }

  Future<void> _remember(TvDevice d) =>
      prefs.setString('tv_saved', jsonEncode({'at': DateTime.now().millisecondsSinceEpoch, 'tv': d}));

  Future<void> _forget() => prefs.remove('tv_saved');

  /// Đối chiếu TV đang chọn với máy chủ: TV đổi khóa thì nối lại bằng khóa mới, mất quyền thì ngắt.
  Future<void> _verify() async {
    try {
      await refresh();
    } catch (_) {
      return;
    }
    final d = device;
    if (d == null) return;
    final fresh = devices.where((x) => x.uid == d.uid).firstOrNull;
    if (fresh == null) {
      await _forget();
      await disconnect();
      error = '${d.name} đã đăng xuất hoặc không còn chia sẻ với bạn';
      notifyListeners();
    } else if (fresh.secret != d.secret) {
      connect(fresh);
    } else {
      device = fresh;
      notifyListeners();
    }
  }

  /// Chủ TV cho gia đình [familyId] điều khiển; null = chỉ mình.
  Future<void> share(TvDevice d, int? familyId) async {
    await Api.instance.put('browser/devices/${d.uid}/family', {'family_id': familyId});
    // TV đang nối đổi khóa ngay nếu có người mất quyền; TV khác tự đổi trong vòng 5 phút.
    if (device?.uid == d.uid) send('settings');
    await refresh();
  }

  void connect(TvDevice d) {
    _close();
    device = d;
    error = null;
    unawaited(_remember(d));
    _link = RemoteLink(
      uid: d.uid,
      secret: d.secret,
      isTv: false,
      onMessage: _onMessage,
      onChanged: _onChanged,
      onError: (m) {
        error = m;
        notifyListeners();
        unawaited(_verify());
      },
    );
    notifyListeners();
  }

  Future<void> disconnect() async {
    _close();
    device = null;
    notifyListeners();
  }

  void _close() {
    _stale?.cancel();
    unawaited(_link?.close());
    _link = null;
    _wasOnline = false;
    state = null;
    for (final c in _waiting.values) {
      c.complete('Mất kết nối với TV');
    }
    _waiting.clear();
    notifyListeners();
  }

  void _onChanged() {
    final online = _link?.peerOnline ?? false;
    if (_link?.joined ?? false) error = null;
    if (online && !_wasOnline) {
      _link?.send({'t': 'hello'});
      // TV có mặt mà không trả lời đọc được: có thể TV vừa đổi khóa.
      _stale?.cancel();
      _stale = Timer(const Duration(seconds: 4), () {
        if (_link != null && state == null) unawaited(_verify());
      });
    }
    if (!online) state = null;
    _wasOnline = online;
    notifyListeners();
  }

  void _onMessage(Map<String, dynamic> m, bool _) {
    switch (m['t']) {
      case 'state':
        if (state == null && device != null) unawaited(_remember(device!));
        state = m;
        _stateAt = DateTime.now();
        notifyListeners();
      case 'result':
        _waiting.remove(m['id'])?.complete(m['error'] as String?);
    }
  }

  void send(String type, [Map<String, Object?> args = const {}]) => _link?.send({'t': type, ...args});

  void open(String url) => send('open', {'url': url});

  /// Lệnh cần trả lời (mở khóa, đổi mã). Trả lỗi hoặc null.
  Future<String?> ask(String type, Map<String, Object?> args) {
    if (!connected) return Future.value('Chưa kết nối TV');
    // Nhiều điện thoại cùng điều khiển: số ngẫu nhiên theo máy để không nhận nhầm trả lời.
    final id = DateTime.now().microsecondsSinceEpoch + _nextId++;
    final c = Completer<String?>();
    _waiting[id] = c;
    send(type, {...args, 'id': id});
    return c.future.timeout(
      const Duration(seconds: 12),
      onTimeout: () {
        _waiting.remove(id);
        return 'TV không trả lời';
      },
    );
  }

  /// Nhập mã 6 số hiện trên TV. Trả tên TV.
  Future<String> approve(String code) async {
    final res = await Api.instance.post('browser/pair/approve', {'code': code});
    return res['device_name'] as String;
  }

  Future<void> remove(TvDevice d) async {
    if (device?.uid == d.uid) {
      await _forget();
      send('signout');
      // Để lô lệnh cuối kịp đi trước khi ngắt.
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await disconnect();
    }
    try {
      await Api.instance.delete('browser/devices/${d.uid}');
    } on ApiException catch (e) {
      // 404: TV đã tự gỡ khi nhận lệnh đăng xuất ở trên.
      if (e.status != 404) rethrow;
    }
    await refresh();
  }
}
