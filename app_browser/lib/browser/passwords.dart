import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart' as h;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/account.dart';
import '../core/api.dart';
import '../core/native.dart';
import '../core/store.dart';
import '../core/urls.dart';

class SavedPassword {
  const SavedPassword(
    this.site,
    this.username,
    this.password, {
    required this.at,
    this.space = '',
    this.folder = '',
    this.used = 0,
    this.pending = false,
  });

  factory SavedPassword.fromJson(Map<String, dynamic> j) => SavedPassword(
    j['site'] as String,
    j['username'] as String? ?? '',
    j['password'] as String,
    at: j['at'] as int? ?? 0,
    space: j['space'] as String? ?? '',
    folder: j['folder'] as String? ?? '',
    used: j['used'] as int? ?? 0,
    pending: j['pending'] == true,
  );

  /// Địa chỉ gốc của trang, xem [Passwords.siteOf].
  final String site;
  final String username;
  final String password;

  /// Space chứa mật khẩu này; rỗng = space Chung.
  final String space;

  /// Thư mục trong space Chung (tên của space đã xóa); rỗng = nằm ngoài.
  final String folder;

  /// Lần sửa cuối (mili giây): hai máy cùng sửa thì bản mới hơn thắng.
  final int at;

  /// Lần dùng cuối trên máy này, không đồng bộ.
  final int used;

  /// Chưa gửi được lên tài khoản.
  final bool pending;

  SavedPassword copy({String? space, String? folder, int? used, bool? pending}) => SavedPassword(
    site,
    username,
    password,
    at: at,
    space: space ?? this.space,
    folder: folder ?? this.folder,
    used: used ?? this.used,
    pending: pending ?? this.pending,
  );

  Map<String, Object?> toApi() => {
    'site': site,
    'username': username,
    'password': password,
    'at': at,
    if (space.isNotEmpty) 'space': space,
    if (folder.isNotEmpty) 'folder': folder,
  };
  Map<String, Object?> toJson() => {...toApi(), 'used': used, if (pending) 'pending': true};
}

/// Mật khẩu đã lưu.
///
/// - Trên máy: cả danh sách mã hóa AES-256-GCM, khóa nằm trong kho khóa của hệ điều hành.
/// - Đồng bộ (tự bật): mã hóa đầu cuối. Các máy dùng chung một khóa ngẫu nhiên; máy chủ chỉ giữ khóa đó sau khi đã khóa
///   lại bằng "mật khẩu đồng bộ" của người dùng (Argon2id), nên không đọc được gì.
/// - TV không dùng. Cửa sổ riêng tư chỉ đọc để điền, không lưu.
class Passwords extends ChangeNotifier {
  Passwords._();

  static final instance = Passwords._();

  static const minPassphrase = 8;
  static const maxUsername = 200;
  static const maxPassword = 500;

  static final _aes = AesGcm.with256bits();
  static const _storage = FlutterSecureStorage(
    // Không đọc được khóa thì báo lỗi, đừng tự xóa.
    aOptions: AndroidOptions(resetOnError: false),
    // Khóa chỉ ở máy này, không theo bản sao lưu sang máy khác.
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
    // Kho khóa kiểu mới của macOS đòi chứng chỉ Apple; app chưa ký phải dùng kiểu cũ.
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );

  List<SavedPassword> items = [];

  /// Mục đã xóa trên máy, chưa báo lên tài khoản.
  Set<String> _deleted = {};
  Uint8List? _key;

  /// Tên của [_key] trong kho khóa hệ điều hành; ghi kèm ở đầu dữ liệu để đổi khóa giữa chừng không mất dữ liệu.
  String? _keyName;

  /// Còn dữ liệu trên máy nhưng không lấy được khóa để đọc.
  bool broken = false;

  /// Tài khoản đang có kho mật khẩu (có thể do máy khác tạo); null = chưa biết.
  bool? remoteExists;
  String? syncError;
  Future<void> _ready = Future.value();

  /// Đã nạp xong từ máy.
  Future<void> get ready => _ready;
  Future<void> _saving = Future.value();
  Future<void>? _syncing;

  /// Kho đang đồng bộ; null = chỉ lưu trên máy.
  String? get _vault => prefs.getString('passwords_vault');
  bool get syncing => _vault != null;

  bool get autofill => prefs.getBool('passwords_autofill') ?? true;
  bool get offerSave => prefs.getBool('passwords_offer') ?? true;

