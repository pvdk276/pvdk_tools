import 'dart:io';
import 'package:app_browser/browser/bookmarks.dart';
import 'package:app_browser/browser/tabs.dart';
import 'package:app_browser/core/store.dart';
import 'package:app_browser/core/theme.dart';
import 'package:app_browser/screens/mobile/address_bar.dart';
import 'package:app_browser/screens/mobile/wide_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
void main() {
  testWidgets('bar', (t) async {
    t.view.physicalSize = const Size(1200, 700); t.view.devicePixelRatio = 1; addTearDown(t.view.reset);
    await t.runAsync(() async {
      final f = Directory('/usr/share/fonts').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('DejaVuSans.ttf') || f.path.endsWith('NotoSans-Regular.ttf')).first;
      for (final n in ['Roboto', 'KP']) { await (FontLoader(n)..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())))).load(); }
    });
    SharedPreferences.setMockInitialValues({});
    await t.runAsync(initStore);
    History.instance.items = [const PageLink('https://vnexpress.net/a', 'VnExpress tin nhanh'), const PageLink('https://www.google.com', 'Google'), const PageLink('https://tuoitre.vn', 'Tuổi Trẻ')];
    Tabs.instance.load();
    var outside = 0;
    await t.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(Brightness.dark), home: Scaffold(body: Stack(children: [
      Positioned.fill(child: GestureDetector(onTap: () => outside++, child: const ColoredBox(color: Colors.white))),
      ListenableBuilder(listenable: Tabs.instance.current, builder: (_, _) => WideBar(Tabs.instance.current, onMenu: () {})),
    ]))));
    await t.tap(find.text('Tìm hoặc nhập địa chỉ')); await t.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Google'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown); await t.pump();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('tmp_bar.png'));
    await t.tapAt(const Offset(600, 600)); await t.pumpAndSettle();
    expect(find.byType(TextField), findsNothing); expect(outside, 0);
    AddressBar.edit!(); await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'tuoi'); await t.pumpAndSettle();
    expect(find.text('Tuổi Trẻ'), findsOneWidget); expect(find.text('Google'), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.escape); await t.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(t.takeException(), isNull);
    await t.pump(const Duration(seconds: 2));
  });
}
