// Preparing a meeting: who takes part, and merging agenda items.
import 'dart:typed_data';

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
import 'package:openmeeting/ui/manage.dart';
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
          to: Audience(Channel.fractie));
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

  group('a closed meeting', () {
    final bytes = Uint8List.fromList('Tekst'.codeUnits);

    /// A meeting with an openbaar and a besloten document, and their files.
    Future<(String, String, Doc, Doc)> full({bool concept = false}) async {
      final m = await meeting(concept: concept);
      final i = await c.addItem(m, name: 'Grond');
      final a = await c.addDoc(i, name: 'A', file: PickedFile('a.txt', bytes));
      final b = await c.addDoc(i, name: 'B', file: PickedFile('b.txt', bytes));
      await c.setDocSecrecy(b, Secrecy.besloten);
      return (m, i, c.doc(a)!, c.doc(b)!);
    }

    Set<String> readers(String subject) =>
        c.resource(c.driveOf(subject))!.getLinks(Props.read).toSet();

    test('besloten: all of it leaves the open drive, and comes back', () async {
      final (m, i, a, b) = await full();
      await c.setMeetingSecrecy(m, Secrecy.besloten);
      final drive = c.driveOf(b.subject);
      for (final s in [m, i, a.subject, a.file!, b.subject, b.file!]) {
        expect(c.driveOf(s), drive);
      }
      // What moves along gets the drive too: the server gives read on it.
      for (final s in [i, a.subject, a.file!]) {
        final r = await store.getResource(s, fresh: true);
        expect(r.getLink(AtomicNs.drive), drive);
      }
      expect(drive, isNot(drives.council));
      expect(c.isPublic(c.meeting(m)!.r), isFalse);
      expect(c.isPublic(c.item(i)!.r), isFalse);
      expect(c.isPublic(a.r), isFalse);
      expect(c.callable(c.meeting(m)!), isFalse);
      expect(c.channelsFor(i), [Channel.fractie, Channel.prive]);
      expect(c.docs(i), hasLength(2));

      await c.setMeetingSecrecy(m, Secrecy.openbaar);
      expect(c.driveOf(m), drives.council);
      expect(c.driveOf(a.file), drives.council);
      expect(c.driveOf(b.file), drive, reason: 'B is besloten by itself');
      expect(c.docs(i), hasLength(2));
    });

    test('geheim: only the participants read it, also after a change',
        () async {
      final (m, i, a, _) = await full();
      final two = gremium('Gemeenteraad')
          .members
          .where((s) => s != drives.me)
          .take(2)
          .toList();
      await c.setParticipants(m, two);
      await c.setMeetingSecrecy(m, Secrecy.geheim);
      expect(readers(m), {
        for (final s in two) c.member(s)!.agent,
        ...c.clerkAgents,
        c.me.agent
      });
      expect(c.driveOf(a.file), c.driveOf(m));
      expect(c.channelsFor(i), [Channel.prive]);
      expect(c.canBeInDossier(m), isFalse);

      await c.setParticipants(m, [two.first]);
      expect(readers(m), isNot(contains(c.member(two.last)!.agent)));
      expect(readers(a.file!), readers(m));

      // Someone who does not take part never loads it.
      Future<Council> as(String card) async {
        final other = Council(
            store,
            CouncilDrives(
                council: drives.council, caucus: drives.caucus, me: card));
        await other.load();
        addTearDown(other.dispose);
        return other;
      }

      expect((await as(two.first)).meeting(m), isNotNull);
      expect((await as(two.last)).meeting(m), isNull);
    });

    test('a concept is published straight to its readers', () async {
      final (m, i, a, b) = await full(concept: true);
      await c.setMeetingSecrecy(m, Secrecy.geheim);
      expect(c.isConcept(m), isTrue);
      await c.publish(m);
      expect(c.isConcept(m), isFalse);
      for (final s in [i, a.subject, a.file!, b.subject, b.file!]) {
        expect(c.driveOf(s), c.driveOf(m));
      }
      expect(c.driveOf(m), isNot(anyOf(drives.council, isNull)));
      await c.unpublish(m);
      expect(c.isConcept(a.file), isTrue);
    });

    test('a new document is never in the open drive, and is not copied open',
        () async {
      final m = await c.createMeeting(
          gremium: gremium('Gemeenteraad').subject,
          name: 'Besloten raad',
          start: DateTime.now(),
          secrecy: Secrecy.besloten);
      expect(c.driveOf(m), isNot(drives.council));
      final i = await c.addItem(m, name: 'Grond');
      final d = await c.addDoc(i, name: 'A', file: PickedFile('a.txt', bytes));
      expect(c.driveOf(d), c.driveOf(m));

      final open = await meeting();
      await c.copyItems([i], open);
      final copy = c.agenda(open).single;
      expect(copy.secrecy, Secrecy.besloten);
      expect(c.driveOf(c.docs(copy.subject).single.file), c.driveOf(m));
      // The next openbare meeting is not made next to the besloten one.
      expect(c.driveOf(await meeting()), drives.council);
    });

    test('a meeting of a fractie goes to its own drive', () async {
      final f = c.gremia.firstWhere((g) => g.kind == GremiumKind.fractie);
      f.r.set(OmProp.gremiumDrive, LinkValue(drives.caucus));
      await f.r.save();
      final m = await meeting(of: f.subject);
      expect(c.driveOf(m), drives.caucus);
      final i = await c.addItem(m, name: 'Standpunt');
      expect(c.driveOf(await c.addDoc(i, name: 'X')), drives.caucus);
    });

    test('a sub-item is as closed as the item it is under', () async {
      final m = await meeting();
      final i = await c.addItem(m, name: 'Grond');
      final sub = store.newResource(parent: i, isA: [
        OmClass.agendaItem
      ], props: {
        Props.name: 'Prijs',
        OmProp.itemNumber: '1a',
      });
      await sub.save();
      await c.load();
      final d = await c.addDoc(sub.subject, name: 'Taxatie');
      expect(c.driveOf(d), drives.council);
      await c.setItemSecrecy(i, Secrecy.besloten);
      expect(c.driveOf(d), isNot(drives.council));
      expect(c.secrecyOfItem(c.item(sub.subject)!), Secrecy.besloten);
    });
  });

  group('repeating', () {
    test('keeps the time and the weekday', () {
      final start = DateTime(2027, 3, 9, 19, 30); // second Tuesday
      expect(Repeat.none.dates(start, 5), [start]);
      expect(Repeat.biweekly.dates(start, 3), [
        start,
        DateTime(2027, 3, 23, 19, 30),
        DateTime(2027, 4, 6, 19, 30), // over the clock change
      ]);
      expect(Repeat.monthly.dates(start, 3), [
        start,
        DateTime(2027, 4, 13, 19, 30),
        DateTime(2027, 5, 11, 19, 30),
      ]);
    });

    test('a fifth weekday becomes the last, also over a new year', () {
      expect(Repeat.monthly.dates(DateTime(2026, 12, 29, 20), 4), [
        DateTime(2026, 12, 29, 20),
        DateTime(2027, 1, 26, 20),
        DateTime(2027, 2, 23, 20),
        DateTime(2027, 3, 30, 20),
      ]);
    });
  });

  group('the standard agenda', () {
    test('starts a new meeting, without documents or what is besloten',
        () async {
      final raad = gremium('Gemeenteraad').subject;
      final m = await meeting(concept: true);
      await c.addItem(m, name: 'Opening', kind: ItemKind.kop);
      final b = await c.addItem(m, name: 'Ingekomen', description: 'Lijst');
      await c.addDoc(b, name: 'Lijst');
      final sub = store.newResource(parent: b, isA: [
        OmClass.agendaItem
      ], props: {
        Props.name: 'Brieven',
        OmProp.itemNumber: '2a',
      });
      await sub.save();
      final d = await c.addItem(m, name: 'Grondaankoop');
      await c.setItemSecrecy(d, Secrecy.besloten);
      await c.load();
      await c.setStandardAgenda(raad, c.agenda(m));

      final next = await meeting(concept: true);
      await c.addStandardAgenda(next);
      expect(c.agenda(next).map((i) => '${i.number} ${i.name}'),
          ['1 Opening', '2 Ingekomen', '2a Brieven']);
      expect(c.agenda(next).first.kind, ItemKind.kop);
      expect(c.agenda(next)[1].description, 'Lijst');
      expect(c.docs(c.agenda(next)[1].subject), isEmpty);

      await c.setStandardAgenda(raad, []);
      expect(c.gremium(raad)!.standardAgenda, isEmpty);
    });
  });

  group('taking over items', () {
    final bytes = Uint8List.fromList('Tekst van het voorstel'.codeUnits);

    test('puts the same documents on it, not decisions or votes', () async {
      final a = await meeting();
      final i = await c.addItem(a, name: 'Zwembad', description: 'Uitleg');
      final doc = await c.addDoc(i,
          name: 'Voorstel',
          kind: DocKind.voorstel,
          file: PickedFile('voorstel.txt', bytes));
      await c.openVote(doc);
      await c.setDecisions({i: 'Aangehouden'});
      final b = await meeting(concept: true);
      await c.addItem(b, name: 'Opening');
      expect(await c.copyItems([i], b), isEmpty);

      final copy = c.agenda(b).last;
      expect(copy.number, '2');
      expect((copy.name, copy.description, copy.decision),
          ('Zwembad', 'Uitleg', ''));
      final d = c.docs(copy.subject).single;
      expect(d.subject, doc);
      expect(c.votesAt(copy.subject, d), isEmpty);
      expect(c.votesAt(i, d), hasLength(1));
      // It outlives the agenda it came from.
      await c.deleteTree(a);
      expect(c.docs(copy.subject).single.subject, doc);
      expect(c.votesAt(copy.subject, c.doc(doc)!), isEmpty);
      expect(await c.fileBytes(d.file!), bytes);
    });

    test('copies the documents of a concept, with their file', () async {
      final a = await meeting(concept: true);
      final i = await c.addItem(a, name: 'Zwembad');
      final doc = await c.addDoc(i,
          name: 'Voorstel', file: PickedFile('voorstel.txt', bytes));
      final b = await meeting(concept: true);
      expect(await c.copyItems([i], b), isEmpty);
      final d = c.docs(c.agenda(b).single.subject).single;
      expect(d.file, isNot(c.doc(doc)!.file));
      await c.deleteTree(a);
      expect(await c.fileBytes(d.file!), bytes);
    });

    test('besloten stays besloten from the start, geheim stays behind',
        () async {
      final a = await meeting();
      final i = await c.addItem(a, name: 'Grond');
      final besloten =
          await c.addDoc(i, name: 'Taxatie', file: PickedFile('t.txt', bytes));
      final geheim =
          await c.addDoc(i, name: 'Bod', file: PickedFile('b.txt', bytes));
      await c.setDocSecrecy(besloten, Secrecy.besloten);
      await c.setDocSecrecy(geheim, Secrecy.geheim);
      final drive = c.driveOf(besloten);
      final b = await meeting();
      expect(await c.copyItems([i], b), ['Bod']);
      final d = c.docs(c.agenda(b).single.subject).single;
      expect(d.name, 'Taxatie');
      expect(c.secrecyOfDoc(d), Secrecy.besloten);
      expect(c.driveOf(d.subject), drive);
      expect(c.driveOf(d.file), drive);

      await c.setItemSecrecy(i, Secrecy.geheim);
      expect(c.canCopy(c.item(i)!), isFalse);
      await expectLater(c.copyItems([i], b), throwsStateError);
    });

    test('nothing of a geheime commissie goes to another gremium', () async {
      final g = gremium('Commissie Stiekem');
      final secret = c.meetings.firstWhere((m) => m.gremium == g.subject);
      final b = await meeting(concept: true);
      expect(c.copySources(b).map((m) => m.subject),
          isNot(contains(secret.subject)));
      expect(c.copySources(b).map((m) => c.gremium(m.gremium)?.kind),
          isNot(contains(GremiumKind.fractie)));
      await expectLater(c.copyItems([c.agenda(secret.subject).last.subject], b),
          throwsStateError);
      expect(c.agenda(b), isEmpty);
      final own = await meeting(concept: true, of: g.subject);
      expect(
          c.copySources(own).map((m) => m.subject), contains(secret.subject));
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

    testWidgets('a series is planned with the standard agenda', (tester) async {
      viewAsClerk.value = true;
      final m = await meeting(concept: true);
      await c.addItem(m, name: 'Opening', kind: ItemKind.kop);
      await c.setStandardAgenda(gremium('Gemeenteraad').subject, c.agenda(m));
      await open(tester, m);
      tester
          .state<NavigatorState>(find.byType(Navigator).last)
          .push(MeetingEditor.route());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Niet'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Elke maand').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('De laatste is op'), findsOneWidget);
      expect(find.text('Standaardagenda gebruiken'), findsOneWidget);
      await tester.tap(find.text('Bewaren'));
      await tester.pumpAndSettle();
      final made = c.concepts.where((x) => x.subject != m).toList();
      expect(made, hasLength(6));
      for (final x in made) {
        expect(c.agenda(x.subject).single.name, 'Opening');
      }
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
