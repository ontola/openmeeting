// The side bar on a wide window: the next meeting and the documents opened
// last, one click away.
import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/recent_docs.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/ui/app.dart';
import 'package:openmeeting/ui/doc_thumb.dart';
import 'package:openmeeting/ui/document_screen.dart';
import 'package:openmeeting/ui/focus_ring.dart';
import 'package:openmeeting/ui/meeting_screen.dart';
import 'package:openmeeting/ui/search_screen.dart';
import 'package:openmeeting/ui/side_bar.dart';

import 'support/a11y.dart';

void main() {
  test('keeps the latest documents first, each once, and saves them', () {
    final saved = <List<String>>[];
    final r = RecentDocs(initial: ['a', 'b'], save: saved.add);
    r.add('a');
    expect(saved, isEmpty);
    r.add('b');
    r.add('c');
    expect(r.value, ['c', 'b', 'a']);
    expect(saved.last, r.value);
    for (var i = 0; i < 30; i++) {
      r.add('$i');
    }
    expect(r.value, hasLength(RecentDocs.max));
  });

  group('with the demo council', () {
    late InMemoryBackend backend;
    late Council c;

    setUpAll(() async {
      DocThumb.renderPdfs = false;
      await initializeDateFormatting('nl');
    });

    setUp(() async {
      FakePdf.install();
      recentDocs.value = RecentDocs();
      backend = InMemoryBackend();
      final store = Store(backend: backend);
      final drives = await seedDemo(store, now: DateTime.now());
      backend.agent = drives.me;
      c = Council(store, drives);
      await c.load();
    });

    tearDown(() {
      recentDocs.value = RecentDocs();
      c.dispose();
      backend.dispose();
    });

    Future<void> settle(WidgetTester t) =>
        t.pumpAndSettle(const Duration(milliseconds: 100));

    Future<void> pump(WidgetTester t, Size size) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(OpenMeetingApp(council: c));
      await settle(t);
    }

    Finder inBar(String text) =>
        find.descendant(of: find.byType(SideBar), matching: find.text(text));

    /// Documents that open as a page, without a PDF.
    List<Doc> plain() => [
          for (final m in c.meetings)
            for (final d in c.meetingDocs(m.subject))
              if (d.file == null && c.draft(d.subject) == null) d
        ];

    test('the next meeting is one of mine, not cancelled and not over',
        () async {
      final gremium = c.myGremia.first.subject;
      final now = DateTime(2100, 1, 1, 20);
      Future<String> make(String name, DateTime start,
              {DateTime? end, CalendarKind kind = CalendarKind.vergadering}) =>
          c.createMeeting(
              gremium: gremium,
              name: name,
              start: start,
              end: end,
              location: '',
              kind: kind);
      expect(c.nextMeeting(now), isNull);
      await make('Later', now.add(const Duration(days: 2)));
      await make('Borrel', now.add(const Duration(hours: 1)),
          kind: CalendarKind.evenement);
      await make('Voorbij', now.subtract(const Duration(hours: 4)));
      expect(c.nextMeeting(now)?.name, 'Later');
      await make('Bezig', now.subtract(const Duration(hours: 1)));
      expect(c.nextMeeting(now)?.name, 'Bezig');
    });

    testWidgets('draws no focus ring around the page beside it', (t) async {
      // As on a desktop, where the keyboard counts as used from the start.
      final focus = FocusManager.instance;
      focus.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
          () => focus.highlightStrategy = FocusHighlightStrategy.automatic);
      await pump(t, const Size(1280, 900));
      expect(focus.primaryFocus, isA<FocusScopeNode>());
      expect(find.byKey(FocusRing.ring), findsNothing);
    });

    testWidgets('opens the next meeting from another tab', (t) async {
      await pump(t, const Size(1280, 900));
      final next = c.nextMeeting(DateTime.now())!;
      await t.tap(inBar('Documenten'));
      await settle(t);
      await t.tap(inBar(next.name));
      await settle(t);
      expect(t.widget<MeetingScreen>(find.byType(MeetingScreen)).meeting,
          next.subject);
      // Again: it is open already.
      await t.tap(inBar(next.name));
      await settle(t);
      expect(find.byType(MeetingScreen, skipOffstage: false), findsOneWidget);
    });

    testWidgets('lists what was opened, and goes back to where you were',
        (t) async {
      final [a, b, ...] = plain();
      await pump(t, const Size(1280, 900));
      expect(inBar('Laatst geopend'), findsNothing);
      for (final d in [a, b]) {
        Navigator.of(t.element(find.byType(Scaffold).last))
            .push(DocumentScreen.route(d.subject))
            .ignore();
        await settle(t);
      }
      expect(inBar('Laatst geopend'), findsOneWidget);
      expect(recentDocs.value.value, [b.subject, a.subject]);

      await t.tap(inBar('Zoeken'));
      await settle(t);
      await t.tap(inBar(a.name).first);
      await settle(t);
      await t.tap(inBar(b.name).first);
      await settle(t);
      expect(
          t.widget<DocumentScreen>(find.byType(DocumentScreen)).doc, b.subject);
      expect(recentDocs.value.value, [b.subject, a.subject]);
      // One step back is the search again, not the other shortcut.
      await t.tap(find.byTooltip('Terug'));
      await settle(t);
      expect(find.byType(SearchScreen), findsOneWidget);
      expect(find.byType(DocumentScreen), findsNothing);
    });

    testWidgets('leaves out what is gone, and gives way on a tablet',
        (t) async {
      final d = plain().first;
      recentDocs.value = RecentDocs(initial: ['did:ad:gone', d.subject]);
      await pump(t, const Size(1280, 900));
      expect(inBar(d.name), findsOneWidget);
      t.view.physicalSize = const Size(1000, 900);
      await settle(t);
      expect(find.byType(SideBar), findsNothing);
      expect(find.byType(NavigationRail), findsOneWidget);
    });
  });
}
