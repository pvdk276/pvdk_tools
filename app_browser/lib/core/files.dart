import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../browser/windows_web.dart' show showInExplorer;
import '../share/share_service.dart' show SharedFile;
import 'native.dart';
import 'passcode.dart';

/// Chọn tệp. Android dùng trình chọn riêng (MainActivity) vì file_selector nạp cả tệp vào RAM.
Future<List<SharedFile>> pickFiles({bool multiple = true, List<String> mimeTypes = const []}) async {
  // Trình chọn tệp che app: không coi là rời app để khỏi bị khóa ngay khi quay lại.
  Passcode.instance.pausing = true;
  try {
    if (Platform.isAndroid) return await Native.pickFiles(multiple: multiple, mimeTypes: mimeTypes);
    final files = multiple ? await openFiles() : [?await openFile()];
    return [for (final f in files) SharedFile(f.name, await f.length(), path: f.path)];
  } finally {
    Passcode.instance.pausing = false;
  }
}

/// Tên tệp do máy khác gửi: bỏ đường dẫn và ký tự không hợp lệ.
String safeFileName(String name) {
  var s = name.replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1f\x7f]'), '_').trim();
  s = s.replaceFirst(RegExp(r'^\.+'), '');
  // Windows không nhận tên kết thúc bằng dấu chấm và vài tên dành riêng cho thiết bị.
  s = s.replaceFirst(RegExp(r'[. ]+$'), '');
  if (RegExp(r'^(con|prn|aux|nul|com\d|lpt\d)(\.|$)', caseSensitive: false).hasMatch(s)) s = '_$s';
  if (s.runes.length > 120) s = String.fromCharCodes(s.runes.skip(s.runes.length - 120));
  return s.isEmpty ? 'tep' : s;
}

/// Chuyển tệp tạm đã nhận vào nơi người dùng thấy được. Android, máy tính: thư mục Download; iOS: app Tệp → KP Browser.
Future<String> saveReceived(String temp, String name) async {
  if (Platform.isAndroid) return Native.saveToDownloads(temp, name);
  final target = freeFile(await downloadFolder(), name);
  await File(temp).copy(target.path);
  await File(temp).delete();
  return target.path;
}

Future<Directory> downloadFolder() async =>
    (Native.isDesktop ? await getDownloadsDirectory() : null) ?? await getApplicationDocumentsDirectory();

/// Tệp chưa có trong [dir]: trùng tên thì thêm (1), (2)…
File freeFile(Directory dir, String name) {
  final dot = name.lastIndexOf('.');
  final base = dot > 0 ? name.substring(0, dot) : name;
  final ext = dot > 0 ? name.substring(dot) : '';
  var target = File('${dir.path}/$name');
  for (var i = 1; target.existsSync(); i++) {
    target = File('${dir.path}/$base ($i)$ext');
  }
  return target;
}

/// Mở được tệp đã nhận từ trong app không (iOS thì không).
final canOpenReceived = Platform.isAndroid || Native.isDesktop;

/// Android: mở bằng app phù hợp. Máy tính: mở thư mục chứa tệp.
Future<bool> openReceived(String? uri) async {
  if (uri == null) return false;
  if (Platform.isWindows) return showInExplorer(uri);
  if (Platform.isMacOS || Platform.isLinux) {
    return File(uri).existsSync() && await launchUrl(Uri.directory(File(uri).parent.path));
  }
  return Platform.isAndroid && await Native.openFile(uri);
}

String formatSize(int bytes) {
  const units = ['B', 'KB', 'MB', 'GB'];
  var v = bytes.toDouble();
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(i < 2 || v >= 100 ? 0 : 1)} ${units[i]}';
}

/// Giây → 1:02:03 hoặc 2:03.
String formatTime(double seconds) {
  final s = seconds.floor();
  String two(int v) => v.toString().padLeft(2, '0');
  return s >= 3600 ? '${s ~/ 3600}:${two(s ~/ 60 % 60)}:${two(s % 60)}' : '${s ~/ 60}:${two(s % 60)}';
}
