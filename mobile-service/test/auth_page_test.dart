import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xueling/main.dart';
import 'package:xueling/session.dart';
import 'package:xueling/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadTranslations);

  testWidgets('Failed login keeps form open and registration signs in', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({'language': 'ru'});
    final prefs = await SharedPreferences.getInstance();
    final client = Dio();
    final calls = <RequestOptions>[];
    client.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          calls.add(request);
          if (request.uri.path.endsWith('/login')) {
            handler.reject(
              DioException.badResponse(
                statusCode: 401,
                requestOptions: request,
                response: Response(
                  requestOptions: request,
                  statusCode: 401,
                  data: {'code': 'invalid_credentials'},
                ),
              ),
            );
          } else {
            handler.resolve(
              Response(
                requestOptions: request,
                statusCode: 201,
                data: {
                  'access_token': 'test',
                  'refresh_token': 'test-refresh',
                  'expires_in': 300,
                },
              ),
            );
          }
        },
      ),
    );
    final session = Session(client: client);
    await tester.pumpWidget(GuideApp(prefs, session: session));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Войти или зарегистрироваться'));
    await tester.pumpAndSettle();
    expect(find.text('Продолжить с Google'), findsOneWidget);
    await tester.enterText(
      find.byType(TextFormField).first,
      'test@example.org',
    );
    await tester.enterText(find.byType(TextFormField).last, 'test-password');
    await tester.tap(find.widgetWithText(FilledButton, 'Войти'));
    await tester.pumpAndSettle();
    expect(find.text('Неверная почта или пароль.'), findsOneWidget);
    await tester.tap(find.text('Нет аккаунта? Зарегистрироваться'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).first,
      'test@example.org',
    );
    await tester.enterText(find.byType(TextFormField).last, 'test-password');
    await tester.tap(find.widgetWithText(FilledButton, 'Создать аккаунт'));
    await tester.pumpAndSettle();
    expect(calls.map((e) => e.uri.path), [
      '/api/v1/auth/login',
      '/api/v1/auth/register',
    ]);
    expect(session.signedIn, isTrue);
    expect(find.text('Выйти'), findsOneWidget);
  });
}
