import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../core/files.dart';
import '../core/native.dart';
import '../core/passcode.dart';
import '../widgets/common.dart';
import 'tabs.dart';

/// Khóa của chế độ riêng tư: vào lại (từ tab thường, hay sau khi rời app) đều phải nhập mã khóa của app.
class PrivateMode extends ChangeNotifier {
  PrivateMode._() {
    Passcode.instance.addListener(_onAppLock);
  }

  static final instance = PrivateMode._();

  /// Tên route của những trang phụ lộ nội dung riêng tư, bị đóng khi khóa lại.
  static const route = 'private';

  bool _unlocked = false;
  bool _appLocked = false;
  int _gates = 0;

  /// Chưa đặt mã khóa thì không có gì để hỏi.
  bool get locked => !_unlocked && Passcode.instance.enabled;

  Future<String?> unlock(String code) async {
    final error = await Passcode.instance.check(code);
    if (error == null) {
      _unlocked = true;
      notifyListeners();
    }
    return error;
  }

  void lock() {
    if (!_unlocked) return;
    _unlocked = false;
    if (!locked) return;
    navigatorKey.currentState?.popUntil((r) => r.settings.name != route);
    for (final t in Tabs.instance.tabs.where((t) => t.private)) {
      t.exitFullscreen();
      unawaited(t.pauseMedia());
    }
    notifyListeners();
  }

  void enter() {
    if (_gates++ == 0) unawaited(Native.secure(true));
  }

  /// Rời màn hình riêng tư cuối cùng là khóa lại.
  void leave() {
    if (--_gates > 0) return;
    unawaited(Native.secure(false));
    // Đang gỡ giao diện: chờ xong mới báo cho các màn hình khác.
    scheduleMicrotask(() {
      if (_gates == 0) lock();
    });
  }

  /// Vừa mở khóa cả app ngay tại màn hình riêng tư: cùng một mã, không hỏi hai lần.
  void _onAppLock() {
    final now = Passcode.instance.locked;
    if (_appLocked && !now && _gates > 0) _unlocked = true;
    _appLocked = now;
    notifyListeners();
  }
}

class PrivateFile {
  PrivateFile(this.file) : name = file.uri.pathSegments.last, stat = file.statSync();

  final File file;
  final String name;
  final FileStat stat;

  String get _ext => name.contains('.') ? name.split('.').last.toLowerCase() : '';
  bool get isImage => const {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'heic', 'heif'}.contains(_ext);
  bool get isAudio => const {'mp3', 'm4a', 'aac', 'wav', 'ogg', 'flac'}.contains(_ext);
  bool get isVideo => const {'mp4', 'webm', 'mkv', 'mov', 'm4v', '3gp'}.contains(_ext);
}

/// Tệp tải về trong chế độ riêng tư: nằm trong bộ nhớ riêng của app, app khác và Thư viện ảnh không thấy.
class PrivateFiles extends ChangeNotifier {
  PrivateFiles._();

  static final instance = PrivateFiles._();

  List<PrivateFile> items = [];

  /// Tệp đang tải.
  final active = <String>[];

  /// Trùng với đường dẫn trong res/xml/file_paths.xml.
  static Future<Directory> folder() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/private_downloads').create(recursive: true);

  Future<void> refresh() async {
    final dir = await folder();
    items = [
      for (final f in dir.listSync().whereType<File>())
        if (!f.path.endsWith('.part')) PrivateFile(f),
    ]..sort((a, b) => b.stat.modified.compareTo(a.stat.modified));
    notifyListeners();
  }

  void onDownload(String name, String state) {
    if (state == 'start') {
      active.add(name);
    } else {
      active.remove(name);
    }
    toast(switch (state) {
      'start' => 'Đang tải vào Tệp riêng tư…',
      'done' => 'Đã lưu vào Tệp riêng tư',
      _ => 'Không tải được tệp này',
    });
    unawaited(refresh());
  }

  Future<void> delete(PrivateFile f) async {
    if (f.file.existsSync()) await f.file.delete();
    await refresh();
  }

  /// Đưa ra thư mục Tải xuống chung của máy (không còn riêng tư).
  Future<void> moveOut(PrivateFile f) async {
    await saveReceived(f.file.path, f.name);
    await refresh();
  }

  Future<void> clear() async {
    if (Native.isTv) return;
    final dir = await folder();
    if (dir.existsSync()) await dir.delete(recursive: true);
    items = [];
    notifyListeners();
  }

  /// Lúc mở app: bỏ các tệp tải dở của lần trước.
  Future<void> cleanPartial() async {
    for (final f in (await folder()).listSync().whereType<File>()) {
      if (f.path.endsWith('.part')) await f.delete();
    }
  }
}
