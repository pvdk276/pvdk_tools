import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:path_provider/path_provider.dart';

import '../core/account.dart';
import '../core/api.dart';
import '../core/files.dart';
import '../core/keep_awake.dart';
import '../core/native.dart';
import '../core/passcode.dart';
import '../core/urls.dart';
import '../remote/link.dart';
import '../remote/pusher.dart';
import '../widgets/common.dart';
import 'received_files.dart';
import 'relay.dart';

/// Máy khác cùng tài khoản đang mở app.
class SharePeer {
  const SharePeer(this.id, this.name, this.tv);

  final String id;
  final String name;
  final bool tv;
}

class SharedFile {
  SharedFile(this.name, this.size, {this.path});

  final String name;
  final int size;

  /// Bên gửi: tệp nguồn. Bên nhận: tệp tạm, rồi là vị trí đã lưu (content:// trên Android).
  String? path;
}

enum TransferState { waiting, connecting, active, done, failed, canceled }

/// Một lượt gửi hoặc nhận (có thể gồm nhiều tệp).
class Transfer {
  Transfer(this.id, this.peer, this.files, {required this.incoming});

  final String id;
  final SharePeer peer;
  final List<SharedFile> files;
  final bool incoming;
  TransferState state = TransferState.waiting;
  String? error;
  int transferred = 0;

  late final int total = files.fold(0, (a, f) => a + f.size);
  double get progress => total == 0 ? 0 : transferred / total;
  bool get running =>
      state == TransferState.waiting || state == TransferState.connecting || state == TransferState.active;

  RTCPeerConnection? _pc;
  RTCDataChannel? _dc;
  RandomAccessFile? _out;
  int _index = -1;
  int _received = 0;
  bool _remoteSet = false;
  final _candidates = <RTCIceCandidate>[];
  final _answer = Completer<String?>();
  final _opened = Completer<bool>();

  /// Khác null: hai máy không nối thẳng được, tệp đi qua máy chủ.
  Relay? _relay;
  bool get viaServer => _relay != null;

  /// Bên nhận đã lưu xong: kết nối đóng lại là bình thường.
  bool _finished = false;
  final _saved = Completer<void>();
}

/// Gửi tệp trực tiếp giữa các máy cùng tài khoản bằng WebRTC (mã hóa DTLS).
///
/// Pusher chỉ chở phần bắt tay (đã mã hóa bằng khóa của tài khoản). Không nối thẳng được (thường do khác mạng)
/// thì tệp tự chuyển qua backend_tools, xem [Relay].
class ShareService extends ChangeNotifier {
  ShareService._();

  static final instance = ShareService._();

  static const _chunk = 16 * 1024;
  static const _maxBuffered = 1024 * 1024;
  static const _directTimeout = Duration(seconds: 15);
  static final _aes = AesGcm.with256bits();

  final transfers = <Transfer>[];
  List<SharePeer> peers = [];
  String? error;

  /// Mở màn Gửi tệp khi bắt đầu nhận (điện thoại).
  VoidCallback? onIncoming;

  /// TV: vừa nhận xong các tệp này.
  void Function(List<String> paths)? onReceived;

  /// Kênh này cũng chở tín hiệu tin nhắn mới (xem ChatService), khỏi mở thêm kết nối.
  void Function(String data)? onChat;
  VoidCallback? onJoined;
  bool _wasJoined = false;

  final _me = randomId();
  final _asked = <String>{};
  PusherChannel? _channel;
  SecretKey? _key;
  List<Object?> _ice = const [];
  Future<void> _rx = Future.value();
  Future<void> _tx = Future.value();

  void start() {
    Account.instance.addListener(_sync);
    _sync();
  }

  void _sync() {
    if (Account.instance.loggedIn) {
      if (_channel != null) return;
      final c = _channel = PusherChannel(
        connectInfo: () async {
          final info = await Api.instance.get('browser/share');
          _key = SecretKey(base64Decode(info['secret'] as String));
          _ice = info['ice_servers'] as List;
          return info;
        },
        authorize: (socketId) => Api.instance.post('browser/share/auth', {
          'socket_id': socketId,
          'client_id': _me,
          'name': clip(Native.deviceName, 100),
          'tv': Native.isTv,
        }),
        onEvent: (event, data, _) {
          if (event == 'client-share') _rx = _rx.then((_) => _receive(data));
          if (event == 'chat') onChat?.call(data);
        },
        onChanged: _onMembers,
        onDenied: (m) {
          error = m;
          notifyListeners();
        },
      );
      unawaited(c.connect());
    } else if (_channel != null) {
      unawaited(_channel!.close());
      _channel = null;
      _wasJoined = false;
      _key = null;
      for (final t in transfers.where((t) => t.running).toList()) {
        _end(t, TransferState.canceled);
      }
      transfers.clear();
      peers = [];
      notifyListeners();
    }
  }

