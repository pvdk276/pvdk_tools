import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Client tối giản cho giao thức Pusher Channels v7 (dùng được cả với Laravel Reverb): một kết nối,
/// một kênh presence, gửi / nhận client event. Tự kết nối lại khi rớt mạng.
class PusherChannel {
  PusherChannel({
    required this.connectInfo,
    required this.authorize,
    required this.onEvent,
    required this.onChanged,
    this.onDenied,
  });

  /// Thông tin máy chủ {key, host, port, tls}.
  final Future<Map<String, dynamic>> Function() connectInfo;

  /// Ký quyền vào kênh cho socket_id: {channel, auth, channel_data}.
  final Future<Map<String, dynamic>> Function(String socketId) authorize;

  /// `from`: mã máy gửi trong kênh, do Pusher gắn vào nên máy gửi không giả được.
  final void Function(String event, String data, String? from) onEvent;

  /// Trạng thái kết nối hoặc danh sách máy trong kênh thay đổi.
  final VoidCallback onChanged;

  /// Lỗi không tự hết (chưa cấu hình, không có quyền…); vẫn tiếp tục thử lại chậm.
  final void Function(String message)? onDenied;

  WebSocket? _ws;
  Timer? _retry;
  Timer? _idle;
  int _attempt = 0;
  bool _closed = false;
  String? _channel;
  bool joined = false;

  /// Các máy đang ở trong kênh: user_id → user_info.
  Map<String, Map<String, dynamic>> members = {};

  Future<void> connect() async {
    if (_closed) return;
    try {
      final info = await connectInfo();
      final uri = Uri(
        scheme: info['tls'] == false ? 'ws' : 'wss',
        host: info['host'] as String,
        port: info['port'] as int,
        path: '/app/${info['key']}',
        queryParameters: {'protocol': '7', 'client': 'kp-browser', 'version': '1.0'},
      );
      final ws = await WebSocket.connect(uri.toString()).timeout(const Duration(seconds: 12));
      if (_closed) {
        unawaited(ws.close());
        return;
      }
      _ws = ws;
      _keepAlive();
      ws.listen(
        (raw) => _handle(ws, raw),
        onDone: () => _dropped(ws),
        onError: (_) => _dropped(ws),
        cancelOnError: true,
      );
    } catch (e) {
      onDenied?.call('$e');
      _schedule();
    }
  }

  void send(String event, String data) {
    if (!joined) return;
    _raw({'event': event, 'channel': _channel, 'data': data});
  }

  Future<void> close() async {
    _closed = true;
    _retry?.cancel();
    _idle?.cancel();
    joined = false;
    members = {};
    await _ws?.close();
  }

  void _raw(Map<String, Object?> m) => _ws?.add(jsonEncode(m));

  Future<void> _handle(WebSocket ws, dynamic raw) async {
    if (ws != _ws) return;
    _keepAlive();
    final m = jsonDecode(raw as String) as Map<String, dynamic>;
    final event = m['event'] as String? ?? '';
    // Sự kiện hệ thống có data là chuỗi JSON lồng bên trong.
    Map<String, dynamic> data() {
      final d = m['data'];
      final v = d is String && d.isNotEmpty ? jsonDecode(d) : d;
      return v is Map<String, dynamic> ? v : const {};
    }

    switch (event) {
      case 'pusher:connection_established':
        try {
          final a = await authorize(data()['socket_id'] as String);
          if (ws != _ws) return;
          _channel = a['channel'] as String;
          _raw({
            'event': 'pusher:subscribe',
            'data': {'channel': _channel, 'auth': a['auth'], 'channel_data': a['channel_data']},
          });
        } catch (e) {
          onDenied?.call('$e');
          unawaited(ws.close());
        }
      case 'pusher_internal:subscription_succeeded':
        final presence = data()['presence'] as Map? ?? const {};
        final info = presence['hash'];
        members = {
          for (final id in presence['ids'] as List? ?? const []) '$id': _info(info is Map ? info['$id'] : null),
        };
        joined = true;
        _attempt = 0;
        onChanged();
      case 'pusher_internal:member_added':
        final d = data();
        members = {...members, '${d['user_id']}': _info(d['user_info'])};
        onChanged();
      case 'pusher_internal:member_removed':
        members = {...members}..remove('${data()['user_id']}');
        onChanged();
      case 'pusher:ping':
        _raw({'event': 'pusher:pong', 'data': {}});
      case 'pusher:error' || 'pusher:subscription_error' || 'pusher_internal:subscription_error':
        final d = data();
        debugPrint('Pusher: $event $d');
        final message = '${d['message'] ?? d['error'] ?? event}';
        // Kết nối vẫn sống nhưng mọi lệnh bị từ chối (Pusher có thể không kèm mã lỗi).
        if (message.contains('enable this feature')) {
          onDenied?.call('Pusher chưa bật "Enable client events" (App Settings trên dashboard.pusher.com).');
        } else if (!joined) {
          onDenied?.call('Pusher: $message');
        }
      default:
        final d = m['data'];
        // `chat`: do máy chủ gửi, máy khác trong kênh không gửi được sự kiện tên này.
        if ((event.startsWith('client-') || event == 'chat') && d is String) onEvent(event, d, m['user_id'] as String?);
    }
  }

  static Map<String, dynamic> _info(Object? v) => v is Map<String, dynamic> ? v : const {};

  /// Im lặng 45 giây thì ping; thêm 15 giây không trả lời coi như rớt.
  void _keepAlive() {
    _idle?.cancel();
    _idle = Timer(const Duration(seconds: 45), () {
      _raw({'event': 'pusher:ping', 'data': {}});
      _idle = Timer(const Duration(seconds: 15), () {
        final ws = _ws;
        if (ws != null) _dropped(ws);
      });
    });
  }

  void _dropped(WebSocket ws) {
    if (ws != _ws) return;
    _ws = null;
    _idle?.cancel();
    unawaited(ws.close());
    joined = false;
    members = {};
    if (_closed) return;
    onChanged();
    _schedule();
  }

  void _schedule() {
    if (_closed) return;
    _retry?.cancel();
    final wait = [1, 2, 5, 10, 20, 30][_attempt.clamp(0, 5)];
    _attempt++;
    _retry = Timer(Duration(seconds: wait), connect);
  }
}