  Future<void> setAutofill(bool v) => _setFlag('passwords_autofill', v);
  Future<void> setOfferSave(bool v) => _setFlag('passwords_offer', v);

  Future<void> _setFlag(String key, bool v) async {
    await prefs.setBool(key, v);
    notifyListeners();
  }

  // ---- Trang nào dùng mật khẩu nào ----

  /// Địa chỉ gốc, bỏ www. / m. để bản di động và bản máy tính dùng chung. null nếu không phải trang web.
  static String? siteOf(String url) {
    if (!isWeb(url)) return null;
    final u = Uri.parse(url);
    final host = u.host.toLowerCase().replaceFirstMapped(RegExp(r'^(www|m|mobile)\.(.+\..+)$'), (m) => m[2]!);
    return Uri(scheme: u.scheme, host: host, port: u.hasPort ? u.port : null).toString();
  }

  /// Mật khẩu dùng được cho trang [url], mới dùng nhất đứng đầu. Lưu ở https thì không bao giờ điền vào http.
  /// Chỉ lấy của [space]: cùng một trang, mỗi space có tài khoản riêng.
  /// Mục trong thư mục đứng sau, để tài khoản của space đã xóa không giành chỗ tự điền ở space Chung.
  List<SavedPassword> forPage(String url, String space) {
    final site = siteOf(url);
    if (site == null) return const [];
    return items
        .where(
          (p) =>
              p.space == space &&
              (p.site == site || (p.site.startsWith('http:') && p.site.replaceFirst('http:', 'https:') == site)),
        )
        .toList()
      ..sort((a, b) {
        if (a.folder.isEmpty != b.folder.isEmpty) return a.folder.isEmpty ? -1 : 1;
        return max(b.used, b.at).compareTo(max(a.used, a.at));
      });
  }

  List<String> get _never => prefs.getStringList('passwords_never') ?? const [];
  bool isNever(String site, String space) => _never.contains('$site $space'.trim());
  Future<void> never(String site, String space) =>
      prefs.setStringList('passwords_never', {..._never, '$site $space'.trim()}.toList());

  // ---- Lưu trên máy ----

  void load() {
    if (!Native.isTv) _ready = _load();
  }

  Future<void> _load() async {
    final saved = prefs.getString('passwords');
    if (saved == null) return;
    try {
      final dot = saved.indexOf('.');
      final name = saved.substring(0, dot);
      final key = base64Decode((await _storage.read(key: name))!);
      final data = jsonDecode(await _open(key, saved.substring(dot + 1), 'local')) as Map<String, dynamic>;
      items = [for (final e in data['items'] as List) SavedPassword.fromJson(e as Map<String, dynamic>)];
      _deleted = (data['deleted'] as List).cast<String>().toSet();
      _key = key;
      _keyName = name;
    } catch (e) {
      debugPrint('Passwords: ${e.runtimeType}');
      broken = true;
    }
    notifyListeners();
  }

  Future<void> _useKey(Uint8List key) async {
    final name = 'passwords_key_${_hex(4)}';
    await _storage.write(key: name, value: base64Encode(key));
    _key = key;
    _keyName = name;
  }

  Future<void> _save() {
    notifyListeners();
    return _saving = _saving.catchError((_) {}).then((_) async {
      final key = _key, name = _keyName;
      if (key == null) return;
      final text = jsonEncode({'items': items, 'deleted': _deleted.toList()});
      final data = '$name.${await _seal(key, text, 'local')}';
      // Vừa xóa sạch hoặc đổi khóa trong lúc mã hóa.
      if (_key != key) return;
      await prefs.setString('passwords', data);
    });
  }

  Future<void> _dropKey(String? name) async {
    if (name == null) return;
    try {
      await _storage.delete(key: name);
    } catch (e) {
      debugPrint('Passwords: ${e.runtimeType}');
    }
  }

