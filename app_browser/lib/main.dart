import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'browser/bookmarks.dart';
import 'browser/linux_web.dart';
import 'browser/passwords.dart';
import 'browser/private_mode.dart';
import 'browser/spaces.dart';
import 'browser/tabs.dart';
import 'browser/windows_web.dart';
import 'chat/chat_banner.dart';
import 'chat/chat_service.dart';
import 'chat/live_location.dart';
import 'chat/push.dart';
import 'core/account.dart';
import 'core/api.dart';
import 'core/config.dart';
import 'core/home_background.dart';
import 'core/native.dart';
import 'core/passcode.dart';
import 'core/settings.dart';
import 'core/store.dart';
import 'core/theme.dart';
import 'remote/remote_client.dart';
import 'remote/tv_controller.dart';
import 'screens/mobile/browser_screen.dart';
import 'screens/mobile/chat_screen.dart';
import 'screens/mobile/login_screen.dart';
import 'screens/mobile/share_screen.dart';
import 'screens/tv/tv_received.dart';
import 'screens/tv/tv_shell.dart';
import 'share/share_service.dart';
import 'widgets/common.dart';
import 'widgets/passcode.dart';
import 'widgets/window_frame.dart';

/// Một app cho cả Android TV, điện thoại Android, iOS, Windows, macOS và Linux: tự nhận biết TV để đổi giao diện.
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  Native.privateWindow = Native.isDesktop && Native.hasPrivate && args.contains('--private');
  await initStore();
  if (Platform.isWindows) await WindowsWeb.init();
  if (Platform.isLinux) await LinuxWeb.init();
  await Native.init();
  Account.instance.load();
  Passcode.instance.load();
  Bookmarks.instance.load();
  Bookmarks.private.load();
  History.instance.load();
  Passwords.instance.load();
  Spaces.instance.load();
  Native.onDownload = (name) => toast(name == null ? 'Không tải được tệp này' : 'Đang tải $name');
  if (Native.privateWindow) return _startPrivate();
  await HomeBackground.instance.load();
  await ShareService.instance.init();
  ChatService.instance.start();
  LiveLocation.instance.start();
  ShareService.instance.start();
  if (Native.isTv) {
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
    // Bản cũ có lưu trên TV; nay lấy từ máy chủ.
    for (final k in ['bookmarks', 'bookmarks_deleted', 'history']) {
      unawaited(prefs.remove(k));
    }
    // TV ít RAM: nhường bộ nhớ cho trang web và video.
    PaintingBinding.instance.imageCache.maximumSizeBytes = 40 << 20;
    ShareService.instance.onReceived = (paths) => unawaited(showReceived(paths));
    TvController.instance.start();
  } else {
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    if (prefs.getInt('ad_level') case final level?) unawaited(Settings.instance.applyAdLevel(level));
    Tabs.instance.load();
    Native.onPrivateDownload = PrivateFiles.instance.onDownload;
    unawaited(PrivateFiles.instance.cleanPartial());
    RemoteClient.instance.start();
    unawaited(Bookmarks.instance.sync());
    unawaited(Bookmarks.private.sync());
    unawaited(Passwords.instance.sync());
    unawaited(Spaces.instance.sync());
    unawaited(Settings.instance.sync());
    ShareService.instance.onIncoming = () {
      if (!ShareScreen.visible) {
        navigatorKey.currentState?.push(MaterialPageRoute<void>(builder: (_) => const ShareScreen()));
      }
    };
    Native.onOpenUrl = (url) {
      navigatorKey.currentState?.popUntil((r) => r.isFirst);
      Tabs.instance.open(url: url);
    };
    if (Native.initialUrl != null) Tabs.instance.open(url: Native.initialUrl);
  }
  runApp(const BrowserApp());
  // TV đang mở app thì đã có thông báo nổi; hệ thống Android TV không hiện thông báo của Firebase.
  // Máy tính: Firebase không có bản Windows, Linux; macOS cần chứng chỉ Apple trả phí.
  if (!Native.isTv && !Native.isDesktop) unawaited(Push.start(_openChat));
}

/// Cửa sổ riêng tư trên máy tính: chỉ duyệt web. Tin nhắn, gửi tệp, điều khiển TV do cửa sổ chính lo.
void _startPrivate() {
  // Hết phiên đăng nhập: cửa sổ chính tự xử lý, ở đây chỉ ngừng đồng bộ.
  Api.instance.onUnauthorized = () => Api.instance.token = null;
  if (prefs.getInt('ad_level') case final level?) unawaited(Settings.instance.applyAdLevel(level));
  Native.onPrivateDownload = PrivateFiles.instance.onDownload;
  Tabs.instance.load();
  unawaited(Bookmarks.private.sync());
  runApp(const BrowserApp());
}

/// Mở cuộc trò chuyện từ thông báo.
void _openChat(String thread) => WidgetsBinding.instance.addPostFrameCallback((_) {
  if (Native.isTv || !Account.instance.loggedIn) return;
  navigatorKey.currentState
    ?..popUntil((r) => r.isFirst)
    ..push(MaterialPageRoute<void>(builder: (_) => ChatScreen(thread)));
});

class BrowserApp extends StatelessWidget {
  const BrowserApp({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Spaces.instance, builder: (_, _) => _app());

  static final _depth = PageDepth();

  /// Màu chủ đạo của app theo space đang mở.
  Widget _app() => MaterialApp(
    title: AppConfig.appName,
    debugShowCheckedModeBanner: false,
    navigatorKey: navigatorKey,
    navigatorObservers: [if (Native.isDesktop) _depth],
    scaffoldMessengerKey: messengerKey,
    theme: buildTheme(Brightness.light, seed: Spaces.instance.current.tint),
    darkTheme: buildTheme(Brightness.dark, seed: Spaces.instance.current.tint),
    // TV đặt trong phòng tối, xem từ xa: luôn dùng nền tối.
    // Cửa sổ riêng tư luôn tối để phân biệt với cửa sổ thường.
    themeMode: Native.isTv || Native.privateWindow ? ThemeMode.dark : ThemeMode.system,
    builder: (context, child) {
      final app = AppLock(
        child: Native.privateWindow ? child! : ChatBanner(onOpen: _openChat, child: child!),
      );
      return Native.isDesktop ? WindowFrame(child: app) : app;
    },
    home: Native.isTv ? const TvShell() : const _MobileRoot(),
  );
}

class _MobileRoot extends StatelessWidget {
  const _MobileRoot();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Account.instance,
    builder: (context, _) =>
        Account.instance.needsLogin && !Native.privateWindow ? const LoginScreen(first: true) : const BrowserScreen(),
  );
}
