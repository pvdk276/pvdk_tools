import 'dart:async';

import 'package:flutter/widgets.dart';

import '../core/account.dart';
import '../core/api.dart';
import '../core/store.dart';
import 'link.dart';
import 'tv_device.dart';

/// Phía điện thoại: chọn TV cùng tài khoản và gửi lệnh điều khiển.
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
  int _nextId = 0;
  final _waiting = <int, Completer<String?>>{};

  bool get connected => state != null;
  bool get locked => state?['locked'] == true;
  bool get hasPasscode => state?['passcode'] == true;
  String get url => state?['url'] as String? ?? '';
  String get title => state?['title'] as String? ?? '';
  Map<String, dynamic>? get input => state?['input'] as Map<String, dynamic>?;

  void start() {
    WidgetsBinding.instance.addObserver(this);
    Account.instance.addListener(() {
      if (!Account.instance.loggedIn) {
        devices = [];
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

  /// Nối lại TV dùng gần nhất (hoặc TV duy nhất). false: cần người dùng chọn / thêm TV.
  Future<bool> ensure() async {
    if (_link != null) return true;
    await refresh();
    final last = prefs.getString('tv_last');
    final d = devices.where((d) => d.uid == last).firstOrNull ?? (devices.length == 1 ? devices.first : null);
    if (d == null) return false;
    connect(d);
    return true;
  }

  void connect(TvDevice d) {
    _close();
    device = d;
    error = null;
    unawaited(prefs.setString('tv_last', d.uid));
    _link = RemoteLink(
      uid: d.uid,
      secret: d.secret,
      isTv: false,
      onMessage: _onMessage,
      onChanged: _onChanged,
      onError: (m) {
        error = m;
        notifyListeners();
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
    if (online && !_wasOnline) _link?.send({'t': 'hello'});
    if (!online) state = null;
    _wasOnline = online;
    notifyListeners();
  }

  void _onMessage(Map<String, dynamic> m) {
    switch (m['t']) {
      case 'state':
        state = m;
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
