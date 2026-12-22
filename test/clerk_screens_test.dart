// The clerk's screens: plan a meeting as a concept, check and publish it,
// note the decisions. With the accessibility guidelines on each.
import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/ui/app.dart';
import 'package:openmeeting/ui/decisions_screen.dart';
import 'package:openmeeting/ui/doc_thumb.dart';
import 'package:openmeeting/ui/meeting_screen.dart';
import 'package:openmeeting/ui/role.dart';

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
    viewAsClerk.value = true;
  });

  tearDown(() {
    viewAsClerk.value = false;
    c.dispose();
    backend.dispose();
  });

  Future<void> settle(WidgetTester tester) =>
      tester.pumpAndSettle(const Duration(milliseconds: 100));

  Future<void> pumpApp(WidgetTester tester, Size size,
      {double textScale = 1}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(OpenMeetingApp(council: c));
    await settle(tester);
  }

  void push(WidgetTester tester, Route<void> route) =>
      tester.state<NavigatorState>(find.byType(Navigator).last).push(route);

  Future<String> concept() async {
    final m = await c.createMeeting(
        gremium: c.gremia.firstWhere((g) => g.name == 'Gemeenteraad').subject,
        name: 'Raad van december',
        start: DateTime.now().add(const Duration(days: 9)),
        concept: true);
    await c.addItem(m, name: 'Opening', kind: ItemKind.kop);
    final i = await c.addItem(m, name: 'Vaststellen begroting');
    await c.addDoc(i, name: 'Raadsvoorstel begroting');
    await c.addItem(m, name: 'Kwartelplein');
    return m;
  }

  testWidgets(
      'a new meeting starts as a concept, and is published after a check',
      (tester) async {
    await pumpApp(tester, const Size(1280, 900));
    await tester.tap(find.byType(FloatingActionButton));
    await settle(tester);
    expect(find.textContaining('begint als concept'), findsOneWidget);
    await tester.tap(find.text('Bewaren'));
    await settle(tester);
    final m = c.concepts.single.subject;
    expect(
        find.text('Alleen de griffie ziet deze vergadering.'), findsOneWidget);

    await tester.tap(find.text('Controleren en publiceren'));
    await settle(tester);
    expect(find.text('De agenda is nog leeg'), findsOneWidget);
    await tester.tap(find.text('Toch publiceren'));
    await settle(tester);
    expect(c.isConcept(m), isFalse);
    expect(find.text('Leden attenderen'), findsOneWidget);
    expect(find.text('Controleren en publiceren'), findsNothing);
  });

  testWidgets('publishing on a phone says so, and offers to tell the members',
      (tester) async {
    final m = await concept();
    await pumpApp(tester, const Size(400, 860));
    push(tester, MeetingScreen.route(m));
    await settle(tester);
    await tester.tap(find.text('Controleren en publiceren'));
    await settle(tester);
    await tester.tap(find.text('Toch publiceren'));
    await settle(tester);
    expect(find.text('Raad van december is gepubliceerd'), findsOneWidget);
    await tester.tap(find.text('Leden attenderen'));
    await settle(tester);
    expect(find.text('Agenda gepubliceerd: Raad van december'), findsOneWidget);
  });

  testWidgets('a member sees no concept in the list', (tester) async {
    await concept();
    await pumpApp(tester, const Size(1280, 2000));
    expect(find.text('Raad van december'), findsOneWidget);
    viewAsClerk.value = false;
    await settle(tester);
    expect(find.text('Raad van december'), findsNothing);
  });

  testWidgets('dragging an item changes the order', (tester) async {
    final m = await concept();
    await pumpApp(tester, const Size(1280, 1000));
    push(tester, MeetingScreen.route(m));
    await settle(tester);
    final handle = find.byIcon(Icons.drag_indicator).last;
    final g = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 10; i++) {
      await g.moveBy(const Offset(0, -30));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await g.up();
    await settle(tester);
    expect(c.agenda(m).map((i) => i.name),
        ['Kwartelplein', 'Opening', 'Vaststellen begroting']);
    expect(c.agenda(m).map((i) => i.number), ['1', '2', '3']);
  });

  testWidgets('decisions are noted in one go, and close the meeting',
      (tester) async {
    final m = await concept();
    await c.publish(m);
    await pumpApp(tester, const Size(1000, 1200));
    push(tester, DecisionsScreen.route(m));
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, 'Unaniem vastgesteld');
    await tester.tap(find.byTooltip('Veelgebruikte besluiten').last);
    await settle(tester);
    await tester.tap(find.text('Aangehouden'));
    await settle(tester);
    // Nothing is written until the clerk keeps it.
    expect(c.agenda(m).map((i) => i.decision), ['', '', '']);
    await tester.tap(find.text('Bewaren en vergadering sluiten'));
    await settle(tester);
    expect(c.agenda(m).map((i) => i.decision),
        ['', 'Unaniem vastgesteld', 'Aangehouden']);
    expect(c.meeting(m)!.state, MeetingState.ended);
    expect(decisionsText(c, c.meeting(m)!),
        contains('Besluit: Unaniem vastgesteld'));
  });

  test('the text of the list keeps besloten items to a mention', () async {
    final m = await concept();
    final i = c.agenda(m).last;
    await c.setDecisions({i.subject: 'Grond gekocht voor 2 miljoen'});
    await c.setItemSecrecy(i.subject, Secrecy.besloten);
    final text = decisionsText(c, c.meeting(m)!);
    expect(text, contains('3. Besloten agendapunt'));
    expect(text, isNot(contains('Kwartelplein')));
    expect(text, isNot(contains('miljoen')));
  });

  for (final (name, size) in [
    ('phone', Size(400, 860)),
    ('desktop', Size(1280, 900)),
  ]) {
    Future<void> walk(
        WidgetTester tester, Future<void> Function(String) visit) async {
      final m = await concept();
      push(tester, MeetingScreen.route(m));
      await settle(tester);
      await visit('Concept');
      await tester.ensureVisible(find.text('Controleren en publiceren'));
      await settle(tester);
      await tester.tap(find.text('Controleren en publiceren'));
      await settle(tester);
      await visit('Publiceren');
      await tester.tap(find.text('Annuleren'));
      await settle(tester);
      push(tester, DecisionsScreen.route(m));
      await settle(tester);
      await visit('Besluiten');
    }

    testWidgets('the guidelines: $name', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester, size);
      final found = <String>[];
      await walk(tester, (where) async {
        for (final g in [
          textContrastGuideline,
          androidTapTargetGuideline,
          labeledTapTargetGuideline
        ]) {
          final r = await g.evaluate(tester);
          if (!r.passed) found.add('[$where] ${r.reason}');
        }
      });
      handle.dispose();
      expect(found, isEmpty, reason: found.join('\n\n'));
    });

    testWidgets('text at 200% fits: $name', (tester) async {
      await pumpApp(tester, size, textScale: 2);
      await walk(tester, (where) async {
        final e = tester.takeException();
        if (e is FlutterError) debugPrint(e.toStringDeep());
        expect(e, isNull, reason: where);
      });
    });
  }
}
