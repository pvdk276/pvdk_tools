import 'package:shared_preferences/shared_preferences.dart';

/// Bộ nhớ cục bộ, nạp một lần khi mở app.
late final SharedPreferences prefs;

Future<void> initStore() async => prefs = await SharedPreferences.getInstance();
