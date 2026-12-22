// Preparing a meeting: who takes part, and merging agenda items.
import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/ns.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/ui/app.dart';
import 'package:openmeeting/ui/doc_thumb.dart';
import 'package:openmeeting/ui/meeting_screen.dart';
import 'package:openmeeting/ui/role.dart';

void main() {
  late InMemoryBackend backend;
  late Store store;
  late CouncilDrives drives;
  late Council c;

  setUpAll(() {
    DocThumb.renderPdfs = false;
    return initializeDateFormatting('nl');
  });

  setUp(() async {
    backend = InMemoryBackend();
    store = Store(backend: backend);
    drives = await seedDemo(store, now: DateTime.now());
    backend.agent = drives.me;
    c = Council(store, drives);
    await c.load();
  });

  tearDown(() {
    viewAsClerk.value = false;
    c.dispose();
    backend.dispose();
  });

  Gremium gremium(String name) => c.gremia.firstWhere((g) => g.name == name);

  Future<String> meeting({bool concept = false, String? of}) => c.createMeeting(
      gremium: of ?? gremium('Gemeenteraad').subject,
      name: 'Raad',
      start: DateTime.now().add(const Duration(days: 9)),
      concept: concept);

  group('participants', () {
    test('are the members of the gremium until the clerk picks others',
        () async {
      final raad = gremium('Gemeenteraad');
      final m = await meeting();
      Set<String> now() =>
          {for (final p in c.participants(c.meeting(m)!)) p.subject};
      expect(now(), raad.members.toSet());

      final guest =
          c.members.firstWhere((p) => !raad.members.contains(p.subject));
      await c.setParticipants(m, [...raad.members, guest.subject]);
      expect(now(), {...raad.members, guest.subject});

      // Just the members again: nothing stored, so it follows the gremium.
      await c.setParticipants(m, raad.members.reversed.toList());
      expect(c.meeting(m)!.participants, isEmpty);
      expect(now(), raad.members.toSet());
    });

    test('someone added sees the meeting among their own', () async {
      final other = c.gremia
          .firstWhere((g) => !g.secret && !g.members.contains(drives.me));
      final m = await meeting(of: other.subject);
      expect(c.myMeetings.map((x) => x.subject), isNot(contains(m)));
      await c.setParticipants(m, [...other.members, drives.me]);
      expect(c.myMeetings.map((x) => x.subject), contains(m));
    });

    test('of a geheim gremium are only its members', () async {
      final g = gremium('Commissie Stiekem');
      final m = await meeting(of: g.subject);
      final outside =
          c.members.firstWhere((p) => !g.members.contains(p.subject));
      await c.setParticipants(m, [g.members.first, outside.subject]);
      expect(c.participants(c.meeting(m)!).map((p) => p.subject),
          [g.members.first]);
    });

    test('another gremium brings its own', () async {
      final m = await meeting();
      await c.setParticipants(m, [drives.me]);
      final other =
          c.gremia.firstWhere((g) => !g.secret && g.name != 'Gemeenteraad');
      await c.updateMeeting(m,
          gremium: other.subject, name: 'X', start: DateTime.now());
      expect(c.meeting(m)!.participants, isEmpty);
    });
  });

  group('merging agenda items', () {
    test('brings documents, votes, sub-items, toezeggingen and explanation',
        () async {
      final m = await meeting();
      await c.addItem(m, name: 'Opening', kind: ItemKind.kop);
      final a = await c.addItem(m, name: 'Zwembad', description: 'Eerst dit.');
      final b = await c.addItem(m, name: 'Sporthal', description: 'Dan dit.');
      final last = await c.addItem(m, name: 'Sluiting', kind: ItemKind.kop);
      final one = await c.addDoc(a, name: 'Voorstel zwembad');
      final two = await c.addDoc(b, name: 'Voorstel sporthal');
      final vote = await c.openVote(two);
      final promise = await c.addCommitment(b, name: 'Komt met cijfers');
      final sub = store.newResource(parent: b, isA: [
        OmClass.agendaItem
      ], props: {
        Props.name: 'Kosten',
        OmProp.itemNumber: '3a',
      });
      await sub.save();
      await c.load();

      await c.mergeItem(b, a, name: 'Zwembad en sporthal');

      expect(c.agenda(m).map((i) => '${i.number} ${i.name}'), [
        '1 Opening',
        '2 Zwembad en sporthal',
        '2a Kosten',
        '3 Sluiting',
      ]);
      expect(c.docs(a).map((d) => d.subject), [one, two]);
      expect(c.votes(two).single.subject, vote.subject);
      expect(c.resource(promise)!.getLink(Props.parent), a);
      expect(c.item(a)!.description, 'Eerst dit.\n\nDan dit.');
      expect(await store.getResourceOrNull(b, fresh: true), isNull);
      expect(c.item(last), isNotNull);
      // An old link leads to where it went.
      expect(c.item(b)!.subject, a);
    });

    test(
        'comments of others and drafts stay with it, also after a second merge',
        () async {
      final m = await meeting();
      final a = await c.addItem(m, name: 'A');
      final b = await c.addItem(m, name: 'B');
      final d = await c.addItem(m, name: 'D');
      await c.postRemark(a, 'Hier moeten we iets mee',
          channel: Channel.fractie);
      final draft = store.newResource(
          parent: drives.caucus,
          isA: [Classes.documentV2],
          props: {Props.name: 'Motie', OmProp.agendaItem: LinkValue(a)});
      await draft.save();
      await c.load();

      await c.mergeItem(a, b);
      await c.mergeItem(b, d);
      expect(c.remarks(d).single.text, 'Hier moeten we iets mee');
      expect(c.remarkCount(d), 1);
      expect(c.draftsOf(d).single.subject, draft.subject);
      await c.fileDraft(draft.subject);
      expect(c.docs(d).single.subject, draft.subject);
      final e = await c.addItem(m, name: 'E');
      await c.mergeItem(d, e);
      expect(c.docs(e).single.subject, draft.subject);

      // Also for someone who opens the app later.
      final later = Council(store, drives);
      await later.load();
      addTearDown(later.dispose);
      expect(later.remarks(e).single.text, 'Hier moeten we iets mee');
      expect(later.item(a)!.subject, e);
    });

    test('a besloten document stays in its own drive', () async {
      final m = await meeting();
      final a = await c.addItem(m, name: 'A');
      final b = await c.addItem(m, name: 'B');
      final doc = await c.addDoc(b, name: 'Taxatie');
      await c.setDocSecrecy(doc, Secrecy.besloten);
      final drive = c.driveOf(doc);
      expect(drive, isNot(drives.council));
      await c.mergeItem(b, a);
      expect(c.driveOf(doc), drive);
      expect(c.docs(a).single.subject, doc);
      expect(c.secrecyOfDoc(c.docs(a).single), Secrecy.besloten);
    });

    test('not into something more open or more closed', () async {
      final m = await meeting();
      final a = await c.addItem(m, name: 'A');
      final b = await c.addItem(m, name: 'B');
      await c.setItemSecrecy(b, Secrecy.besloten);
      expect(c.mergeTargets(c.item(b)!), isEmpty);
      expect(c.mergeTargets(c.item(a)!), isEmpty);
      await expectLater(c.mergeItem(b, a), throwsStateError);
      expect(c.agenda(m), hasLength(2));
    });

    test('not after the meeting, and not into itself', () async {
      final m = await meeting();
      final a = await c.addItem(m, name: 'A');
      final b = await c.addItem(m, name: 'B');
      await expectLater(c.mergeItem(a, a), throwsStateError);
      await c.setMeetingEnded(m, true);
      await expectLater(c.mergeItem(b, a), throwsStateError);
    });

    test('a dossier keeps one link to it', () async {
      final m = await meeting();
      final a = await c.addItem(m, name: 'A');
      final b = await c.addItem(m, name: 'B');
      final both = await c.addDossier(name: 'Beide');
      final one = await c.addDossier(name: 'Een');
      await c.addToDossier(both, a);
      await c.addToDossier(both, b);
      await c.addToDossier(one, b);
      await c.mergeItem(b, a);
      expect(c.dossiersOf(a).map((d) => d.name), ['Beide', 'Een']);
      expect(c.dossiersOf(b), isEmpty);
    });
  });

  group('on screen', () {
    Future<void> open(WidgetTester tester, String m) async {
      tester.view.physicalSize = const Size(1280, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(OpenMeetingApp(council: c));
      await tester.pumpAndSettle();
      tester
          .state<NavigatorState>(find.byType(Navigator).last)
          .push(MeetingScreen.route(m));
      await tester.pumpAndSettle();
    }

    testWidgets('the clerk merges an item from its menu', (tester) async {
      viewAsClerk.value = true;
      final m = await meeting(concept: true);
      final a = await c.addItem(m, name: 'Zwembad');
      final b = await c.addItem(m, name: 'Sporthal');
      await c.addDoc(b, name: 'Voorstel sporthal');
      await open(tester, m);
      await tester.tap(find.byTooltip('Agendapunt beheren').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Samenvoegen'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Het stuk en de toelichting gaan mee'),
          findsOneWidget);
      await tester.enterText(
          find.widgetWithText(TextField, 'Titel na samenvoegen'), 'Sport');
      await tester.tap(find.widgetWithText(FilledButton, 'Samenvoegen'));
      await tester.pumpAndSettle();
      expect(c.agenda(m).single.name, 'Sport');
      expect(c.docs(a), hasLength(1));
    });

    testWidgets('the clerk adds a person, a member sees who takes part',
        (tester) async {
      viewAsClerk.value = true;
      final raad = gremium('Gemeenteraad');
      final guest =
          c.members.firstWhere((p) => !raad.members.contains(p.subject));
      final m = await meeting();
      await open(tester, m);
      await tester.tap(find.byKey(const ValueKey('participants')));
      await tester.pumpAndSettle();
      final row = find.widgetWithText(CheckboxListTile, guest.name);
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.tap(find.text('Kiezen'));
      await tester.pumpAndSettle();
      expect(c.meeting(m)!.participants, contains(guest.subject));

      viewAsClerk.value = false;
      await tester.pumpAndSettle();
      await tester.tap(find.text('${raad.members.length + 1} deelnemers'));
      await tester.pumpAndSettle();
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(find.text(guest.name), findsOneWidget);
    });
  });
}
