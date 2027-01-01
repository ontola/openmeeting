import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openmeeting/reporting.dart';
import 'package:openmeeting/ui/feedback.dart';
import 'package:openmeeting/ui/theme.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

const _ctx = FeedbackContext(
    screen: 'Vergaderingen', version: '0.1.0+7', platform: 'android');

Widget _host(Widget child) => MaterialApp(
    theme: omTheme(Brightness.light), home: Scaffold(body: child));

void main() {
  test('reads a DSN', () {
    final d = parseDsn('https://abc@o1.ingest.us.sentry.io/42')!;
    expect(d.key, 'abc');
    expect(d.host, 'https://o1.ingest.us.sentry.io');
    expect(d.project, '42');
    expect(parseDsn(''), isNull);
    expect(parseDsn('not a dsn'), isNull);
  });

  test('a feedback envelope holds the message and the shown context only',
      () async {
    late http.Request sent;
    final client = MockClient((r) async {
      sent = r;
      return http.Response('{}', 200);
    });
    await sendFeedback(
        message: 'De knop doet niets\nBij agendapunt 3',
        email: 'a@example.org',
        context: _ctx,
        client: client,
        dsn: 'https://abc@o1.ingest.us.sentry.io/42');
    expect(sent.url.toString(),
        'https://o1.ingest.us.sentry.io/api/42/envelope/');
    expect(sent.headers['X-Sentry-Auth'], contains('sentry_key=abc'));
    final lines = sent.body.split('\n');
    expect(jsonDecode(lines[1]), {'type': 'event'});
    final event = jsonDecode(lines[2]) as Map<String, dynamic>;
    expect(event['release'], 'io.ontola.openmeeting@0.1.0+7');
    expect(event['message'], {'formatted': 'Feedback: De knop doet niets'});
    expect(event['fingerprint'], ['feedback', event['event_id']]);
    expect(event['tags'], {
      'soort': 'feedback',
      'screen': 'Vergaderingen',
      'version': '0.1.0+7',
      'platform': 'android',
    });
    expect(event['extra'], {'feedback': 'De knop doet niets\nBij agendapunt 3'});
    expect(event['user'], {'email': 'a@example.org'});
    expect(event.keys.toSet(), {
      'event_id', 'timestamp', 'platform', 'level', 'release', //
      'environment', 'message', 'fingerprint', 'tags', 'extra', 'user'
    });
  });

  test('without a reply address the feedback holds no user', () {
    final body = feedbackEnvelope(
        dsn: parseDsn('https://abc@monitor.example.org/9')!,
        message: 'x' * 300,
        context: _ctx,
        environment: 'development',
        eventId: 'a' * 32,
        now: DateTime(2027));
    final event = jsonDecode(body.split('\n')[2]) as Map<String, dynamic>;
    expect(event.containsKey('user'), isFalse);
    expect(event['message'], {'formatted': 'Feedback: ${'x' * 99}…'});
    expect(event['extra'], {'feedback': 'x' * 300});
  });

  test('a refused feedback throws', () async {
    final client = MockClient((_) async => http.Response('', 429));
    expect(
        sendFeedback(
            message: 'x',
            context: _ctx,
            client: client,
            dsn: 'https://abc@o1.ingest.us.sentry.io/42'),
        throwsStateError);
  });

  test('only lifecycle breadcrumbs go along with an error', () {
    final hint = Hint();
    expect(keepBreadcrumb(Breadcrumb(category: 'app.lifecycle'), hint),
        isNotNull);
    expect(
        keepBreadcrumb(
            Breadcrumb.userInteraction(subCategory: 'click', viewId: 'x'),
            hint),
        isNull);
    expect(
        keepBreadcrumb(
            Breadcrumb.http(url: Uri.parse('https://x/y?id=1'), method: 'GET'),
            hint),
        isNull);
    expect(keepBreadcrumb(Breadcrumb.console(message: 'stuk 12'), hint),
        isNull);
  });

  testWidgets('shows what goes along, sends, and thanks', (tester) async {
    String? gotMessage;
    String? gotEmail;
    await tester.pumpWidget(_host(FeedbackDialog(
      context: _ctx,
      enabled: true,
      send: ({required message, email, required context}) async {
        gotMessage = message;
        gotEmail = email;
      },
    )));
    expect(find.text('Scherm: Vergaderingen'), findsOneWidget);
    expect(find.text('Appversie: 0.1.0+7'), findsOneWidget);
    expect(find.text('Platform: android'), findsOneWidget);

    final send = find.byKey(const Key('feedback-send'));
    expect(tester.widget<FilledButton>(send).onPressed, isNull);

    await tester.enterText(
        find.byKey(const Key('feedback-message')), ' Graag een donkere modus ');
    await tester.enterText(find.byKey(const Key('feedback-email')), 'geen');
    await tester.pump();
    await tester.tap(send);
    await tester.pump();
    expect(find.text('Vul een geldig e-mailadres in'), findsOneWidget);
    expect(gotMessage, isNull);

    await tester.enterText(
        find.byKey(const Key('feedback-email')), 'a@example.org');
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(gotMessage, 'Graag een donkere modus');
    expect(gotEmail, 'a@example.org');
    expect(find.byKey(const Key('feedback-sent')), findsOneWidget);
  });

  testWidgets('keeps the text when sending fails', (tester) async {
    await tester.pumpWidget(_host(FeedbackDialog(
      context: _ctx,
      enabled: true,
      send: ({required message, email, required context}) async =>
          throw StateError('offline'),
    )));
    await tester.enterText(find.byKey(const Key('feedback-message')), 'Hoi');
    await tester.pump();
    await tester.tap(find.byKey(const Key('feedback-send')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('feedback-failed')), findsOneWidget);
    expect(find.text('Hoi'), findsOneWidget);
  });

  testWidgets('without a DSN points to email', (tester) async {
    await tester.pumpWidget(
        _host(const FeedbackDialog(context: _ctx, enabled: false)));
    expect(find.byKey(const Key('feedback-unavailable')), findsOneWidget);
  });
}
