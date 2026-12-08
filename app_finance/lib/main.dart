import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/theme.dart';
import 'screens/family_select_screen.dart';
import 'screens/home_shell.dart';
import 'screens/login_screen.dart';
import 'state/app_state.dart';
import 'widgets/ai_assistant.dart';
import 'widgets/app_lock.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('vi_VN');
  final prefs = await SharedPreferences.getInstance();
  runApp(ChangeNotifierProvider(create: (_) => AppState(prefs), child: const FamilyFinanceApp()));
}

class FamilyFinanceApp extends StatelessWidget {
  const FamilyFinanceApp({super.key});

  @override
  Widget build(BuildContext context) {
    final color = context.select<AppState, int?>((s) => s.themeColor);
    final mode = context.select<AppState, String>((s) => s.themeMode);
    final seed = color != null ? Color(color) : AppColors.seed;
    return MaterialApp(
      title: 'Family Finance',
      // Trợ lý AI nổi trên mọi màn hình (nằm trên Navigator, mở chat qua aiNavigatorKey).
      navigatorKey: aiNavigatorKey,
      navigatorObservers: [AiRouteObserver.instance],
      // Khóa bằng mã nằm trên cùng: che cả trợ lý.
      builder: (context, child) => AppLock(child: AiOverlay(child: child!)),
      themeMode: switch (mode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      debugShowCheckedModeBanner: false,
      locale: const Locale('vi', 'VN'),
      supportedLocales: const [Locale('vi', 'VN'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: buildTheme(Brightness.light, seed: seed),
      darkTheme: buildTheme(Brightness.dark, seed: seed),
      home: const _Root(),
    );
  }
}

class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    if (!s.loggedIn) return const LoginScreen();
    if (!s.hasFamily) return const FamilySelectScreen();
    return const HomeShell();
  }
}