  void _onMembers() {
    final joined = _channel?.joined ?? false;
    if (joined) error = null;
    if (joined && !_wasJoined) onJoined?.call();
    _wasJoined = joined;
    peers = [
      for (final e in (_channel?.members ?? const <String, Map<String, dynamic>>{}).entries)
        if (e.key != _me) SharePeer(e.key, '${e.value['name'] ?? 'Thiết bị'}', e.value['tv'] == true),
    ];
    notifyListeners();
  }

  // ---- Tin nhắn bắt tay ----

  void _signal(Transfer t, String type, [Map<String, Object?> args = const {}]) {
    final key = _key;
    final channel = _channel;
    if (key == null || channel == null) return;
    final body = jsonEncode({'to': t.peer.id, 'from': _me, 'id': t.id, 't': type, ...args});
    _tx = _tx.then((_) async {
      final box = await _aes.encrypt(utf8.encode(body), secretKey: key, aad: utf8.encode('share'));
      channel.send('client-share', base64Encode(box.concatenation()));
      // Giới hạn 10 client event / giây của Pusher.
      await Future<void>.delayed(const Duration(milliseconds: 110));
    });
  }

  Future<void> _receive(String data) async {
    final key = _key;
    if (key == null) return;
    try {
      final box = SecretBox.fromConcatenation(base64Decode(data), nonceLength: 12, macLength: 16);
      final m = jsonDecode(
        utf8.decode(await _aes.decrypt(box, secretKey: key, aad: utf8.encode('share'))),
      ) as Map<String, dynamic>;
      if (m['to'] != _me) return;
      if (m['t'] == 'ask') {
        _onAsk(m);
        return;
      }
      final t = transfers.where((t) => t.id == m['id'] && t.peer.id == m['from'] && t.running).firstOrNull;
      if (t == null) return;
      switch (m['t']) {
        case 'accept' when !t.incoming:
          if (!t._answer.isCompleted) t._answer.complete(null);
        case 'reject' when !t.incoming:
          if (!t._answer.isCompleted) t._answer.complete('${m['reason'] ?? 'Bên nhận từ chối'}');
        case 'offer' when t.incoming && t.state == TransferState.connecting && t._pc == null:
          await _answerOffer(t, '${m['sdp']}');
        case 'answer' when !t.incoming:
          await _setRemote(t, RTCSessionDescription('${m['sdp']}', 'answer'));
        case 'ice':
          final c = RTCIceCandidate(m['c'] as String?, m['mid'] as String?, m['line'] as int?);
          t._remoteSet ? await t._pc?.addCandidate(c) : t._candidates.add(c);
        case 'relay' when t.incoming && t._relay == null && t.transferred == 0:
          unawaited(_receiveRelay(t, base64Decode('${m['key']}')));
        case 'saved' when !t.incoming:
          if (!t._saved.isCompleted) t._saved.complete();
        case 'cancel':
          _end(t, TransferState.canceled, 'Bên kia đã hủy');
      }
    } catch (e) {
      debugPrint('ShareService: $e');
    }
  }

  Future<RTCPeerConnection> _connect(Transfer t) async {
    final pc = t._pc = await createPeerConnection({'iceServers': _ice});
    pc.onIceCandidate = (c) {
      if (c.candidate?.isNotEmpty ?? false) {
        _signal(t, 'ice', {'c': c.candidate, 'mid': c.sdpMid, 'line': c.sdpMLineIndex});
      }
    };
    pc.onConnectionState = (s) {
      if (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        _lost(t);
      }
    };
    return pc;
  }

  /// Kết nối trực tiếp đứt. Chưa kịp gửi gì thì chuyển qua máy chủ thay vì báo lỗi.
  void _lost(Transfer t) {
    if (t._relay != null || t._finished) return;
    if (t.state == TransferState.connecting) {
      if (!t._opened.isCompleted) t._opened.complete(false);
      return;
    }
    _end(t, TransferState.failed, 'Mất kết nối giữa hai máy');
  }

  Future<void> _closeDirect(Transfer t) async {
    final dc = t._dc;
    final pc = t._pc;
    t._dc = null;
    t._pc = null;
    await dc?.close();
    await pc?.close();
    await pc?.dispose();
  }