  /// Thêm hoặc sửa. [replaces]: mục đang sửa (có thể đổi cả tên đăng nhập).
  Future<void> put(
    String site,
    String username,
    String password, {
    required String space,
    SavedPassword? replaces,
  }) async {
    await _ready;
    if (broken || Native.privateWindow) throw StateError('Không ghi được mật khẩu');
    if (_key == null) await _useKey(_random(32));
    final now = DateTime.now().millisecondsSinceEpoch;
    // Sửa tài khoản nằm trong thư mục thì vẫn để ở đó, không tạo thêm bản bên ngoài.
    final folders = [
      for (final x in items)
        if (x.space == space && x.site == site && x.username == username) x.folder,
    ];
    final folder = replaces?.folder ?? (folders.contains('') ? '' : folders.firstOrNull ?? '');
    final p = SavedPassword(site, username, password, at: now, space: space, folder: folder, used: now, pending: true);
    if (replaces != null && !same(replaces, p)) _drop(replaces);
    _deleted.remove(_uid(p));
    items = [...items.where((x) => !same(x, p)), p];
    await _save();
    unawaited(sync());
  }

  Future<void> remove(SavedPassword p) async {
    _drop(p);
    await _save();
    unawaited(sync());
  }

  /// Space sắp bị xóa: đưa mật khẩu của nó sang space Chung, trong thư mục [folder]. Giữ nguyên giờ sửa để máy khác cùng
  /// chuyển thì ra cùng một kết quả.
  Future<void> moveToGeneral(String space, String folder) async {
    await _ready;
    final gone = items.where((p) => p.space == space).toList();
    if (gone.isEmpty) return;
    for (final p in gone) {
      _drop(p);
      // Space Chung đã có đúng tài khoản và mật khẩu này.
      if (items.any((x) => x.space.isEmpty && _sameLogin(x, p))) continue;
      var moved = p.copy(space: '', folder: folder, pending: true);
      // Thư mục trùng tên đã có tài khoản này với mật khẩu khác: giữ cả hai.
      for (var n = 2; items.any((x) => same(x, moved)); n++) {
        moved = moved.copy(folder: '$folder ($n)');
      }
      _deleted.remove(_uid(moved));
      items = [...items, moved];
    }
    await _save();
    unawaited(sync());
  }

  static bool _sameLogin(SavedPassword a, SavedPassword b) =>
      a.site == b.site && a.username == b.username && a.password == b.password;

  void _drop(SavedPassword p) {
    items = items.where((x) => !same(x, p)).toList();
    if (syncing) _deleted.add(_uid(p));
  }

  Future<void> markUsed(SavedPassword p) async {
    if (Native.privateWindow) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    items = [for (final x in items) same(x, p) ? x.copy(used: now) : x];
    await _save();
  }

  static bool same(SavedPassword a, SavedPassword b) =>
      a.space == b.space && a.folder == b.folder && a.site == b.site && a.username == b.username;

  /// Xóa mọi mật khẩu khỏi máy này; bản trên tài khoản giữ nguyên.
  Future<void> wipe() async {
    await _ready;
    final name = _keyName ?? prefs.getString('passwords')?.split('.').first;
    items = [];
    _deleted = {};
    _key = null;
    _keyName = null;
    broken = false;
    remoteExists = null;
    syncError = null;
    // Lượt ghi đang dở phải xong trước, không thì nó ghi lại sau khi xóa.
    await _saving.catchError((_) {});
    for (final k in ['passwords', 'passwords_vault', 'passwords_owner', 'passwords_never']) {
      await prefs.remove(k);
    }
    await _dropKey(name);
    notifyListeners();
  }

  // ---- Tài khoản ----

  /// Phiên cũ hết hạn rồi người khác đăng nhập: không trộn mật khẩu của hai người.
  Future<void> onLogin() async {
    await _ready;
    final owner = prefs.getString('passwords_owner');
    if (syncing && owner != Account.instance.email) await wipe();
    unawaited(sync());
  }

  /// Gọi trước khi bỏ token. Chưa bật đồng bộ thì mật khẩu chỉ có trên máy này nên giữ lại.
  Future<void> beforeLogout() async {
    if (!syncing) return;
    try {
      await sync().timeout(const Duration(seconds: 10));
    } on TimeoutException {
      // Vẫn đăng xuất.
    }
  }

  Future<void> afterLogout() async {
    remoteExists = null;
    if (syncing) await wipe();
  }

  /// Còn thay đổi chưa gửi lên tài khoản.
  bool get unsent => syncing && (_deleted.isNotEmpty || items.any((p) => p.pending));

  // ---- Đồng bộ ----

  Future<void> sync() => _syncing ??= _sync().whenComplete(() => _syncing = null);

