import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

import '../core/api.dart';
import 'pusher.dart';

const tvMember = 'tv';

String randomId([int bytes = 12]) {
  final r = Random.secure();
  return base64Url.encode(List.generate(bytes, (_) => r.nextInt(256))).replaceAll('=', '');
}

/// Kênh điều khiển giữa TV và điện thoại qua Pusher.
///
/// - Nội dung mã hóa AES-256-GCM bằng khóa chung của TV (nhận qua tài khoản): Pusher không đọc được
///   địa chỉ web hay mật khẩu gõ từ điện thoại.
/// - Pusher giới hạn 10 client event / giây mỗi máy: lệnh được gộp thành lô, tối đa ~8 lô / giây.
/// - Chống phát lại: mỗi phiên gửi có số thứ tự tăng dần và gắn với [epoch] TV sinh mỗi lần mở app.
class RemoteLink {
  RemoteLink({
    required this.uid,
    required String secret,
    required this.isTv,
    required this.onMessage,
    required this.onChanged,
    this.onError,
  }) : _key = SecretKey(base64Decode(secret)),
       epoch = isTv ? randomId() : null {
    _pusher = PusherChannel(
      connectInfo: () => Api.instance.get('browser/realtime'),
      authorize: (socketId) => Api.instance.post('browser/realtime/auth', {
        'socket_id': socketId,
        'uid': uid,
        'client_id': isTv ? tvMember : _session,
      }),
      onEvent: (event, data, from) {
        if (event == (isTv ? 'client-cmd' : 'client-tv')) {
          _rx = _rx.then((_) => _receive(data, from));
        }
      },
      onChanged: onChanged,
      onDenied: onError,
    );
    unawaited(_pusher.connect());
  }

  static const _gap = Duration(milliseconds: 125);
  static final _aes = AesGcm.with256bits();

  final String uid;
  final bool isTv;

  /// `owner`: lệnh từ chủ TV, không phải người khác trong gia đình (máy chủ gắn tiền tố `family:` cho họ).
  final void Function(Map<String, dynamic> message, bool owner) onMessage;
  final VoidCallback onChanged;
  final void Function(String message)? onError;

  final SecretKey _key;
  final _session = randomId();
  final _seen = <String, int>{};
  late final PusherChannel _pusher;
  String? epoch;
  int _seq = 0;
  List<Map<String, Object?>> _queue = [];
  Timer? _timer;
  DateTime _lastSent = DateTime(2000);
  Future<void> _rx = Future.value();
  Future<void> _tx = Future.value();
  bool _closed = false;

  bool get joined => _pusher.joined;

  /// Có TV (với điện thoại) / có ít nhất một điện thoại (với TV) đang trong kênh.
  bool get peerOnline => joined && (isTv ? _pusher.members.length > 1 : _pusher.members.containsKey(tvMember));

  /// Xếp lệnh vào lô kế tiếp. Các lệnh "move" / "scroll" liền nhau được cộng dồn; "state" và "text" chỉ giữ bản cuối.
  void send(Map<String, Object?> m) {
    if (_closed || !joined) return;
    final last = _queue.lastOrNull;
    if (last != null && last['t'] == m['t']) {
      switch (m['t']) {
        case 'move' || 'scroll':
          last['x'] = (last['x'] as double) + (m['x'] as double);
          last['y'] = (last['y'] as double) + (m['y'] as double);
          return;
        case 'text' || 'state':
          _queue.removeLast();
      }
    }
    _queue.add(m);
    if (_timer != null) return;
    final wait = _gap - DateTime.now().difference(_lastSent);
    _timer = Timer(wait.isNegative ? Duration.zero : wait, _flush);
  }

  void _flush() {
    _timer = null;
    _lastSent = DateTime.now();
    final batch = _queue;
    _queue = [];
    if (batch.isEmpty) return;
    final body = jsonEncode({'s': _session, 'n': ++_seq, 'e': epoch, 'c': batch});
    _tx = _tx.then((_) async {
      final box = await _aes.encrypt(utf8.encode(body), secretKey: _key, aad: _aad(isTv));
      if (!_closed) {
        _pusher.send(isTv ? 'client-tv' : 'client-cmd', base64Encode(box.concatenation()));
      }
    });
  }

  /// Gắn kênh + chiều gửi vào dữ liệu xác thực: không thể lấy gói của TV gửi ngược lại làm lệnh.
  List<int> _aad(bool fromTv) => utf8.encode('$uid|${fromTv ? 'tv' : 'cmd'}');

  Future<void> _receive(String data, String? from) async {
    if (_closed) return;
    try {
      final box = SecretBox.fromConcatenation(base64Decode(data), nonceLength: 12, macLength: 16);
      final m =
          jsonDecode(utf8.decode(await _aes.decrypt(box, secretKey: _key, aad: _aad(!isTv)))) as Map<String, dynamic>;
      final session = m['s'] as String;
      final seq = m['n'] as int;
      if (seq <= (_seen[session] ?? 0)) return;
      _seen[session] = seq;
      final stale = isTv && m['e'] != epoch;
      if (!isTv) epoch = m['e'] as String?;
      for (final c in m['c'] as List) {
        final cmd = c as Map<String, dynamic>;
        // Điện thoại chưa biết phiên của TV: chỉ được chào để TV gửi trạng thái (kèm phiên) về.
        if (stale && cmd['t'] != 'hello') continue;
        if (!_closed) onMessage(cmd, from != null && !from.startsWith('family:'));
      }
    } catch (e) {
      debugPrint('RemoteLink: bỏ qua gói không hợp lệ ($e)');
    }
  }

  Future<void> close() async {
    _closed = true;
    _timer?.cancel();
    await _pusher.close();
  }
}
