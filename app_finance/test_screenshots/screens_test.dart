// Chụp ảnh giao diện với dữ liệu mẫu (không phải test hồi quy).
// ignore_for_file: invalid_use_of_visible_for_testing_member
// Chạy: flutter test test_screenshots --update-goldens  → ảnh ở test_screenshots/goldens/
import 'dart:io';

import 'package:app_finance/core/api_client.dart';
import 'package:app_finance/main.dart';
import 'package:app_finance/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures.dart';

class FakeApi extends ApiClient {
  FakeApi() : super(baseUrl: 'http://demo/api', token: 'demo') {
    familyId = 1;
  }

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    final p = path.replaceFirst('finance/families/1', '').replaceFirst(RegExp(r'^/'), '');
    if (p == 'budgets') return query?['type'] == 'income' ? incomeBudgets : expenseBudgets;
    final r = fixtures[p];
    if (r == null) throw ApiException('No fixture for $p');
    return r;
  }
}

Future<void> _loadFonts() async {
  final home = Platform.environment['HOME'];
  final candidates = [
    '$home/snap/flutter/common/flutter/bin/cache/artifacts/material_fonts',
    '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts',
  ];
  final dir = candidates.firstWhere((d) => Directory(d).existsSync());
  ByteData read(String f) => ByteData.view(File('$dir/$f').readAsBytesSync().buffer);
  final roboto = FontLoader('Roboto');
  for (final f in [
    'Roboto-Regular.ttf',
    'Roboto-Medium.ttf',
    'Roboto-Bold.ttf',
    'Roboto-Black.ttf',
    'Roboto-Italic.ttf',
    'Roboto-BlackItalic.ttf',
  ]) {
    roboto.addFont(Future.value(read(f)));
  }
  await roboto.load();
  final icons = FontLoader('MaterialIcons')..addFont(Future.value(read('MaterialIcons-Regular.otf')));
  await icons.load();
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('vi_VN');
    await _loadFonts();
  });

  Future<void> boot(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final s = AppState(prefs, api: FakeApi())
      ..family = family
      ..month = DateTime(2026, 12);
    await tester.pumpWidget(ChangeNotifierProvider.value(value: s, child: const FamilyFinanceApp()));
    await tester.pumpAndSettle();
  }

  Future<void> shot(WidgetTester tester, String name) async {
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
  }

  testWidgets('screens', (tester) async {
    await boot(tester);
    await shot(tester, '1_dashboard');
    await tester.drag(find.byType(ListView).last, const Offset(0, -700));
    await shot(tester, '1b_dashboard_scrolled');
    await tester.drag(find.byType(ListView).last, const Offset(0, -700));
    await shot(tester, '1c_dashboard_members');
    await tester.drag(find.byType(ListView).last, const Offset(0, 1400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Báo cáo năm 2026'));
    await shot(tester, '1d_year_report');
    await tester.drag(find.byType(ListView).last, const Offset(0, -900));
    await shot(tester, '1e_year_report_months');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.receipt_long_outlined));
    await shot(tester, '2_transactions');

    await tester.tap(find.byIcon(Icons.folder_copy_rounded));
    await shot(tester, '2b_expense_groups');
    await tester.tap(find.text('Đi về Tết'));
    await shot(tester, '2c_expense_group_detail');
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.donut_large_outlined));
    await shot(tester, '3_budget');
    await tester.drag(find.byType(ListView).last, const Offset(0, -700));
    await shot(tester, '3b_budget_scrolled');
    await tester.drag(find.byType(ListView).last, const Offset(0, 700));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lập kế hoạch'));
    await shot(tester, '3c_plan');
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.account_balance_wallet_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.credit_card_rounded).first);
    await shot(tester, '4_cards');
    await tester.tap(find.byIcon(Icons.house_rounded).first);
    await shot(tester, '5_loans');

    await tester.tap(find.byIcon(Icons.grid_view_outlined));
    await shot(tester, '6_settings');

    await tester.tap(find.byIcon(Icons.space_dashboard_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FloatingActionButton));
    await shot(tester, '7_add_transaction');
    await tester.drag(find.byType(ListView).last, const Offset(0, -1400));
    await shot(tester, '7b_add_transaction_plan');
  });
}