  Future<void> _setRemote(Transfer t, RTCSessionDescription d) async {
    await t._pc?.setRemoteDescription(d);
    t._remoteSet = true;
    for (final c in t._candidates) {
      await t._pc?.addCandidate(c);
    }
    t._candidates.clear();
  }

  // ---- Gửi ----

  Future<void> send(SharePeer peer, List<SharedFile> files) async {
    if (files.isEmpty) return;
    final t = Transfer(randomId(), peer, files, incoming: false);
    transfers.insert(0, t);
    _update();
    _signal(t, 'ask', {
      'files': [
        for (final f in files) {'name': clip(f.name, 120), 'size': f.size},
      ],
    });
    try {
      final refused = await t._answer.future.timeout(
        const Duration(seconds: 60),
        onTimeout: () => throw const _ShareError('Bên nhận không trả lời'),
      );
      if (refused != null) throw _ShareError(refused);
      t.state = TransferState.connecting;
      _update();
      final dc = await _openDirect(t);
      if (!t.running) return;
      if (dc != null) {
        t.state = TransferState.active;
        _update();
        await _sendFiles(t, dc);
      } else {
        await _sendRelay(t);
      }
      if (!t.running) return;
      // Đợi bên nhận ghi xong (chép vào Download) rồi mới báo hoàn tất.
      await t._saved.future.timeout(
        const Duration(minutes: 5),
        onTimeout: () => throw const _ShareError('Bên nhận không xác nhận đã lưu tệp'),
      );
      _end(t, TransferState.done);
    } catch (e) {
      if (!t.running) return;
      _signal(t, 'cancel');
      _end(t, TransferState.failed, _message(e, 'Không gửi được tệp'));
    }
  }

  static String _message(Object e, String other) => switch (e) {
    _ShareError() => e.message,
    ApiException() => e.message,
    _ => other,
  };

  /// Nối thẳng tới máy nhận; null nếu không được.
  Future<RTCDataChannel?> _openDirect(Transfer t) async {
    try {
      final pc = await _connect(t);
      final dc = t._dc = await pc.createDataChannel('files', RTCDataChannelInit());
      dc
        ..onDataChannelState = (s) {
          if (s == RTCDataChannelState.RTCDataChannelOpen && !t._opened.isCompleted) t._opened.complete(true);
          if (s == RTCDataChannelState.RTCDataChannelClosed) _lost(t);
        }
        ..onMessage = (m) {
          if (!m.isBinary && m.text == 'saved' && !t._saved.isCompleted) t._saved.complete();
        };
      final offer = await pc.createOffer();
      await pc.setLocalDescription(offer);
      _signal(t, 'offer', {'sdp': offer.sdp});
      return await t._opened.future.timeout(_directTimeout, onTimeout: () => false) ? dc : null;
    } catch (e) {
      debugPrint('ShareService: không nối trực tiếp được, $e');
      return null;
    }
  }

  // ---- Qua máy chủ ----

  Future<void> _sendRelay(Transfer t) async {
    final key = Relay.newKey();
    final relay = t._relay = Relay(t.id, key, running: () => t.running);
    t.state = TransferState.active;
    _update();
    await _closeDirect(t);
    _signal(t, 'relay', {'key': base64Encode(key)});
    // Các tệp nối liền nhau; bên nhận tách theo dung lượng đã báo khi hỏi.
    Stream<List<int>> all() async* {
      for (final f in t.files) {
        yield* File(f.path!).openRead(0, f.size);
      }
    }

    await relay.upload(all(), (n) {
      t.transferred += n;
      _progress();
    });
  }

  Future<void> _receiveRelay(Transfer t, List<int> key) async {
    final relay = t._relay = Relay(t.id, key, running: () => t.running);
    t.state = TransferState.active;
    _update();
    try {
      await _closeDirect(t);
      // Kênh trực tiếp có thể vừa kịp mở tệp đầu tiên: làm lại từ đầu.
      t._out?.closeSync();
      t._out = null;
      t._index = -1;
      await relay.download(t.total, (data) {
        var at = 0;
        while (at < data.length) {
          if (t._index < 0 || t._received == t.files[t._index].size) _nextFile(t);
          final left = t.files[t._index].size - t._received;
          final n = left < data.length - at ? left : data.length - at;
          _write(t, Uint8List.sublistView(data, at, at + n));
          at += n;
        }
      });
      if (!t.running) return;
      // Tệp rỗng ở cuối không có dữ liệu nào kéo theo.
      while (t._index < t.files.length - 1) {
        _nextFile(t);
      }
      _closeFile(t);
      await _save(t);
    } catch (e) {
      if (!t.running) return;
      _signal(t, 'cancel');
      _end(t, TransferState.failed, _message(e, 'Không nhận được tệp'));
    }
  }

