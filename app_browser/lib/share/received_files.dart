import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../browser/private_mode.dart' show PrivateFile;
import '../core/files.dart';

/// TV: tệp nhận từ máy khác, giữ trong bộ nhớ của app để xem ngay được (nhiều TV không có app xem ảnh hay quản lý tệp).
class ReceivedFiles extends ChangeNotifier {
  ReceivedFiles._();

  static final instance = ReceivedFiles._();

  List<PrivateFile> items = [];

  /// Trùng với đường dẫn trong res/xml/file_paths.xml.
  static Future<Directory> folder() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/received').create(recursive: true);

  static Future<String> save(String temp, String name) async {
    final target = freeFile(await folder(), name).path;
    try {
      await File(temp).rename(target);
    } on FileSystemException {
      // Bộ nhớ đệm nằm ở phân vùng khác.
      await File(temp).copy(target);
      await File(temp).delete();
    }
    return target;
  }

  Future<void> refresh() async {
    items = [for (final f in (await folder()).listSync().whereType<File>()) PrivateFile(f)]
      ..sort((a, b) => b.stat.modified.compareTo(a.stat.modified));
    notifyListeners();
  }

  Future<void> delete(PrivateFile f) async {
    if (f.file.existsSync()) await f.file.delete();
    await refresh();
  }

  Future<void> clear() async {
    await (await folder()).delete(recursive: true);
    items = [];
    notifyListeners();
  }
}
