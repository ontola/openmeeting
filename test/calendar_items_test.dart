import 'dart:convert';

import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/ics.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/ns.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/ui/calendar_view.dart';
import 'package:openmeeting/ui/common.dart';
import 'package:openmeeting/ui/theme.dart';

void main() {
  late InMemoryBackend backend;
  late Store store;
  late Council c;

  setUp(() async {
    await initializeDateFormatting('nl');
    backend = InMemoryBackend();
    store = Store(backend: backend);
    final drives = await seedDemo(store, now: DateTime.now());
    backend.agent = drives.me;
    c = Council(store, drives);
    await c.load();
  });
  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  final start = DateTime.utc(DateTime.now().year + 1, 3, 4, 19);

  Future<String> event(
          {bool signUp = true,
          Secrecy secrecy = Secrecy.openbaar,
          bool concept = false}) =>
      c.createMeeting(
          gremium: c.gremia.firstWhere((g) => g.name == 'Gemeenteraad').subject,
          name: 'Werkbezoek; zonnepark, De Hooge Weide',
          start: start,
          location: 'Eemweg 12',
          secrecy: secrecy,
          kind: CalendarKind.evenement,
          text: 'Regel een\nregel twee',
          signUp: signUp,
          concept: concept);

  test('an event has no agenda to miss, and can become a meeting', () async {
    final m = await event(concept: true);
    expect(c.meeting(m)!.kind, CalendarKind.evenement);
    expect(c.gaps(m), isEmpty);
    await c.updateMeeting(m,
        gremium: c.meeting(m)!.gremium!,
        name: 'Raad',
        start: start,
        location: 'Raadzaal',
        kind: CalendarKind.vergadering,
        text: '',
        signUp: false);
    expect(c.meeting(m)!.kind, CalendarKind.vergadering);
    expect(c.meeting(m)!.description, '');
    expect(c.meeting(m)!.signUp, isFalse);
    expect(c.gaps(m).single.kind, GapKind.agenda);
  });

  test('sign up on my own claim, not on the event', () async {
    // As who joined with an invitation has: a claim of their own.
    final me = await store.getResource(c.drives.me);
    me.set(OmProp.agent, const LinkValue('did:ad:agent:sanne'));
    await me.save();
    final claim = store.newResource(
        parent: c.drives.me,
        isA: [OmClass.claim],
        props: {OmProp.agent: const LinkValue('did:ad:agent:sanne')});
    claim.set(Props.write, ['did:ad:agent:sanne']);
    await claim.save();
    await c.load();

    final m = await event();
    expect(c.canSignUp(c.meeting(m)!), isTrue);
    await c.signUp(m, true);
    expect(c.signedUp(m).single.subject, c.drives.me);
    expect(
        (await store.getResource(claim.subject)).getLinks(OmProp.attends), [m]);
    expect((await store.getResource(c.drives.me)).getLinks(OmProp.attends),
        isEmpty);
    await c.signUp(m, false);
    expect(c.amSignedUp(m), isFalse);

    await c.setMeetingCancelled(m, true);
    expect(c.canSignUp(c.meeting(m)!), isFalse);
    expect(c.canSignUp(c.meeting(await event(signUp: false))!), isFalse);
  });

  test('a calendar file, that changes and removes the same event', () async {
    final m = c.meeting(await event())!;
    final now = DateTime.utc(2026, 12, 22, 10);
    String unfolded(List<int> b) => utf8.decode(b).replaceAll('\r\n ', '');
    final add = icsBytes(c, m, now: now);
    for (final line in utf8.decode(add).split('\r\n')) {
      expect(utf8.encode(line).length, lessThanOrEqualTo(75));
    }
    final text = unfolded(add);
    expect(text, contains('METHOD:PUBLISH\r\n'));
    expect(text, contains('UID:${m.subject}\r\n'));
    expect(text, contains('DTSTART:${start.year}0304T190000Z\r\n'));
    expect(text, contains('DTEND:${start.year}0304T210000Z\r\n'));
    expect(text, contains(r'SUMMARY:Werkbezoek\; zonnepark\, De Hooge Weide'));
    expect(text, contains(r'DESCRIPTION:Regel een\nregel twee'));
    final off = unfolded(
        icsBytes(c, m, remove: true, now: now.add(const Duration(hours: 1))));
    expect(off, contains('METHOD:CANCEL\r\n'));
    expect(off, contains('UID:${m.subject}\r\n'));
    int seq(String s) =>
        int.parse(RegExp(r'SEQUENCE:(\d+)').firstMatch(s)!.group(1)!);
    expect(seq(off), greaterThan(seq(text)));
  });

  test('what is besloten goes without its name, place and text', () async {
    final m = c.meeting(await event(secrecy: Secrecy.besloten))!;
    final text = utf8.decode(icsBytes(c, m));
    expect(text, contains('SUMMARY:Besloten bijeenkomst'));
    expect(text, isNot(contains('Werkbezoek')));
    expect(text, isNot(contains('Eemweg')));
    expect(text, isNot(contains('Regel')));
  });

  testWidgets('one tap to any date', (tester) async {
    await tester.pumpWidget(MaterialApp(
        theme: omTheme(Brightness.light),
        home: CouncilScope(
            council: c,
            child: const Scaffold(
                body: SingleChildScrollView(
                    child: CalendarView(
                        meetings: [], mode: CalendarMode.maand))))));
    await tester.tap(find.byIcon(Icons.arrow_drop_down));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.chevron_right).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('15').last);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final now = DateTime.now();
    expect(find.textContaining('${DateTime(now.year, now.month + 1).year}'),
        findsOneWidget);
  });

  test('the calendar remembers how you looked', () {
    CalendarMode? saved;
    CalendarChoice(null, (m) => saved = m).set(CalendarMode.week);
    expect(saved, CalendarMode.week);
  });
}