  Future<void> _sendFiles(Transfer t, RTCDataChannel dc) async {
    for (final (i, f) in t.files.indexed) {
      await dc.send(RTCDataChannelMessage(jsonEncode({'file': i})));
      await for (final block in File(f.path!).openRead()) {
        final data = block is Uint8List ? block : Uint8List.fromList(block);
        for (var at = 0; at < data.length; at += _chunk) {
          if (!t.running) return;
          final end = at + _chunk < data.length ? at + _chunk : data.length;
          await dc.send(RTCDataChannelMessage.fromBinary(Uint8List.sublistView(data, at, end)));
          t.transferred += end - at;
        }
        // Không đẩy nhanh hơn mạng: chờ bộ đệm vơi rồi mới đọc tiếp.
        while (t.running && await dc.getBufferedAmount() > _maxBuffered) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        _progress();
      }
    }
    await dc.send(RTCDataChannelMessage(jsonEncode({'end': true})));
  }

  // ---- Nhận ----

  void _onAsk(Map<String, dynamic> m) {
    final id = '${m['id']}';
    final peer = peers.where((p) => p.id == m['from']).firstOrNull;
    if (peer == null || !_asked.add(id)) return;
    final files = [
      for (final f in m['files'] as List) SharedFile(safeFileName('${(f as Map)['name']}'), f['size'] as int),
    ];
    if (files.isEmpty || files.length > 200 || files.any((f) => f.size < 0)) return;
    final t = Transfer(id, peer, files, incoming: true);
    if (Passcode.instance.locked) {
      _signal(t, 'reject', {'reason': 'Máy nhận đang khóa'});
      return;
    }
    transfers.insert(0, t);
    _update();
    unawaited(_accept(t));
  }

  Future<void> _accept(Transfer t) async {
    // TV cùng tài khoản nhận luôn để không phải thao tác; điện thoại thì hỏi.
    final ok =
        Native.isTv ||
        await confirmDialog(
          'Nhận tệp?',
          '${t.peer.name} muốn gửi ${t.files.length == 1 ? t.files.first.name : '${t.files.length} tệp'} (${formatSize(t.total)}).',
          ok: 'Nhận',
        );
    if (!t.running) {
      if (ok) toast('Bên gửi đã hủy');
      return;
    }
    if (!ok) {
      _signal(t, 'reject');
      _end(t, TransferState.canceled, 'Đã từ chối');
      return;
    }
    t.state = TransferState.connecting;
    _update();
    _signal(t, 'accept');
    if (!Native.isTv) onIncoming?.call();
    Timer(const Duration(seconds: 60), () {
      if (t.state == TransferState.connecting) {
        _end(t, TransferState.failed, 'Không kết nối được với bên gửi');
      }
    });
  }

  Future<void> _answerOffer(Transfer t, String sdp) async {
    final pc = await _connect(t);
    pc.onDataChannel = (dc) {
      if (t._relay != null || !t.running) return;
      t._dc = dc;
      t.state = TransferState.active;
      _update();
      dc
        ..onDataChannelState = (s) {
          if (s == RTCDataChannelState.RTCDataChannelClosed) _lost(t);
        }
        ..onMessage = (m) => _onData(t, m);
    };
    await _setRemote(t, RTCSessionDescription(sdp, 'offer'));
    final answer = await pc.createAnswer();
    await pc.setLocalDescription(answer);
    _signal(t, 'answer', {'sdp': answer.sdp});
  }

  /// Ghi đồng bộ để giữ đúng thứ tự khối và không dồn dữ liệu trong RAM.
  void _onData(Transfer t, RTCDataChannelMessage m) {
    if (t.state != TransferState.active || t._relay != null) return;
    try {
      if (m.isBinary) {
        _write(t, m.binary);
        return;
      }
      final j = jsonDecode(m.text) as Map<String, dynamic>;
      if (j['end'] == true) {
        _closeFile(t);
        if (t._index != t.files.length - 1) throw const _ShareError('Thiếu tệp');
        unawaited(_save(t));
      } else {
        if (j['file'] != t._index + 1) throw const _ShareError('Dữ liệu không hợp lệ');
        _nextFile(t);
      }
    } catch (e) {
      _signal(t, 'cancel');
      _end(t, TransferState.failed, e is _ShareError ? e.message : 'Không ghi được tệp (có thể máy đã đầy bộ nhớ)');
    }
  }

