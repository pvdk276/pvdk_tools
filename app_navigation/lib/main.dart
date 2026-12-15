import 'package:flutter/material.dart';

import 'core/auth.dart';
import 'core/driving_mode.dart';
import 'core/nav_key.dart';
import 'core/road_tracker.dart';
import 'core/settings.dart';
import 'core/sync.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'widgets/road_info_bar.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Auth.instance.load();
  await AppSettings.instance.load();
  // Đã đăng nhập: đồng bộ yêu thích + ghi chú (dùng dữ liệu trên máy trước, không chờ mạng).
  SyncService.instance.start();
  // Đã có quyền vị trí từ lần trước thì hiện thông tin đường ngay.
  RoadTracker.instance.start();
  // Nghe kết nối Android Auto để tự mở Chế độ lái xe.
  DrivingMode.instance.init();
  runApp(const NavigationApp());
}

class NavigationApp extends StatelessWidget {
  const NavigationApp({super.key});

  static ThemeData _theme(Brightness b) {
    final dark = b == Brightness.dark;
    final cs = ColorScheme.fromSeed(seedColor: const Color(0xFF007AFF), brightness: b).copyWith(
      primary: dark ? const Color(0xFF0A84FF) : const Color(0xFF007AFF),
      // Nền nhóm kiểu iOS: xám nhạt, thẻ trắng nổi lên.
      surfaceContainerLow: dark ? Colors.black : const Color(0xFFF2F2F7),
      surfaceContainerLowest: dark ? const Color(0xFF1C1C1E) : Colors.white,
      surfaceContainerHighest: dark ? const Color(0xFF2C2C2E) : const Color(0xFFE5E5EA),
    );
    return ThemeData(
      colorScheme: cs,
      scaffoldBackgroundColor: cs.surfaceContainerLow,
      appBarTheme: AppBarTheme(backgroundColor: cs.surfaceContainerLow, surfaceTintColor: Colors.transparent),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: cs.surfaceContainerLowest),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'KP Auto',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      // Lần đầu mở app: màn đăng nhập (có nút dùng ngay không đăng nhập).
      home: ListenableBuilder(
        listenable: Auth.instance,
        builder: (_, _) => Auth.instance.needsLogin ? const LoginScreen() : const HomeScreen(),
      ),
      navigatorKey: navigatorKey,
      // Thanh thông tin đường luôn ở đáy mọi màn hình; ẩn khi bàn phím mở để không che ô nhập.
      // Giữ cấu trúc cây cố định (chỉ ẩn/hiện) để Navigator không bị gắn lại khi bàn phím bật/tắt.
      builder: (context, child) {
        final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
        final listenable = Listenable.merge([DrivingMode.instance, AppSettings.instance, RoadInfoBar.topRoadBars]);
        // Chế độ lái xe đã hiện thông tin to toàn màn hình: ẩn thanh nhỏ. Đang kết nối Android Auto mà màn hiện tại
        // đã có thanh tên đường ở trên (Bản đồ biển báo): chỉ giữ thanh trên. Có thể tắt hẳn trong Cài đặt.
        bool showBar() {
          final d = DrivingMode.instance;
          final topBar = d.carConnected && RoadInfoBar.topRoadBars.value > 0;
          return !keyboard && !d.active && !topBar && AppSettings.instance.showRoadBar;
        }

        return Column(
          children: [
            Expanded(
              child: ListenableBuilder(
                listenable: listenable,
                builder: (context, _) => MediaQuery.removePadding(context: context, removeBottom: showBar(), child: child!),
              ),
            ),
            ListenableBuilder(
              listenable: listenable,
              builder: (_, bar) => Visibility(visible: showBar(), maintainState: true, child: bar!),
              child: const RoadInfoBar(),
            ),
          ],
        );
      },
    );
  }
}
