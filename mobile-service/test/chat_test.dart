import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xueling/chat.dart';
import 'package:xueling/session.dart';
import 'package:xueling/translations.dart';

class ChatSocket extends StreamView<dynamic> implements WebSocket {
  ChatSocket(super.stream);
  final sent = <String>[];

  @override
  void add(dynamic data) => sent.add(data as String);

  @override
  Future<void> close([int? code, String? reason]) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class ChatSession extends Session {
  final ChatSocket socket;
  ChatSession(this.socket);

  @override
  Future<WebSocket> openChat(int bookingId) async => socket;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadTranslations);

  testWidgets('Send once and clear the draft only after commit', (
    tester,
  ) async {
    final frames = StreamController<String>();
    final socket = ChatSocket(frames.stream);
    await tester.pumpWidget(
      MaterialApp(home: BookingChat(ChatSession(socket), 42, 'Дом')),
    );
    frames.add('{"messages":[]}');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Привет');
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pump();
    expect(socket.sent, ['Привет']);
    expect(find.text('Привет'), findsOneWidget);
    frames.add('{"saved":true}');
    await tester.pump();
    expect(find.text('Привет'), findsNothing);
    frames.add(
      '{"messages":[{"mine":false,"text":"你好","sent_at":"2026-01-01T10:00:00Z"}]}',
    );
    await tester.pumpAndSettle();
    expect(find.text('你好'), findsOneWidget);
    await frames.close();
    await tester.pumpWidget(const SizedBox());
  });
}