  void _nextFile(Transfer t) {
    _closeFile(t);
    if (t._index + 1 >= t.files.length) throw const _ShareError('Dữ liệu không hợp lệ');
    t._index++;
    t._received = 0;
    final f = File('${_temp!.path}/${t.id}-${t._index}')..createSync(recursive: true);
    t.files[t._index].path = f.path;
    t._out = f.openSync(mode: FileMode.write);
  }

  void _write(Transfer t, Uint8List data) {
    _received(t, data.length);
    t._out!.writeFromSync(data);
    t.transferred += data.length;
    _progress();
  }

  /// Không nhận quá dung lượng người dùng đã đồng ý.
  void _received(Transfer t, int bytes) {
    t._received += bytes;
    if (t._index < 0 || t._received > t.files[t._index].size) throw const _ShareError('Dữ liệu không hợp lệ');
  }

  void _closeFile(Transfer t) {
    if (t._index < 0) return;
    t._out?.closeSync();
    t._out = null;
    if (t._received != t.files[t._index].size) throw const _ShareError('Tệp nhận không đủ');
  }

  Future<void> _save(Transfer t) async {
    try {
      for (final f in t.files) {
        f.path = await (Native.isTv ? ReceivedFiles.save(f.path!, f.name) : saveReceived(f.path!, f.name));
      }
      if (!t.running) return;
      t._finished = true;
      if (t._relay != null) {
        _signal(t, 'saved');
      } else {
        await t._dc?.send(RTCDataChannelMessage('saved'));
      }
      // Để tin xác nhận kịp đi trước khi đóng kết nối.
      await Future<void>.delayed(const Duration(milliseconds: 800));
      _end(t, TransferState.done);
      if (!Native.isTv) {
        toast('Đã nhận ${t.files.length} tệp từ ${t.peer.name}');
      } else {
        onReceived?.call([for (final f in t.files) f.path!]);
      }
    } catch (_) {
      _signal(t, 'cancel');
      _end(t, TransferState.failed, 'Không lưu được tệp');
    }
  }

  // ---- Chung ----

  void cancel(Transfer t) {
    _signal(t, 'cancel');
    _end(t, TransferState.canceled, 'Đã hủy');
  }

  void clearFinished() {
    transfers.removeWhere((t) => !t.running);
    notifyListeners();
  }

  void _end(Transfer t, TransferState state, [String? message]) {
    if (!t.running) return;
    t
      ..state = state
      ..error = message;
    if (!t._answer.isCompleted) t._answer.complete(message ?? '');
    if (!t._opened.isCompleted) t._opened.complete(false);
    if (!t._saved.isCompleted) t._saved.complete();
    unawaited(_cleanUp(t));
    // TV không có danh sách lượt nhận: phải báo, không thì tiến độ biến mất mà không rõ vì sao.
    if (Native.isTv && t.incoming && state != TransferState.done) toast('Chưa nhận được tệp: ${message ?? 'đã hủy'}');
    _update();
  }

  Future<void> _cleanUp(Transfer t) async {
    try {
      t._out?.closeSync();
      t._out = null;
      await _closeDirect(t);
      unawaited(t._relay?.close());
      // Bên nhận chưa xong thì bỏ tệp tạm; bên gửi bỏ bản sao trong bộ nhớ đệm.
      if (!t.incoming || t.state != TransferState.done) {
        for (final f in t.files) {
          if (f.path != null && f.path!.startsWith(_temp!.path)) await File(f.path!).delete();
        }
      }
    } catch (e) {
      debugPrint('ShareService: dọn dẹp $e');
    }
  }

  Directory? _temp;

  /// Gọi khi mở app: xóa tệp tạm của lần chạy trước.
  Future<void> init() async {
    final dir = _temp = Directory('${(await getTemporaryDirectory()).path}/share');
    if (dir.existsSync()) await dir.delete(recursive: true);
    await dir.create(recursive: true);
  }

  DateTime _lastProgress = DateTime(2000);

  void _progress() {
    final now = DateTime.now();
    if (now.difference(_lastProgress).inMilliseconds < 200) return;
    _lastProgress = now;
    notifyListeners();
  }

  /// Giữ màn hình sáng khi đang truyền: tắt màn hình thì hệ điều hành cắt kết nối.
  void _update() {
    KeepAwake.set('share', on: transfers.any((t) => t.running));
    notifyListeners();
  }
}

class _ShareError implements Exception {
  const _ShareError(this.message);

  final String message;
}
