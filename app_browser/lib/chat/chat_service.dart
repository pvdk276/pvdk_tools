import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

import '../core/account.dart';
import '../core/api.dart';
import '../core/files.dart';
import '../core/native.dart';
import '../remote/link.dart' show randomId;
import '../share/share_service.dart';
import 'chat_models.dart';
import 'live_location.dart';

/// Tin nhắn đã tải của một cuộc trò chuyện (chỉ trong RAM), cũ → mới.
class ChatLog {
  List<ChatMessage> items = [];
  bool more = false;
  bool loaded = false;
  bool loading = false;
  String? error;
}

/// Nhắn tin trong gia đình. Tin lưu ở backend_tools; Pusher chỉ báo "có tin mới" kèm mã tin.
/// TV đặt ở phòng chung nên chỉ hiện tin cả nhà, không hiện tin riêng và không đánh dấu đã đọc.
class ChatService extends ChangeNotifier with WidgetsBindingObserver {
  ChatService._();

  static final instance = ChatService._();

  static const maxFile = 200 * 1024 * 1024;
  static const _chunk = 900 * 1024;

  List<ChatThread> threads = [];
  bool loaded = false;
  String? error;
  final outbox = <Outgoing>[];
  final _logs = <String, ChatLog>{};

  /// Tin vừa đến, hiện thành thông báo nổi trên trang web.
  final banner = ValueNotifier<ChatMessage?>(null);
  Timer? _bannerTimer;

  /// Các khung chat đang hiện trên màn hình: tin của chúng không cần báo.
  final visible = <String>[];
  Future<void>? _loading;
  Future<void> _sending = Future.value();
  bool _wasLoggedIn = false;

  int get unread => threads.fold(0, (a, t) => a + t.unread);
  ChatThread? thread(String key) => threads.where((t) => t.key == key).firstOrNull;
  ChatLog log(String key) => _logs.putIfAbsent(key, ChatLog.new);

  static Map<String, String> get headers => {'Authorization': 'Bearer ${Api.instance.token}'};
  static String fileUrl(ChatMessage m) => '${Api.instance.baseUrl}/browser/chat/messages/${m.id}/file';
  static String thumbUrl(ChatMessage m) => '${Api.instance.baseUrl}/browser/chat/messages/${m.id}/thumb';

  void start() {
    WidgetsBinding.instance.addObserver(this);
    Account.instance.addListener(_sync);
    ShareService.instance
      ..onChat = _onEvent
      // Nối (lại) kênh: lấy tin đã lỡ khi mất mạng.
      ..onJoined = () => unawaited(refresh());
    _sync();
  }

