import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xueling/main.dart';
import 'package:xueling/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadTranslations);

  test('All translations have matching keys and placeholders', () async {
    Future<Map<String, dynamic>> read(String locale) async =>
        jsonDecode(await rootBundle.loadString('assets/i18n/$locale.json'));
    final ru = await read('ru');
    final zh = await read('zh');
    expect(zh.keys, unorderedEquals(ru.keys));
    final params = RegExp(r'\{\w+\}');
    for (final key in ru.keys) {
      expect(translate(key, 'ru'), ru[key]);
      expect(translate(key, 'zh'), zh[key]);
      expect(
        params.allMatches(ru[key]).map((m) => m[0]),
        unorderedEquals(params.allMatches(zh[key]).map((m) => m[0])),
      );
    }
  });

  test('Manual preference wins over geo, device region and language', () {
    expect(
      resolveLanguage('ru', const Locale('zh', 'CN'), country: 'CN'),
      'ru',
    );
    expect(
      resolveLanguage(null, const Locale('ru', 'RU'), country: 'CN'),
      'zh',
    );
    expect(resolveLanguage(null, const Locale('en', 'CN')), 'zh');
    expect(resolveLanguage(null, const Locale('zh', 'US')), 'zh');
    expect(resolveLanguage('unknown', const Locale('en')), 'ru');
  });

  testWidgets('Switching back to automatic clears the manual override', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'language': 'ru'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(GuideApp(prefs, country: 'CN'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Язык'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Автоматически'));
    await tester.pumpAndSettle();
    expect(find.text('预订住宿'), findsOneWidget);
    expect(prefs.containsKey('language'), isFalse);
  });

  testWidgets('Existing plans follow the selected language across restarts', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'plan': <String>['2026-12-20 · 山间木屋'],
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(GuideApp(prefs));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Забронировать жилье'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Мой план'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Дом в горах'), findsOneWidget);
    await tester.tap(find.byTooltip('Язык'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('简体中文'));
    await tester.pumpAndSettle();
    expect(find.textContaining('山间木屋'), findsOneWidget);
    expect(prefs.getStringList('plan'), ['2026-12-20 · 山间木屋']);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(GuideApp(prefs));
    await tester.pumpAndSettle();
    await tester.tap(find.text('预订住宿'));
    await tester.pumpAndSettle();
    expect(find.text('探索'), findsOneWidget);
    await tester.tap(find.byTooltip('语言'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Русский'));
    await tester.pumpAndSettle();
    expect(find.text('Каталог'), findsOneWidget);
  });
}
