import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'native.dart';
import 'store.dart';

/// Hai bản cắt của cùng một ảnh nền: [main] cho màn hình dọc (TV: 16:9), [wide] cho màn hình ngang (TV không có).
typedef BackgroundImages = ({Uint8List main, Uint8List? wide});

/// Một bản ảnh nền trên máy này.
class _Slot {
  _Slot(this.key);

  final String key;
  ImageProvider? image;

  /// Phiên bản trên máy chủ; rỗng = ảnh chỉ có trên máy này.
  String? version;
  File? file;
}

/// Ảnh nền trang bắt đầu, lưu ở backend_tools theo tài khoản; mỗi space có ảnh riêng.
///
/// TV tải về RAM mỗi lần mở app, không ghi xuống máy. Điện thoại giữ tệp để hiện ngay và dùng được khi
/// chưa đăng nhập.
class HomeBackground extends ChangeNotifier {
  HomeBackground._(this._space);

  /// Nền của space Chung (và của TV).
  static final instance = HomeBackground._('');
  static final _spaces = <String, HomeBackground>{};

  /// Nền của một space; rỗng = space Chung ([instance]).
  static HomeBackground of(String space) =>
      space.isEmpty ? instance : _spaces.putIfAbsent(space, () => HomeBackground._(space).._read());

  /// Space đã bị xóa.
  static Future<void> forgetSpace(String space) async {
    edits++;
    final b = of(space).._gone = true;
    await b.forget();
    _spaces.remove(space);
  }

  final String _space;
  late final _suffix = _space.isEmpty ? '' : '_$_space';
  late final _main = _Slot('home_background$_suffix');
  late final _wide = _Slot('home_background_wide$_suffix');
  bool _gone = false;

  static Directory? _dir;

  /// Số lần người dùng tự đổi ảnh, để bỏ kết quả đồng bộ đã cũ.
  static int edits = 0;

  ImageProvider? get image => _main.image;

  /// Bản hợp với hướng màn hình; chưa có bản ngang thì dùng bản dọc.
  ImageProvider? imageFor(Orientation o) => o == Orientation.landscape ? _wide.image ?? _main.image : _main.image;

  String get _path => _space.isEmpty ? settingsPath(Native.isTv ? 'tv' : 'phone') : 'browser/spaces/$_space';

  static String settingsPath(String scope) => 'browser/settings/$scope';

  /// Gọi trước khi dùng [of].
  Future<void> load() async {
    if (Native.isTv) return;
    _dir = await getApplicationSupportDirectory();
    _read();
  }

  void _read() {
    if (_dir == null) return;
    for (final s in [_main, _wide]) {
      // Chỉ nhớ tên tệp: iOS đổi đường dẫn thư mục app sau mỗi lần cập nhật.
      final name = prefs.getString(s.key);
      if (name == null) continue;
      final f = File('${_dir!.path}/$name');
      if (!f.existsSync()) continue;
      s.file = f;
      s.version = prefs.getString('${s.key}_version') ?? '';
      s.image = FileImage(f);
    }
  }

  /// Đặt ảnh nền; đã đăng nhập thì lưu lên tài khoản trước.
  Future<void> set(BackgroundImages images) async {
    edits++;
    (String, String?) version = ('', '');
    if (Api.instance.token != null) {
      try {
        version = await upload(_path, images);
      } on ApiException catch (e) {
        // Space chưa có trên tài khoản: giữ trên máy, đồng bộ space xong sẽ đưa lên (xem [apply]).
        if (_space.isEmpty || e.status != 404) rethrow;
      }
    }
    await _show(_main, images.main, version.$1);
    images.wide == null ? await _drop(_wide) : await _show(_wide, images.wide!, version.$2 ?? '');
  }

  Future<void> clear() async {
    edits++;
    if (Api.instance.token != null) {
      try {
        await remove(_path);
      } on ApiException catch (e) {
        if (_space.isEmpty || e.status != 404) rethrow;
      }
    }
    await forget();
  }

  /// Đổi ảnh nền của [path] trên máy chủ, trả về phiên bản mới của hai bản. Gửi bản chính trước: máy chủ bỏ bản ngang cũ
  /// lúc đó, nên lỡ hỏng giữa chừng cũng không lẫn hai ảnh khác nhau.
  static Future<(String, String?)> upload(String path, BackgroundImages images) async {
    final res = await Api.instance.putBytes('$path/background', images.main);
    // Máy chủ bản cũ không biết bản ngang, gửi lên sẽ đè mất bản dọc.
    if (images.wide == null || !res.containsKey('background_wide')) return (res['background'] as String, null);
    final all = await Api.instance.putBytes('$path/background?wide=1', images.wide!);
    return (all['background'] as String, all['background_wide'] as String?);
  }

  static Future<void> remove(String path) => Api.instance.delete('$path/background');

  /// Khớp với phiên bản trên máy chủ.
  Future<void> apply(String? version, String? wide) async {
    final token = Api.instance.token;
    if (version == null) {
      final file = _main.file;
      if (_main.version != '' || file == null) return forget();
      // Ảnh chọn trước khi đăng nhập: đưa lên tài khoản.
      final (m, w) = await upload(_path, (main: await file.readAsBytes(), wide: await _wide.file?.readAsBytes()));
      await _setVersion(_main, m);
      if (_wide.file != null) await _setVersion(_wide, w ?? '');
      return;
    }
    final at = edits;
    Future<Uint8List> fetch(String query) => Api.instance.getBytes('$_path/background$query');
    final newMain = version == _main.version ? null : await fetch('');
    final newWide = wide == null || wide == _wide.version ? null : await fetch('?wide=1');
    if (at != edits || Api.instance.token != token) return;
    try {
      if (newMain != null) await _show(_main, newMain, version);
      if (newWide != null) await _show(_wide, newWide, wide!);
      if (wide == null) await _drop(_wide);
    } catch (e) {
      debugPrint('HomeBackground: $e');
    }
  }

  static Future<void> _setVersion(_Slot s, String version) async {
    s.version = version;
    await prefs.setString('${s.key}_version', version);
  }

  Future<void> _show(_Slot s, Uint8List bytes, String version) async {
    // Giải mã thử: dữ liệu không phải ảnh thì báo lỗi, giữ nguyên nền cũ.
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 32);
    (await codec.getNextFrame()).image.dispose();
    codec.dispose();
    if (_gone) return;
    if (Native.isTv) {
      _replace(s, MemoryImage(bytes), null, version);
      return;
    }
    // Tên mới mỗi lần để không dính ảnh cũ trong bộ nhớ đệm.
    final name = '${s.key}_${DateTime.now().millisecondsSinceEpoch}';
    final f = await File('${_dir!.path}/$name').writeAsBytes(bytes, flush: true);
    await prefs.setString(s.key, name);
    await _setVersion(s, version);
    _replace(s, FileImage(f), f, version);
  }

  /// Bỏ ảnh khỏi máy này, không đụng tới tài khoản.
  Future<void> forget() async {
    await _drop(_main);
    await _drop(_wide);
  }

  Future<void> _drop(_Slot s) async {
    if (s.image == null) return;
    _replace(s, null, null, null);
    if (Native.isTv) return;
    await prefs.remove(s.key);
    await prefs.remove('${s.key}_version');
  }

  void _replace(_Slot s, ImageProvider? next, File? file, String? version) {
    final old = s.file;
    s.image = next;
    s.file = file;
    s.version = version;
    notifyListeners();
    try {
      old?.deleteSync();
    } on FileSystemException {
      // Tệp cũ đã mất.
    }
  }
}
