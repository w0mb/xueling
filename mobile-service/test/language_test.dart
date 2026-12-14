import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xueling/main.dart';

void main() {
  testWidgets('Existing plans follow the selected language across restarts', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'plan': <String>['2026-12-20 · 山间木屋'],
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(GuideApp(prefs));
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
    expect(find.text('探索'), findsOneWidget);
    await tester.tap(find.byTooltip('语言'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Русский'));
    await tester.pumpAndSettle();
    expect(find.text('Каталог'), findsOneWidget);
  });
}