  void _sync() {
    final on = Account.instance.loggedIn;
    if (on == _wasLoggedIn) return;
    _wasLoggedIn = on;
    if (on) {
      unawaited(refresh());
      return;
    }
    for (final o in outbox) {
      o.canceled = true;
    }
    outbox.clear();
    threads = [];
    _logs.clear();
    loaded = false;
    hideBanner();
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && loaded) unawaited(refresh());
  }

  /// Tải lại danh sách và các khung đang mở.
  Future<void> refresh() => _loading ??= _refresh().whenComplete(() => _loading = null);

  Future<void> _refresh() async {
    final token = Api.instance.token;
    if (token == null) return;
    try {
      final res = await Api.instance.get('browser/chat/threads');
      if (token != Api.instance.token) return;
      threads = [for (final t in res['threads'] as List) ChatThread.fromJson(t as Map<String, dynamic>)]
          .where((t) => !Native.isTv || t.group)
          .toList();
      _sort();
      loaded = true;
      error = null;
      _logs.removeWhere((k, _) => thread(k) == null);
      for (final e in _logs.entries.toList()) {
        // Khung không mở: lần mở sau tải lại, khỏi tốn mạng.
        visible.contains(e.key) ? unawaited(open(e.key, reload: true)) : _logs.remove(e.key);
      }
    } on ApiException catch (e) {
      error = e.message;
    }
    notifyListeners();
  }

  /// Cả nhà lên đầu, sau đó theo tin mới nhất.
  void _sort() => threads.sort((a, b) {
    if (a.group != b.group) return a.group ? -1 : 1;
    return (b.last?.id ?? 0).compareTo(a.last?.id ?? 0);
  });

  Future<void> open(String key, {bool reload = false}) async {
    final l = log(key);
    if (l.loading || (l.loaded && !reload)) return;
    l.loading = true;
    try {
      final res = await Api.instance.get('browser/chat/threads/$key/messages');
      final fresh = _read(res);
      final from = fresh.firstOrNull?.id ?? 0;
      final newest = fresh.lastOrNull?.id ?? 0;
      // Phần cũ hơn đã tải chỉ giữ khi liền mạch với trang vừa lấy; tin đến trong lúc chờ cũng giữ.
      final joined = l.items.any((m) => m.id >= from);
      l.items = [if (joined) ...l.items.where((m) => m.id < from), ...fresh, ...l.items.where((m) => m.id > newest)];
      if (!joined || !l.loaded) l.more = res['more'] == true;
      l
        ..loaded = true
        ..error = null;
    } on ApiException catch (e) {
      l.error = e.message;
    } finally {
      l.loading = false;
    }
    notifyListeners();
  }

  Future<void> older(String key) async {
    final l = log(key);
    if (l.loading || !l.more || l.items.isEmpty) return;
    l.loading = true;
    try {
      final res = await Api.instance.get('browser/chat/threads/$key/messages?before=${l.items.first.id}');
      l
        ..items = [..._read(res), ...l.items]
        ..more = res['more'] == true;
    } on ApiException catch (e) {
      debugPrint('ChatService: $e');
    } finally {
      l.loading = false;
    }
    notifyListeners();
  }

  static List<ChatMessage> _read(Map<String, dynamic> res) => [
    for (final m in res['messages'] as List) ChatMessage.fromJson(m as Map<String, dynamic>),
  ];

  Future<void> _onEvent(String raw) async {
    final Map<String, dynamic> e;
    try {
      e = jsonDecode(raw) as Map<String, dynamic>;
    } on FormatException {
      return;
    }
    final id = e['id'];
    if (id is! int) return;
    if (e['t'] == 'deleted') {
      _removeLocal(id);
      return;
    }
    if (e['t'] == 'location') {
      await reloadMessage(id);
      return;
    }
    try {
      final m = ChatMessage.fromJson(
        (await Api.instance.get('browser/chat/messages/$id'))['message'] as Map<String, dynamic>,
      );
      if (Native.isTv && !m.thread.startsWith('f')) return;
      if (thread(m.thread) == null) await refresh();
      _add(m, notify: true);
    } on ApiException catch (e) {
      debugPrint('ChatService: $e');
    }
  }

  void _add(ChatMessage m, {bool notify = false}) {
    final l = _logs[m.thread];
    final known = l?.items.any((x) => x.id == m.id) ?? false;
    if (l != null && !known) l.items = [...l.items, m]..sort((a, b) => a.id.compareTo(b.id));
    final t = thread(m.thread);
    if (t != null && (t.last?.id ?? 0) < m.id) {
      t.last = m;
      if (!m.mine) t.unread++;
      _sort();
    }
    final front = WidgetsBinding.instance.lifecycleState;
    if (notify &&
        !m.mine &&
        !known &&
        !visible.contains(m.thread) &&
        (front == null || front == AppLifecycleState.resumed)) {
      banner.value = m;
      _bannerTimer?.cancel();
      _bannerTimer = Timer(const Duration(seconds: 7), hideBanner);
    }
    notifyListeners();
  }

  void hideBanner() {
    _bannerTimer?.cancel();
    banner.value = null;
  }

  /// Vị trí trực tiếp đổi: chỉ tải lại khi tin đó đang có trong khung đã mở.
  Future<void> reloadMessage(int id) async {
    final l = _logs.values.where((l) => l.items.any((m) => m.id == id)).firstOrNull;
    if (l == null) return;
    try {
      final res = await Api.instance.get('browser/chat/messages/$id');
      final next = ChatMessage.fromJson(res['message'] as Map<String, dynamic>);
      l.items = [for (final m in l.items) m.id == id ? next : m];
      notifyListeners();
    } on ApiException catch (e) {
      debugPrint('ChatService: $e');
    }
  }

  /// Gửi vị trí hiện tại; [liveMinutes] 15 / 60 = chia sẻ trực tiếp trong chừng đó phút.
  Future<void> sendLocation(String thread, {int? liveMinutes}) async {
    final p = await LiveLocation.current();
    final res = await Api.instance.post('browser/chat/threads/$thread/messages', {
      'client_id': randomId(),
      'location': LiveLocation.json(p),
      'live_minutes': ?liveMinutes,
    });
    final m = ChatMessage.fromJson(res['message'] as Map<String, dynamic>);
    _add(m);
    LiveLocation.instance.track(m);
  }

  void _removeLocal(int id) {
    LiveLocation.instance.drop(id);
    for (final l in _logs.values) {
      l.items = l.items.where((m) => m.id != id).toList();
    }
    if (banner.value?.id == id) hideBanner();
    // Tin cuối của danh sách bị thu hồi: lấy lại tin trước đó.
    if (threads.any((t) => t.last?.id == id)) unawaited(refresh());
    notifyListeners();
  }

  /// Đánh dấu đã đọc đến tin mới nhất (điện thoại).
  void markRead(String key) {
    final t = thread(key);
    final last = _logs[key]?.items.lastOrNull;
    if (Native.isTv || t == null || last == null || t.unread == 0) return;
    t.unread = 0;
    unawaited(Api.instance.post('browser/chat/threads/$key/read', {'id': last.id}).then((_) {}, onError: (_) {}));
    notifyListeners();
  }

  Future<void> remove(ChatMessage m) async {
    await Api.instance.delete('browser/chat/messages/${m.id}');
    _removeLocal(m.id);
  }

  // ---- Gửi ----

  void sendText(String thread, String text) {
    final body = text.trim();
    if (body.isEmpty) return;
    // Máy chủ nhận tối đa 4000 ký tự mỗi tin: dài hơn thì tách.
    final all = body.runes.toList();
    for (var i = 0; i < all.length; i += 2000) {
      _enqueue(Outgoing(thread, randomId(), body: String.fromCharCodes(all.skip(i).take(2000))));
    }
  }

  /// Trả tên các tệp quá lớn, không gửi.
  List<String> sendFiles(String thread, List<SharedFile> files) {
    final big = <String>[];
    for (final f in files) {
      if (f.size > maxFile || f.size == 0) {
        big.add(f.name);
      } else {
        _enqueue(Outgoing(thread, randomId(), path: f.path, name: safeFileName(f.name), size: f.size));
      }
    }
    return big;
  }

  void retry(Outgoing o) {
    o.error = null;
    notifyListeners();
    _sending = _sending.then((_) => _send(o));
  }

  void cancel(Outgoing o) {
    o.canceled = true;
    outbox.remove(o);
    unawaited(_cleanUp(o));
    notifyListeners();
  }

  void _enqueue(Outgoing o) {
    outbox.add(o);
    notifyListeners();
    _sending = _sending.then((_) => _send(o));
  }

  Future<void> _send(Outgoing o) async {
    if (o.canceled) return;
    try {
      Map<String, Object?>? upload;
      if (o.path != null) {
        upload = await _upload(o);
        if (o.canceled) return;
      }
      final res = await _retry(
        o,
        () => Api.instance.post('browser/chat/threads/${o.thread}/messages', {
          'client_id': o.clientId,
          if (o.body.isNotEmpty) 'body': o.body,
          'upload': ?upload,
        }),
      );
      outbox.remove(o);
      unawaited(_cleanUp(o));
      if (!o.canceled) _add(ChatMessage.fromJson(res['message'] as Map<String, dynamic>));
    } on ApiException catch (e) {
      o.error = e.message;
      notifyListeners();
    } catch (e) {
      o.error = 'Không đọc được tệp';
      notifyListeners();
    }
  }

  /// Mạng chập chờn: thử lại vài lần. Mã [Outgoing.clientId] giúp máy chủ không tạo tin trùng.
  Future<Map<String, dynamic>> _retry(Outgoing o, Future<Map<String, dynamic>> Function() call) async {
    for (var i = 0; ; i++) {
      try {
        return await call();
      } on ApiException catch (e) {
        final temporary = e.status == null || e.status == 429 || e.status! >= 502;
        if (!temporary || i >= 4 || o.canceled) rethrow;
        await Future<void>.delayed(Duration(seconds: 1 << i));
      }
    }
  }

  Future<Map<String, Object?>> _upload(Outgoing o) async {
    final f = await File(o.path!).open();
    try {
      var at = 0;
      while (at < o.size && !o.canceled) {
        await f.setPosition(at);
        final data = await f.read(_chunk);
        if (data.isEmpty) throw const FileSystemException('Tệp bị cắt ngắn');
        final res = await _retry(o, () => Api.instance.putBytes('browser/chat/uploads/${o.clientId}/$at', data));
        // Máy chủ báo phần đã có: khúc gửi lại sau khi mất phản hồi không bị ghi hai lần.
        at = res['size'] as int;
        o.sent = at;
        notifyListeners();
      }
    } finally {
      await f.close();
    }
    return {'id': o.clientId, 'name': o.name, 'size': o.size, ...await _preview(o)};
  }

  static final _images = RegExp(r'\.(jpe?g|png|webp|gif|bmp|heic|heif)$', caseSensitive: false);

  /// Ảnh thu nhỏ + kích thước, để danh sách tin (nhất là trên TV) không phải tải ảnh gốc.
  static Future<Map<String, Object?>> _preview(Outgoing o) async {
    if (!_images.hasMatch(o.name) || o.size > 60 * 1024 * 1024) return const {};
    try {
      final buffer = await ui.ImmutableBuffer.fromFilePath(o.path!);
      final info = await ui.ImageDescriptor.encoded(buffer);
      final (w, h) = (info.width, info.height);
      final codec = await info.instantiateCodec(targetWidth: w >= h ? 480 : null, targetHeight: h > w ? 480 : null);
      final image = (await codec.getNextFrame()).image;
      final raw = (await image.toByteData())!.buffer.asUint8List();
      final (tw, th) = (image.width, image.height);
      image.dispose();
      codec.dispose();
      info.dispose();
      buffer.dispose();
      return {'thumb': await _encodeThumb(raw, tw, th), 'width': w, 'height': h};
    } catch (e) {
      debugPrint('ChatService: không tạo được ảnh thu nhỏ: $e');
      return const {};
    }
  }

  static Future<String> _encodeThumb(Uint8List rgba, int w, int h) => Isolate.run(
    () => base64Encode(
      img.encodeJpg(img.Image.fromBytes(width: w, height: h, bytes: rgba.buffer, numChannels: 4), quality: 72),
    ),
  );

  /// Trình chọn tệp chép tệp vào bộ nhớ đệm của app: gửi xong thì xóa bản sao đó.
  static Future<void> _cleanUp(Outgoing o) async {
    if (o.path == null) return;
    try {
      final cache = (await getTemporaryDirectory()).path;
      if (o.path!.startsWith(cache)) await File(o.path!).delete();
    } catch (_) {
      // Hệ điều hành tự dọn bộ nhớ đệm.
    }
  }

  /// Tải tệp về Download. Trả đường dẫn để mở.
  Future<String> download(ChatMessage m, void Function(double) onProgress) async {
    final file = m.file!;
    final temp = File('${(await getTemporaryDirectory()).path}/chat-${m.id}-${randomId(4)}');
    final client = http.Client();
    try {
      final res = await client.send(http.Request('GET', Uri.parse(fileUrl(m)))..headers.addAll(headers));
      if (res.statusCode != 200) throw ApiException('Tệp không còn trên máy chủ.', res.statusCode);
      final out = temp.openWrite();
      var n = 0;
      try {
        await for (final b in res.stream.timeout(const Duration(seconds: 30))) {
          out.add(b);
          n += b.length;
          onProgress(n / file.size);
        }
      } finally {
        await out.close();
      }
      if (n != file.size) throw ApiException('Tải tệp chưa đủ, thử lại.');
      return await saveReceived(temp.path, safeFileName(file.name));
    } on ApiException {
      rethrow;
    } catch (_) {
      throw ApiException('Không tải được tệp. Kiểm tra mạng.');
    } finally {
      client.close();
      if (temp.existsSync()) await temp.delete();
    }
  }
}
