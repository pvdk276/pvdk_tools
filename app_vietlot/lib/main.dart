import 'package:flutter/material.dart';

import 'core/theme.dart';
import 'screens/home_shell.dart';
import 'state/app_state.dart';
import 'widgets/common.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState()..init();
  runApp(VietlottApp(state: state));
}

class VietlottApp extends StatelessWidget {
  const VietlottApp({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: Builder(
        builder: (context) {
          // Màu nhấn đổi theo loại hình đang chọn.
          final seed = AppScope.of(context).game.color;
          return MaterialApp(
            title: 'Vietlott Thống kê',
            debugShowCheckedModeBanner: false,
            theme: buildTheme(Brightness.light, seed: seed),
            darkTheme: buildTheme(Brightness.dark, seed: seed),
            home: const HomeShell(),
          );
        },
      ),
    );
  }
}