  Future<void> _sync() async {
    await _ready;
    final token = Api.instance.token;
    if (token == null || Native.isTv || Native.privateWindow) return;
    final vault = _vault;
    // Khóa, kho hoặc tài khoản đổi trong lúc chờ mạng: bỏ lượt này.
    final key = _key;
    bool stale() => Api.instance.token != token || _vault != vault || _key != key;
    try {
      final res = await Api.instance.get('browser/passwords');
      if (stale()) return;
      final remote = res['vault'] as Map<String, dynamic>?;
      remoteExists = remote != null;
      syncError = null;
      if (vault == null || key == null) return notifyListeners();
      if (remote?['id'] != vault) return await _detach();
      final found = <String, SavedPassword>{};
      final unreadable = <String>{};
      for (final e in (res['passwords'] as List).cast<Map<String, dynamic>>()) {
        final uid = e['uid'] as String;
        try {
          found[uid] = SavedPassword.fromJson(
            jsonDecode(await _open(key, e['data'] as String, uid)) as Map<String, dynamic>,
          );
        } catch (_) {
          unreadable.add(uid);
        }
      }
      if (stale()) return;
      _merge(found, unreadable);
      await _save();
      await _push(vault, key, stale);
    } on ApiException catch (e) {
      if (e.status == 409 && !stale()) return _detach();
      syncError = e.message;
      notifyListeners();
    } catch (e) {
      debugPrint('Passwords: ${e.runtimeType}');
      syncError = 'Dữ liệu đồng bộ không hợp lệ';
      notifyListeners();
    }
  }

  void _merge(Map<String, SavedPassword> remote, Set<String> unreadable) {
    final next = <SavedPassword>[];
    for (final p in items) {
      final uid = _uid(p);
      final r = remote.remove(uid);
      if (r != null && !(p.pending && p.at >= r.at)) {
        next.add(r.copy(used: p.used));
      } else if (r != null || p.pending || unreadable.contains(uid)) {
        next.add(p);
      }
      // Còn lại: đã bị xóa ở máy khác.
    }
    _deleted.removeWhere((uid) => !remote.containsKey(uid) && !unreadable.contains(uid));
    items = [
      ...next,
      for (final e in remote.entries)
        if (!_deleted.contains(e.key)) e.value,
    ];
  }

  Future<void> _push(String vault, Uint8List key, bool Function() stale) async {
    while (true) {
      final send = items.where((p) => p.pending).take(100).toList();
      final gone = _deleted.take(100).toList();
      if (send.isEmpty && gone.isEmpty) return;
      final save = [
        for (final p in send) {'uid': _uid(p), 'data': await _seal(key, jsonEncode(p.toApi()), _uid(p))},
      ];
      if (stale()) return;
      await Api.instance.post('browser/passwords', {'vault': vault, 'save': save, 'delete': gone});
      if (stale()) return;
      // Vừa sửa tiếp trong lúc gửi thì mục đó vẫn chờ lượt sau.
      items = [
        for (final p in items) p.pending && send.any((s) => same(s, p) && s.at == p.at) ? p.copy(pending: false) : p,
      ];
      _deleted.removeAll(gone);
      await _save();
    }
  }

  /// Kho trên tài khoản đã bị xóa hoặc thay: giữ mật khẩu trên máy, ngừng đồng bộ tới khi người dùng bật lại.
  Future<void> _detach() async {
    await stopSync();
    syncError = 'Đồng bộ đã bị đặt lại từ máy khác. Hãy bật lại.';
    notifyListeners();
  }

  /// Ngừng đồng bộ trên máy này, giữ mật khẩu ở cả hai nơi.
  Future<void> stopSync() async {
    await prefs.remove('passwords_vault');
    await prefs.remove('passwords_owner');
    _deleted = {};
    items = [for (final p in items) p.copy(pending: true)];
    await _save();
  }

  /// Hỏi máy chủ xem tài khoản đã có kho chưa.
  Future<bool> checkRemote() async {
    remoteExists = (await Api.instance.get('browser/passwords'))['vault'] != null;
    notifyListeners();
    return remoteExists!;
  }

