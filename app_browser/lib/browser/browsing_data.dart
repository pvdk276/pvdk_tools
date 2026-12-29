import 'dart:io';

import 'package:webview_flutter/webview_flutter.dart';

import '../core/account.dart';
import '../core/home_background.dart';
import '../core/native.dart';
import '../core/passcode.dart';
import '../remote/remote_client.dart';
import '../remote/tv_controller.dart';
import '../share/received_files.dart';
import 'bookmarks.dart';
import 'home_widget.dart';
import 'linux_web.dart';
import 'passwords.dart';
import 'private_mode.dart';
import 'space_store.dart';
import 'spaces.dart';
import 'tabs.dart';
import 'windows_web.dart';

/// Xóa lịch sử, tab, cookie, bộ nhớ đệm của các trang web trên máy này.
Future<void> clearBrowsingData() async {
  try {
    await _clear();
  } finally {
    HomeWidgets.instance.release();
  }
}

Future<void> _clear() async {
  if (Native.isTv) {
    await TvController.instance.tab.goHome();
  } else {
    Tabs.instance.closeAll();
  }
  await History.instance.clear();
  for (final s in Spaces.instance.items) {
    await History.of(s.id).clear();
    await SpaceStore.clear(s.id);
  }
  if (Platform.isWindows) return WindowsWeb.clearData();
  if (Platform.isLinux) return LinuxWeb.clearData();
  await WebViewCookieManager().clearCookies();
  final c = WebViewController();
  await c.clearCache();
  await c.clearLocalStorage();
}

/// Đăng xuất máy này (TV thì gỡ luôn khỏi danh sách điều khiển).
Future<void> signOut() async {
  if (Native.isTv) {
    await TvController.instance.unregister();
  } else {
    await RemoteClient.instance.disconnect();
  }
  await Account.instance.logout();
}

/// Quên mã khóa: xóa sạch dữ liệu trước rồi mới mở khóa, để không ai vào xem được bằng cách này.
Future<void> resetApp() async {
  await clearBrowsingData();
  await PrivateFiles.instance.clear();
  await (Native.isTv ? ReceivedFiles.instance.clear() : Passwords.instance.wipe());
  await signOut();
  await Spaces.instance.wipe();
  await HomeBackground.instance.forget();
  await Passcode.instance.clear();
}
