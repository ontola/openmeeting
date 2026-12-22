// The clerk's work: a meeting is prepared as a concept only the clerks can
// read, checked, published to its audience, and closed with its decisions.
import 'dart:typed_data';

import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/ns.dart';
import 'package:openmeeting/data/rights.dart';
import 'package:openmeeting/data/seed.dart';

void main() {
  late InMemoryBackend backend;
  late Store store;
  late CouncilDrives drives;
  late Council c;
  final open = <Council>[];

  /// The app of another member on the same store.
  Future<Council> as(String name) async {
    final card = c.members.firstWhere((m) => m.name == name);
    final other = Council(Store(backend: backend),
        CouncilDrives(council: drives.council, caucus: '', me: card.subject));
    open.add(other);
    await other.load();
    return other;
  }

  setUp(() async {
    backend = InMemoryBackend();
    store = Store(backend: backend);
    drives = await seedDemo(store, now: DateTime(2026, 10, 30, 15));
    backend.agent = drives.me;
    c = Council(store, drives);
    await c.load();
    // The clerk signed in once, so there is an agent on the card.
    final esther = c.members.firstWhere((m) => m.name == 'Esther Kok');
    esther.r.set(OmProp.agent, const LinkValue('did:ad:agent:esther'));
    await esther.r.save();
    await c.setAccess(drives.me, MemberAccess.griffie);
  });

  tearDown(() {
    for (final o in open) {
      o.dispose();
    }
    open.clear();
    c.dispose();
    backend.dispose();
  });

  String raad() => c.gremia.firstWhere((g) => g.name == 'Gemeenteraad').subject;

  Future<String> concept({String location = 'Raadzaal'}) => c.createMeeting(
      gremium: raad(),
      name: 'Raad van december',
      start: DateTime(2026, 12, 17, 20),
      location: location,
      concept: true);

  PickedFile pdf(String name) =>
      PickedFile(name, Uint8List.fromList('%PDF-1.4 $name'.codeUnits));

  /// Every resource at or below [subject].
  Future<List<Resource>> tree(String subject) async => [
        await store.getResource(subject),
        for (final s in await store.backend.childSubjects(subject))
          ...await tree(s),
      ];

  test('a concept is with the clerks only, in every list', () async {
    final m = await concept();
    final i = await c.addItem(m, name: 'Kwartelplein');
    await c.addDocs(i, [pdf('Voorstel.pdf')]);
    expect(c.isConcept(m), isTrue);
    expect(c.concepts.map((m) => m.name), ['Raad van december']);
    expect(c.meetings.map((x) => x.subject), isNot(contains(m)));
    expect(c.search('Kwartelplein'), isEmpty);
    expect(c.callable(c.meeting(m)!), isFalse);
    expect(c.isPublic(c.item(i)!.r), isFalse);
    expect(c.channelsFor(i), [Channel.prive]);

    final drive = await store.getResource(c.driveOf(m)!, fresh: true);
    final esther = c.members.firstWhere((m) => m.name == 'Esther Kok');
    expect(drive.getLinks(Props.read).toSet(), {drives.me, esther.agent});
    expect(drive.getLinks(Props.write).toSet(), {drives.me, esther.agent});

    final griffier = await as('Esther Kok');
    expect(griffier.concepts, hasLength(1));
    final raadslid = await as('Pieter de Graaf');
    expect(raadslid.meeting(m), isNull);
    expect(raadslid.concepts, isEmpty);
    expect(raadslid.item(i), isNull);
  });

  test('publishing brings the whole agenda, and restamps what moved along',
      () async {
    final m = await concept();
    final i = await c.addItem(m, name: 'Kwartelplein');
    await c.addDocs(i, [pdf('Voorstel.pdf'), pdf('Kaart.pdf')]);
    await c.publish(m);

    expect(c.isConcept(m), isFalse);
    expect(c.concepts, isEmpty);
    expect(c.driveOf(m), drives.council);
    expect(c.meeting(m)!.time(OmProp.publishedAt), isNotNull);
    final below = (await tree(m)).skip(1).toList();
    expect(below, hasLength(5)); // item, 2 documents, 2 files
    expect(
        below.map((r) => r.getLink(AtomicNs.drive)).toSet(), {drives.council});

    final raadslid = await as('Pieter de Graaf');
    expect(raadslid.meeting(m), isNotNull);
    expect(raadslid.docs(i).map((d) => d.name), ['Voorstel', 'Kaart']);
  });

  test('a besloten document waits for publishing, then goes to its own drive',
      () async {
    final m = await concept();
    final i = await c.addItem(m, name: 'Grondaankoop');
    await c.addDocs(i, [pdf('Voorstel.pdf'), pdf('Taxatie.pdf')]);
    final taxatie = c.docs(i).last;
    await c.setDocSecrecy(taxatie.subject, Secrecy.besloten);
    expect(c.isConcept(taxatie.subject), isTrue);

    await c.publish(m);
    final council = c.resource(drives.council)!;
    final besloten = council.getLink(OmProp.confidentialDrive);
    expect(besloten, isNotNull);
    expect(c.driveOf(taxatie.subject), besloten);
    // Its file too, or it would stay readable where it was.
    for (final r in (await tree(taxatie.subject)).skip(1)) {
      expect(r.getLink(AtomicNs.drive), besloten);
    }
    expect(c.docs(i).map((d) => d.name), ['Voorstel', 'Taxatie']);
  });

  test('a published meeting can go back, with its besloten documents',
      () async {
    final m = await concept();
    final i = await c.addItem(m, name: 'Grondaankoop');
    await c.addDocs(i, [pdf('Taxatie.pdf')]);
    await c.setItemSecrecy(i, Secrecy.besloten);
    await c.publish(m);
    final raadslid = await as('Pieter de Graaf');
    expect(raadslid.meeting(m), isNotNull);

    await c.unpublish(m);
    expect(c.isConcept(m), isTrue);
    expect(c.isConcept(c.docs(i).single.subject), isTrue);
    expect(c.meeting(m)!.time(OmProp.publishedAt), isNull);
    // It also leaves the app of a member who had it open.
    await pumpEventQueue();
    expect(raadslid.meeting(m), isNull);
    expect(raadslid.item(i), isNull);
  });

  test('after a vote, or once held, it cannot go back', () async {
    final m = await concept();
    final i = await c.addItem(m, name: 'Motie');
    await c.addDocs(i, [pdf('Motie.pdf')]);
    final d = c.docs(i).single.subject;
    expect(() => c.openVote(d), throwsStateError);
    await c.publish(m);
    expect(c.unpublishBlocked(m), isNull);
    await c.recordVote(d, {drives.me: Choice.voor});
    expect(c.unpublishBlocked(m), contains('gestemd'));
    expect(() => c.unpublish(m), throwsStateError);

    final other = await concept();
    await c.publish(other);
    await c.setMeetingEnded(other, true);
    expect(c.unpublishBlocked(other), contains('gehouden'));
  });

  test('a concept of a geheime commissie goes to its own drive', () async {
    final g = c.gremia.firstWhere((g) => g.secret);
    final m = await c.createMeeting(
        gremium: g.subject,
        name: 'Stiekem',
        start: DateTime(2026, 12, 1, 19),
        concept: true);
    final i = await c.addItem(m, name: 'Integriteit');
    await c.addDocs(i, [pdf('Rapport.pdf')]);
    await c.setItemSecrecy(i, Secrecy.besloten);
    await c.publish(m);
    for (final r in await tree(m)) {
      expect(c.driveOf(r.subject), g.drive);
    }
    expect((await as('Pieter de Graaf')).meeting(m), isNull);
  });

  test('the check says what is still missing', () async {
    final m = await concept(location: '');
    expect(c.gaps(m).map((g) => g.kind), [GapKind.location, GapKind.agenda]);
    await c.addItem(m, name: 'Opening', kind: ItemKind.kop);
    final i = await c.addItem(m, name: 'Begroting');
    expect(c.gaps(m).map((g) => g.kind), [GapKind.location, GapKind.documents]);
    // Announced, the file is still to come.
    final d = await c.addDoc(i, name: 'Raadsvoorstel');
    expect(c.gaps(m).map((g) => g.kind), [GapKind.location, GapKind.file]);
    await c.updateDoc(d,
        name: 'Raadsvoorstel begroting',
        kind: DocKind.voorstel,
        file: pdf('begroting.pdf'));
    expect(c.doc(d)!.name, 'Raadsvoorstel begroting');
    expect(c.gaps(m).map((g) => g.kind), [GapKind.location]);
  });

  test('a document added to a besloten item is never in the open drive',
      () async {
    final m = await concept();
    final i = await c.addItem(m, name: 'Grondaankoop');
    await c.setItemSecrecy(i, Secrecy.besloten);
    await c.publish(m);
    final d = await c.addDoc(i, name: 'Nagekomen', file: pdf('x.pdf'));
    expect(c.driveOf(d),
        c.resource(drives.council)!.getLink(OmProp.confidentialDrive));
    expect(c.docs(i).map((x) => x.subject), [d]);
  });

  test('documents keep the order they were picked in, and can be moved',
      () async {
    final i = await c.addItem(await concept(), name: 'Begroting');
    await c.addDocs(i, [pdf('A.pdf'), pdf('B.pdf'), pdf('C.pdf')]);
    expect(c.docs(i).map((d) => d.name), ['A', 'B', 'C']);
    await c.moveDoc(c.docs(i).last.subject, -1);
    expect(c.docs(i).map((d) => d.name), ['A', 'C', 'B']);
    await c.moveDoc(c.docs(i).first.subject, -1);
    expect(c.docs(i).map((d) => d.name), ['A', 'C', 'B']);
  });

  test('decisions are written where they changed', () async {
    final m = await concept();
    final a = await c.addItem(m, name: 'A');
    final b = await c.addItem(m, name: 'B');
    await c.setDecisions({a: 'Conform besloten ', b: ''});
    expect(c.item(a)!.decision, 'Conform besloten');
    expect(c.item(b)!.decision, isEmpty);
    await c.setDecisions({a: ''});
    expect(c.item(a)!.decision, isEmpty);
  });

  group('a document held back', () {
    late String m, i;
    setUp(() async {
      m = await concept();
      i = await c.addItem(m, name: 'Grondaankoop');
      await c.addDocs(i, [pdf('Voorstel.pdf'), pdf('Memo.pdf')]);
    });
    Doc memo() => c.docs(i, withHeld: true).last;

    test('stays with the clerks when its agenda is published', () async {
      await c.setHeldBack(memo().subject, true);
      expect(c.docs(i), hasLength(2));
      await c.publish(m);
      expect(c.docs(i).map((d) => d.name), ['Voorstel']);
      expect(memo().name, 'Memo');
      expect(c.isConcept(memo().subject), isTrue);
      expect(c.isPublic(memo().r), isFalse);
      final concepts = c.driveOf(memo().subject);
      for (final r in (await tree(memo().subject)).skip(1)) {
        expect(c.driveOf(r.subject), concepts);
        expect(r.getLink(AtomicNs.drive), isNot(drives.council));
      }
      final raadslid = await as('Pieter de Graaf');
      expect(raadslid.docs(i, withHeld: true).map((d) => d.name), ['Voorstel']);
      expect(raadslid.doc(memo().subject), isNull);
      await expectLater(c.openVote(memo().subject), throwsStateError);

      // Taken back to concept it is under its item again, still held.
      await c.unpublish(m);
      expect(memo().parent, i);
      expect(memo().heldBack, isTrue);
    });

    test('is published by itself, where its secrecy says', () async {
      await c.setHeldBack(memo().subject, true);
      await c.publish(m);
      await c.setHeldBack(memo().subject, false);
      expect(c.driveOf(memo().subject), drives.council);
      expect(memo().parent, i);
      final raadslid = await as('Pieter de Graaf');
      expect(raadslid.docs(i), hasLength(2));

      await c.setHeldBack(memo().subject, true);
      await c.setDocSecrecy(memo().subject, Secrecy.besloten);
      expect(c.isConcept(memo().subject), isTrue);
      await c.setHeldBack(memo().subject, false);
      expect(c.driveOf(memo().subject),
          c.resource(drives.council)!.getLink(OmProp.confidentialDrive));
    });

    test('added on a published agenda is never in the council drive', () async {
      await c.publish(m);
      final d = await c.addDoc(i,
          name: '', heldBack: true, file: pdf('Nazending.pdf'));
      expect(c.driveOf(d), isNot(drives.council));
      expect(c.isConcept(d), isTrue);
      expect(memo().name, 'Nazending');
    });

    test('not after a vote', () async {
      await c.publish(m);
      await c.openVote(memo().subject);
      await expectLater(c.setHeldBack(memo().subject, true), throwsStateError);
      expect(memo().heldBack, isFalse);
    });
  });

  test('a document without an agenda item belongs to the meeting', () async {
    final m = await concept();
    final i = await c.addItem(m, name: 'Grondaankoop');
    await c.addDoc(m, name: 'Presentatie', file: pdf('Presentatie.pdf'));
    await c.addDoc(m,
        name: 'Taxatie', secrecy: Secrecy.besloten, file: pdf('Taxatie.pdf'));
    await c.publish(m);
    expect(c.docs(m).map((d) => d.name), ['Presentatie', 'Taxatie']);
    expect(c.agenda(m), hasLength(1));
    final besloten =
        c.resource(drives.council)!.getLink(OmProp.confidentialDrive);
    final d = c.docs(m).first, taxatie = c.docs(m).last;
    expect(c.driveOf(d.subject), drives.council);
    expect(c.driveOf(taxatie.subject), besloten);
    expect(c.meetingOfDoc(taxatie)!.subject, m);

    // The whole meeting besloten: the document too.
    await c.setMeetingSecrecy(m, Secrecy.besloten);
    expect(c.secrecyOfDoc(d), Secrecy.besloten);
    expect(c.driveOf(d.subject), besloten);
    await c.setMeetingSecrecy(m, Secrecy.openbaar);

    // Later both go on the agenda, each still where its readers are.
    await c.moveDocTo(d.subject, i);
    await c.moveDocTo(taxatie.subject, i);
    expect(c.docs(m), isEmpty);
    expect(c.docs(i).map((d) => d.name), ['Presentatie', 'Taxatie']);
    expect(c.doc(d.subject)!.parent, i);
    expect(c.driveOf(taxatie.subject), besloten);

    // Onto a besloten item: out of the council drive.
    final closed = await c.addItem(m, name: 'Gesloten deel');
    await c.setItemSecrecy(closed, Secrecy.besloten);
    await c.moveDocTo(d.subject, closed);
    expect(c.driveOf(d.subject), besloten);
    await c.moveDocTo(d.subject, m);
    expect(c.driveOf(d.subject), drives.council);

    await c.deleteTree(m);
    expect(c.doc(d.subject), isNull);
    expect(c.doc(taxatie.subject), isNull);
  });
}
