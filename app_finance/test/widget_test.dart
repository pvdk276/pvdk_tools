import 'package:app_finance/core/format.dart';
import 'package:app_finance/main.dart';
import 'package:app_finance/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() => initializeDateFormatting('vi_VN'));

  test('định dạng tiền Việt Nam', () {
    expect(money(1250000), '1.250.000 ₫');
    expect(money('2000000.00', symbol: false), '2.000.000');
    expect(parseMoney('1.250.000'), 1250000);
    expect(moneyShort(1200000000), '1,2 tỷ');
    expect(dateVn('2026-12-02'), '02/12/2026');
  });

  testWidgets('chưa đăng nhập thì hiện màn hình đăng nhập', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ChangeNotifierProvider(create: (_) => AppState(prefs), child: const FamilyFinanceApp()));
    await tester.pumpAndSettle();

    expect(find.text('Family Finance'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Đăng nhập'), findsOneWidget);
  });
}
