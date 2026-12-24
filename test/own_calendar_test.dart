import 'dart:convert';

import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/ns.dart';
import 'package:openmeeting/data/own_calendar.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/ui/own_calendar_screen.dart';
import 'package:openmeeting/ui/theme.dart';

final _me = 'atomic:agent:${base64Url.encode(List.filled(32, 7))}';

/// What the private drive of [_me] is made with (`CalendarFeed.worksIn`).
const _certificate =
    'AQAHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwAAAAAAAAAAX2I5eYDcNKaF5e5X-grAWAAAAAA';

void main() {
  late InMemoryBackend backend;
  late Store store;
  late Council c;
  late String home;
  late OwnCalendar own;
  var there = true;

  setUp(() async {
    there = true;
    backend = InMemoryBackend();
    store = Store(backend: backend);
    final drives = await seedDemo(store, now: DateTime(2026, 10, 30, 15));
    backend.agent = drives.me;
    final mine = await store.createDrive('Sanne');
    mine.set('https://atomicdata.dev/properties/genesis',
        const StringValue(_certificate));
    await mine.save();
    home = mine.subject;
    c = Council(store, drives);
    await c.load();
    own = c.ownCalendar = OwnCalendar(c, home,
        origin: 'https://raad.example', agent: _me, fetch: (_) async => there);
    await own.load();
  });

  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  Future<Resource> feed() async =>
      (await CalendarFeed.find(store, home))!.resource;

  test('off until I turn it on, and gone when I turn it off', () async {
    expect(own.on, isFalse);
    expect(own.link, isNull);
    await own.turn(true);
    expect(own.link, startsWith('https://raad.example/calendar/'));
    // Another device of mine finds the same link.
    final other =
        OwnCalendar(c, home, origin: 'https://raad.example', agent: _me);
    await other.load();
    expect(other.link, own.link);
    other.dispose();
    final before = own.link;
    await own.renew();
    expect(own.link, isNot(before));
    await own.turn(false);
    expect(await CalendarFeed.find(store, home), isNull);
  });

  test('only the council drive shows names', () async {
    await own.turn(true);
    final f = await feed();
    expect(f.getLinks(CalendarNs.feedSources), [c.drives.council]);
    expect(f.getLinks(CalendarNs.feedPrivateSources).toSet(), c.closedDrives);
    // The geheime commissie of the demo, and the fractie.
    expect(c.closedDrives, contains(c.drives.caucus));
    expect(c.closedDrives.length, greaterThan(1));
    expect(c.closedDrives, isNot(contains(c.drives.council)));
    expect(f.getLinks(CalendarNs.feedClasses), [AtomicNs.meeting]);
    final json = f.getJson(CalendarNs.calendarMapping) as Map;
    expect(json['start'], OmProp.startsAt);
    expect(json['privateTitle'], 'Besloten bijeenkomst');
  });

  test('the first besloten meeting brings its drive along', () async {
    await own.turn(true);
    final before = own.link;
    final m = await c.createMeeting(
        gremium: c.myGremia.first.subject,
        name: 'Besloten overleg',
        start: DateTime(2026, 11, 20, 20),
        secrecy: Secrecy.besloten);
    final drive = c.driveOf(m)!;
    expect(drive, isNot(c.drives.council));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect((await feed()).getLinks(CalendarNs.feedPrivateSources),
        contains(drive));
    expect(own.link, before);
  });

  testWidgets('an older account is told, and gets no link', (tester) async {
    final old = await tester.runAsync(() async {
      final drive = await store.createDrive('Oud');
      final own = OwnCalendar(c, drive.subject,
          origin: 'https://raad.example', agent: _me);
      await own.load();
      return own;
    });
    addTearDown(old!.dispose);
    await tester.pumpWidget(MaterialApp(
        theme: omTheme(Brightness.light),
        home: OwnCalendarScreen(calendar: old)));
    await tester.pumpAndSettle();
    expect(find.text('Dit kan nog niet met jouw account'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
  });

  testWidgets('on, copy the link, and say when it does not work',
      (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    await tester.pumpWidget(MaterialApp(
        theme: omTheme(Brightness.light),
        home: OwnCalendarScreen(calendar: own)));
    expect(find.text('Link kopiëren'), findsNothing);
    // The feed's queue began outside the test's own clock.
    await tester.runAsync(() async {
      await tester.tap(find.byType(Switch));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(own.state, CalendarLink.works);
    await tester.tap(find.text('Link kopiëren'));
    await tester.pumpAndSettle();
    expect(copied, own.link);

    there = false;
    own.check().ignore();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Kijken of de link werkt'), findsOneWidget);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(seconds: 2));
    }
    expect(find.text('De link werkt nog niet'), findsOneWidget);
  });
}
