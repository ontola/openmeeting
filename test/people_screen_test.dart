// The clerk's "Leden en rollen": a council on this device only offers to go
// on the server; once there, it offers join links instead.
import 'package:atomic_store/atomic_store.dart';
import 'package:atomic_store/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/ui/app.dart';
import 'package:openmeeting/ui/doc_thumb.dart';
import 'package:openmeeting/ui/people_screen.dart';

void main() {
  late InMemoryBackend backend;
  late Council c;

  setUpAll(() {
    DocThumb.renderPdfs = false;
    return initializeDateFormatting('nl');
  });

  setUp(() async {
    backend = InMemoryBackend();
    final store = Store(backend: backend);
    final drives = await seedDemo(store, now: DateTime.now());
    backend.agent = drives.me;
    c = Council(store, drives);
    await c.load();
  });

  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  Future<void> openPeople(WidgetTester tester, Widget app) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    tester
        .state<NavigatorState>(find.byType(Navigator).last)
        .push(MaterialPageRoute<void>(builder: (_) => const PeopleScreen()));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
  }

  testWidgets('a council on this device only can be put on the server',
      (tester) async {
    var calls = 0;
    await openPeople(
        tester,
        OpenMeetingApp(
            council: c,
            putOnServer: () async {
              calls++;
              return 'Verbind eerst met de server van je gemeente.';
            }));
    expect(find.text('Deze gemeente staat alleen op dit toestel'),
        findsOneWidget);
    expect(find.byTooltip(RegExp('^Uitnodiging voor')), findsNothing);
    await tester.tap(find.text('Op de server zetten'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(calls, 1);
    // What went wrong stays on screen, and the button can be tried again.
    expect(find.text('Verbind eerst met de server van je gemeente.'),
        findsOneWidget);
    expect(find.text('Op de server zetten'), findsOneWidget);
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  });

  testWidgets('a council on a server offers join links, not the move',
      (tester) async {
    await openPeople(
        tester,
        OpenMeetingApp(
            council: c,
            invite: (claim) async =>
                (server: 'https://example.org', invite: 'x')));
    expect(find.text('Deze gemeente staat alleen op dit toestel'),
        findsNothing);
    expect(find.byTooltip(RegExp('^Uitnodiging voor')), findsWidgets);
  });
}