  /// Bật đồng bộ: tạo kho mới với mật khẩu đồng bộ [passphrase], hoặc mở kho đã có rồi gộp mật khẩu của máy này vào.
  Future<void> startSync(String passphrase) async {
    await _ready;
    final token = Api.instance.token;
    final vault = (await Api.instance.get('browser/passwords'))['vault'] as Map<String, dynamic>?;
    final String id;
    final old = _keyName;
    if (vault == null) {
      if (broken) throw ApiException('Không đọc được mật khẩu trên máy này, hãy xóa chúng trước.');
      if (_key == null) await _useKey(_random(32));
      id = _hex(16);
      await _putVault(id, passphrase);
    } else {
      id = vault['id'] as String;
      final Uint8List key;
      try {
        final kek = await _derive(passphrase, vault['salt'] as String);
        key = base64Decode(await _open(kek, vault['key'] as String, id));
      } on SecretBoxAuthenticationError {
        throw ApiException('Sai mật khẩu đồng bộ.');
      }
      if (Api.instance.token != token) throw ApiException('Tài khoản đã thay đổi, thử lại.');
      final lost = broken ? prefs.getString('passwords')?.split('.').first : old;
      await _useKey(key);
      broken = false;
      _deleted = {};
      items = [for (final p in items) p.copy(pending: true)];
      await _save();
      // Dữ liệu đã ghi bằng khóa mới, khóa cũ không còn cần.
      await _dropKey(lost);
    }
    await prefs.setString('passwords_owner', Account.instance.email ?? '');
    await prefs.setString('passwords_vault', id);
    // Máy chưa có mật khẩu nào vẫn phải ghi lại khóa.
    await _save();
    // Lượt đang chạy bắt đầu từ trước khi bật nên sẽ tự bỏ.
    await _syncing;
    await sync();
  }

  /// Máy đã bật đồng bộ có sẵn khóa nên đổi được cả khi quên mật khẩu đồng bộ cũ.
  Future<void> changePassphrase(String passphrase) async {
    final id = _vault;
    if (id == null || _key == null) return;
    await _putVault(id, passphrase);
  }

  Future<void> _putVault(String id, String passphrase) async {
    final salt = base64Encode(_random(16));
    final key = await _seal(await _derive(passphrase, salt), base64Encode(_key!), id);
    await Api.instance.put('browser/passwords/vault', {'id': id, 'salt': salt, 'key': key});
  }

  /// Xóa kho trên tài khoản. Mật khẩu trên các máy vẫn còn.
  Future<void> deleteRemote() async {
    await Api.instance.delete('browser/passwords/vault');
    remoteExists = false;
    syncError = null;
    await stopSync();
  }

  // ---- Mã hóa ----

  static final _rng = Random.secure();
  static Uint8List _random(int n) => Uint8List.fromList(List.generate(n, (_) => _rng.nextInt(256)));
  static String _hex(int bytes) => [for (final b in _random(bytes)) b.toRadixString(16).padLeft(2, '0')].join();

  /// Mã của một mục trên máy chủ: cùng trang và tên đăng nhập thì mọi máy ra cùng mã; không có khóa thì không dò ngược được.
  String _uid(SavedPassword p) => h.Hmac(h.sha256, _key!)
      .convert(
        utf8.encode(
          jsonEncode([
            'uid',
            p.site,
            p.username,
            if (p.space.isNotEmpty) p.space,
            if (p.folder.isNotEmpty) 'folder/${p.folder}',
          ]),
        ),
      )
      .toString();

  /// [bind]: nơi dữ liệu này thuộc về; máy chủ tráo nội dung giữa các mục thì không mở được.
  static Future<String> _seal(Uint8List key, String text, String bind) async => base64Encode(
    (await _aes.encrypt(utf8.encode(text), secretKey: SecretKey(key), aad: utf8.encode(bind))).concatenation(),
  );

  static Future<String> _open(Uint8List key, String data, String bind) async => utf8.decode(
    await _aes.decrypt(
      SecretBox.fromConcatenation(base64Decode(data), nonceLength: 12, macLength: 16),
      secretKey: SecretKey(key),
      aad: utf8.encode(bind),
    ),
  );

  static Future<Uint8List> _derive(String passphrase, String salt) => Isolate.run(() async {
    // Tham số OWASP khuyến nghị. Đổi là các kho cũ không mở được nữa.
    final kdf = Argon2id(parallelism: 1, memory: 19456, iterations: 2, hashLength: 32);
    final key = await kdf.deriveKeyFromPassword(password: passphrase, nonce: base64Decode(salt));
    return Uint8List.fromList(await key.extractBytes());
  });
}
