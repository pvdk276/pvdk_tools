import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'native.dart';
import 'store.dart';

/// Ảnh nền trang bắt đầu, lưu ở backend_tools theo tài khoản.
///
/// TV tải về RAM mỗi lần mở app, không ghi xuống máy. Điện thoại giữ một tệp để hiện ngay và dùng được khi
/// chưa đăng nhập.
class HomeBackground extends ChangeNotifier {
  HomeBackground._();

  static final instance = HomeBackground._();

  ImageProvider? image;

  /// Phiên bản trên máy chủ; rỗng = ảnh chỉ có trên máy này.
  String? _version;
  File? _file;
  Directory? _dir;

  /// Số lần người dùng tự đổi ảnh, để bỏ kết quả đồng bộ đã cũ.
  int edits = 0;

  Future<void> load() async {
    if (Native.isTv) return;
    _dir = await getApplicationSupportDirectory();
    // Chỉ nhớ tên tệp: iOS đổi đường dẫn thư mục app sau mỗi lần cập nhật.
    final name = prefs.getString('home_background');
    if (name == null) return;
    final f = File('${_dir!.path}/$name');
    if (!f.existsSync()) return;
    _file = f;
    _version = prefs.getString('home_background_version') ?? '';
    image = FileImage(f);
  }

  /// Đặt ảnh nền cho điện thoại này; đã đăng nhập thì lưu lên tài khoản trước.
  Future<void> set(Uint8List bytes) async {
    edits++;
    final version = Api.instance.token == null ? '' : await upload('phone', bytes);
    await _show(bytes, version);
  }

  Future<void> clear() async {
    edits++;
    if (Api.instance.token != null) await remove('phone');
    await forget();
  }

  /// Đổi ảnh nền của nhóm máy [scope] trên máy chủ, trả về phiên bản mới.
  static Future<String> upload(String scope, Uint8List bytes) async =>
      (await Api.instance.putBytes('browser/settings/$scope/background', bytes))['background'] as String;

  static Future<void> remove(String scope) => Api.instance.delete('browser/settings/$scope/background');

  /// Khớp với phiên bản trên máy chủ.
  Future<void> apply(String? version) async {
    final token = Api.instance.token;
    if (version == null) {
      if (_version == '' && _file != null) {
        // Ảnh chọn trước khi đăng nhập: đưa lên tài khoản.
        final bytes = await _file!.readAsBytes();
        _version = await upload('phone', bytes);
        await prefs.setString('home_background_version', _version!);
      } else {
        await forget();
      }
      return;
    }
    if (version == _version) return;
    final at = edits;
    final bytes = await Api.instance.getBytes('browser/settings/${Native.isTv ? 'tv' : 'phone'}/background');
    if (at != edits || Api.instance.token != token) return;
    try {
      await _show(bytes, version);
    } catch (e) {
      debugPrint('HomeBackground: $e');
    }
  }

  Future<void> _show(Uint8List bytes, String version) async {
    // Giải mã thử: dữ liệu không phải ảnh thì báo lỗi, giữ nguyên nền cũ.
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 32);
    (await codec.getNextFrame()).image.dispose();
    codec.dispose();
    if (Native.isTv) {
      _replace(MemoryImage(bytes), null, version);
      return;
    }
    // Tên mới mỗi lần để không dính ảnh cũ trong bộ nhớ đệm.
    final name = 'home_bg_${DateTime.now().millisecondsSinceEpoch}';
    final f = await File('${_dir!.path}/$name').writeAsBytes(bytes, flush: true);
    await prefs.setString('home_background', name);
    await prefs.setString('home_background_version', version);
    _replace(FileImage(f), f, version);
  }

  /// Bỏ ảnh khỏi máy này, không đụng tới tài khoản.
  Future<void> forget() async {
    if (image == null) return;
    _replace(null, null, null);
    if (Native.isTv) return;
    await prefs.remove('home_background');
    await prefs.remove('home_background_version');
  }

  void _replace(ImageProvider? next, File? file, String? version) {
    final old = _file;
    image = next;
    _file = file;
    _version = version;
    notifyListeners();
    try {
      old?.deleteSync();
    } on FileSystemException {
      // Tệp cũ đã mất.
    }
  }
}
