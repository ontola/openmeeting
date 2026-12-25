import 'package:atomic_sync/atomic_sync.dart' hide SearchQuery;
import 'package:atomic_sync/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/ns.dart';
import 'package:openmeeting/data/ori.dart';
import 'package:openmeeting/data/seed.dart';

void main() {
  late InMemoryBackend backend;
  late Council c;

  setUp(() async {
    backend = InMemoryBackend();
    final store = Store(backend: backend);
    final drives = await seedDemo(store, now: DateTime(2026, 10, 30, 15));
    c = Council(store, drives);
    await c.load();
  });

  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  Meeting ruimte() =>
      c.myMeetings.firstWhere((m) => m.name == 'Commissie Ruimte');
  AgendaItem visie() => c
      .agenda(ruimte().subject)
      .firstWhere((i) => i.name.startsWith('Omgevingsvisie'));

  group('openbaar, besloten, geheim', () {
    test('a besloten document moves to the besloten drive', () async {
      final item = visie();
      final doc = c.docs(item.subject).first;
      await c.setDocSecrecy(doc.subject, Secrecy.besloten);

      final moved = c.doc(doc.subject)!;
      expect(moved.secrecy, Secrecy.besloten);
      expect(moved.agendaItem, item.subject);
      final drive = c.resource(moved.parent)!;
      expect(drive.subject, isNot(c.drives.council));
      expect(c.resource(c.drives.council)!.getLink(OmProp.confidentialDrive),
          drive.subject);
      // Still on its agenda item.
      expect(c.docs(item.subject).map((d) => d.subject), contains(doc.subject));

      // Back to openbaar: back under the item.
      await c.setDocSecrecy(doc.subject, Secrecy.openbaar);
      expect(c.doc(doc.subject)!.parent, item.subject);
    });

    test('geheim: a drive of its own for the named readers, and I', () async {
      final doc = c.docs(visie().subject).first;
      final thijs = c.all
          .firstWhere((r) => r.getString(Props.name) == 'Thijs Bakker')
          .subject;
      await c.setDocSecrecy(doc.subject, Secrecy.geheim, readers: [thijs]);
      final drive = c.resource(c.doc(doc.subject)!.parent)!;
      expect(drive.getLink(Props.parent), isNull);
      expect(drive.getLinks(Props.read).toSet(), {thijs, c.me.agent});
      expect(c.resource(c.drives.council)!.getLinks(OmProp.geheimDrives),
          [drive.subject]);
    });

    test('a besloten item takes its documents along and stays out of ORI',
        () async {
      final item = visie();
      final before = (Ori.meeting(c, ruimte())['agenda'] as List).length;
      await c.setItemSecrecy(item.subject, Secrecy.besloten);
      for (final d in c.docs(item.subject)) {
        expect(c.secrecyOfDoc(d), Secrecy.besloten);
        expect(d.parent, isNot(item.subject));
      }
      final agenda = Ori.meeting(c, ruimte())['agenda'] as List;
      expect(agenda, hasLength(before - 1));
      expect(
          agenda.map((i) => (i as Map)['title']), isNot(contains(item.name)));
    });

    test('the confidential drive is found again after a reload', () async {
      final doc = c.docs(visie().subject).first;
      await c.setDocSecrecy(doc.subject, Secrecy.besloten);
      final again = Council(c.store, c.drives);
      await again.load();
      expect(again.docs(visie().subject).map((d) => d.subject),
          contains(doc.subject));
      again.dispose();
    });
  });

  group('zoeken', () {
    test('query syntax: AND, OR, -exclude, "phrase"', () async {
      final q = SearchQuery.parse('fiets "groene buffer" OR zon -stalling');
      expect(q.anyOf, [
        ['fiets', 'groene buffer'],
        ['zon'],
      ]);
      expect(q.none, ['stalling']);
      expect(q.matches('Zonnepark'), isTrue);
      expect(q.matches('fiets en groene buffer'), isTrue);
      expect(q.matches('fiets'), isFalse);
      expect(q.matches('zon bij de stalling'), isFalse);
    });

    test('finds words in document text, and excludes', () async {
      final all = await c.search('volkstuinen');
      expect(all, isNotEmpty);
      final noComments = await c.search('volkstuinen',
          filter: const SearchFilter(
              types: {SearchType.stuk, SearchType.agendapunt}));
      expect(noComments.every((r) => !r.isA(OmClass.comment)), isTrue);
      expect(await c.search('volkstuinen -volkstuinen'), isEmpty);
    });

    test('filters on period, gremium and kind', () async {
      final g = ruimte().gremium!;
      final inRuimte = await c.search('',
          filter: SearchFilter(gremium: g, types: const {SearchType.stuk}));
      expect(inRuimte, isNotEmpty);
      final voorstellen = await c.search('',
          filter: SearchFilter(gremium: g, kinds: const {DocKind.voorstel}));
      expect(voorstellen.every((r) => Doc(r).kind == DocKind.voorstel), isTrue);
      expect(voorstellen.length, lessThan(inRuimte.length));
      final future = await c.search('',
          filter: SearchFilter(
              from: DateTime(2030), types: const {SearchType.vergadering}));
      expect(future, isEmpty);
      final today = DateTime(2026, 10, 30);
      final upToToday = await c.search('',
          filter:
              SearchFilter(to: today, types: const {SearchType.vergadering}));
      expect(
          upToToday.every((r) =>
              !Meeting(r).startsAt.isAfter(today.add(const Duration(days: 1)))),
          isTrue);
    });

    test('newest first', () async {
      final hits = await c.search('',
          filter: const SearchFilter(types: {SearchType.vergadering}));
      final dates = hits.map((r) => Meeting(r).startsAt).toList();
      expect(dates, [...dates]..sort((a, b) => b.compareTo(a)));
    });
  });

  group('stemmingsbeheer', () {
    test('cancel keeps the ballots and stops voting; restart opens a new one',
        () async {
      final doc = c.docs(visie().subject).first.subject;
      final v = await c.openVote(doc);
      await c.castBallot(v.subject, Choice.voor);
      await c.cancelVote(v.subject);
      final cancelled = c.votes(doc).single;
      expect(cancelled.isCancelled, isTrue);
      expect(cancelled.isOpen, isFalse);
      expect(c.ballots(v.subject), hasLength(1));
      await c.castBallot(v.subject, Choice.tegen);
      expect(c.myBallot(v.subject)!.choice, Choice.voor);

      final v2 = await c.openVote(doc);
      await c.castBallot(v2.subject, Choice.tegen);
      final v3 = await c.restartVote(v2.subject);
      expect(c.votes(doc).where((x) => x.isOpen).single.subject, v3!.subject);
      expect(c.votes(doc).where((x) => x.isCancelled), hasLength(2));
    });

    test('outcomes: aangenomen, verworpen, staken, unaniem', () async {
      expect(Council.outcome({Choice.voor: 7, Choice.tegen: 5}),
          (VoteOutcome.aangenomen, 'Aangenomen, 7 voor, 5 tegen'));
      expect(Council.outcome({Choice.voor: 2, Choice.tegen: 5}).$1,
          VoteOutcome.verworpen);
      expect(Council.outcome({Choice.voor: 6, Choice.tegen: 6}),
          (VoteOutcome.staken, 'Stemmen staken, 6 voor, 6 tegen'));
      expect(Council.outcome({Choice.voor: 12, Choice.tegen: 0}).$2,
          startsWith('Aangenomen (unaniem)'));
    });

    test('manual entry per fractie gives a closed vote with ballots', () async {
      final doc = c.docs(visie().subject).first.subject;
      final parties = c.membersByParty;
      expect(parties.keys, contains('Groen Eemdal'));
      final choices = <String, Choice>{
        for (final e in parties.entries)
          for (final m in e.value)
            m.subject: e.key == 'Groen Eemdal' ? Choice.tegen : Choice.voor,
      };
      final v = await c.recordVote(doc, choices);
      final saved = c.votes(doc).single;
      expect(saved.subject, v.subject);
      expect(saved.isManual, isTrue);
      expect(saved.isOpen, isFalse);
      expect(saved.outcome, VoteOutcome.aangenomen);
      expect(c.ballots(v.subject), hasLength(choices.length));
    });
  });
}
