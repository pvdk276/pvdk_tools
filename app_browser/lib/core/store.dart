import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

import 'native.dart';

/// Bộ nhớ cục bộ, nạp một lần khi mở app.
late final SharedPreferences prefs;

Future<void> initStore() async {
  if (Native.isDesktop) {
    final inner = SharedPreferencesStorePlatform.instance;
    final file = File('${(await getApplicationSupportDirectory()).path}/shared.json');
    SharedPreferencesStorePlatform.instance = _DesktopStore(
      // Cửa sổ riêng tư: chỉ chép ra RAM. Trên Windows mỗi lần lưu là ghi lại cả tệp, hai cửa sổ cùng ghi sẽ mất dữ liệu.
      Native.privateWindow ? InMemorySharedPreferencesStore.withData(await inner.getAll()) : inner,
      file,
    );
  }
  prefs = await SharedPreferences.getInstance();
}

/// Đọc lại các mục mà cửa sổ khác có thể vừa sửa (máy tính). Gọi trước khi dùng các mục trong [_DesktopStore._shared].
Future<void> refreshShared() async {
  if (Native.isDesktop) await prefs.reload();
}

/// Máy tính: cửa sổ thường và cửa sổ riêng tư chạy cùng lúc. Vài mục cả hai cùng cần nằm ở tệp riêng, luôn đọc / ghi
/// thẳng xuống đĩa; các mục còn lại theo [_inner].
class _DesktopStore extends SharedPreferencesStorePlatform {
  _DesktopStore(this._inner, this._file);

  final SharedPreferencesStorePlatform _inner;
  final File _file;

  /// Số lần sai mã phải dùng chung: nếu không, mở cửa sổ mới là được thử lại từ đầu.
  static const _shared = {
    'flutter.private_bookmarks',
    'flutter.private_bookmarks_deleted',
    'flutter.passcode_failed',
    'flutter.passcode_wait_until',
  };

  Map<String, Object> _read() {
    try {
      final data = jsonDecode(_file.readAsStringSync()) as Map<String, dynamic>;
      return {
        for (final e in data.entries)
          if (_shared.contains(e.key) && e.value != null)
            e.key: e.value is List ? (e.value as List).cast<String>().toList() : e.value as Object,
      };
    } catch (_) {
      // Chưa có tệp.
      return {};
    }
  }

  /// Đồng bộ từ đầu đến cuối và thay tệp một lần: cửa sổ kia không đọc phải tệp ghi dở.
  void _write(void Function(Map<String, Object> data) edit) {
    final data = _read();
    edit(data);
    final temp = File('${_file.path}.$pid.${identityHashCode(this)}')..writeAsStringSync(jsonEncode(data), flush: true);
    temp.renameSync(_file.path);
  }

  Map<String, Object> _merge(Map<String, Object> inner) =>
      // Bản cũ lưu các mục này chung với phần còn lại: dùng tới khi có bản trong tệp riêng.
      {...inner, ..._read()};

  @override
  Future<Map<String, Object>> getAll() async => _merge(await _inner.getAll());

  @override
  Future<Map<String, Object>> getAllWithParameters(GetAllParameters parameters) async =>
      _merge(await _inner.getAllWithParameters(parameters));

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (!_shared.contains(key)) return _inner.setValue(valueType, key, value);
    _write((d) => d[key] = value);
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    if (_shared.contains(key)) _write((d) => d.remove(key));
    return _inner.remove(key);
  }

  @override
  Future<bool> clear() async {
    _write((d) => d.clear());
    return _inner.clear();
  }

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) async {
    _write((d) => d.clear());
    return _inner.clearWithParameters(parameters);
  }
}
