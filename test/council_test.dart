import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/ori.dart';
import 'package:openmeeting/data/seed.dart';

void main() {
  late InMemoryBackend backend;
  late Council c;

  setUp(() async {
    backend = InMemoryBackend();
    final store = Store(backend: backend);
    final drives = await seedDemo(store, now: DateTime(2026, 10, 30, 15));
    backend.agent = drives.me;
    c = Council(store, drives);
    await c.load();
  });

  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  test('my meetings, with agendas and documents', () async {
    expect(c.me.name, 'Sanne de Vries');
    expect(c.myGremia.map((g) => g.name), contains('Fractie Groen Eemdal'));
    expect(c.myGremia.map((g) => g.name),
        isNot(contains('Commissie Bestuur en Middelen')));
    final ruimte = c.myMeetings.firstWhere((m) => m.name == 'Commissie Ruimte');
    final agenda = c.agenda(ruimte.subject);
    expect(agenda, hasLength(7));
    expect(agenda.first.kind, ItemKind.kop);
    final visie = agenda.firstWhere((i) => i.name.startsWith('Omgevingsvisie'));
    expect(c.docs(visie.subject), hasLength(3));
    expect(c.meetingOf(visie)?.subject, ruimte.subject);
  });

  test('vote on a document: open, cast, change, close', () async {
    final begroting = c.meetings
        .expand((m) => c.agenda(m.subject))
        .expand((i) => c.docs(i.subject))
        .firstWhere((d) => d.name == 'Programmabegroting 2027');
    final vote = await c.openVote(begroting.subject);
    expect(c.votes(begroting.subject).single.isOpen, isTrue);

    await c.castBallot(vote.subject, Choice.tegen);
    await c.castBallot(vote.subject, Choice.voor); // change of mind: one ballot
    expect(c.ballots(vote.subject), hasLength(1));
    final others = c.gremia
        .firstWhere((g) => g.name == 'Gemeenteraad')
        .members
        .where((s) => s != c.drives.me);
    for (final s in others.take(6)) {
      await c.castBallot(vote.subject, Choice.voor, voter: s);
    }
    await c.closeVote(vote.subject);
    expect(c.votes(begroting.subject).single.result,
        startsWith('Aangenomen (unaniem), 7 voor'));

    // Closed: no more ballots.
    await c.castBallot(vote.subject, Choice.tegen);
    expect(c.myBallot(vote.subject)!.choice, Choice.voor);
  });

  test('the old motion has its closed vote', () async {
    final motie = c.meetings
        .expand((m) => c.agenda(m.subject))
        .expand((i) => c.docs(i.subject))
        .firstWhere((d) => d.kind == DocKind.motie);
    final vote = c.votes(motie.subject).single;
    expect(vote.isOpen, isFalse);
    expect(c.tally(vote.subject),
        {Choice.voor: 9, Choice.tegen: 3, Choice.onthouden: 0});
  });

  test('comments on anything, per channel, with mentions for me', () async {
    final doc = c.meetings
        .expand((m) => c.agenda(m.subject))
        .expand((i) => c.docs(i.subject))
        .firstWhere((d) => d.name == 'Raadsvoorstel krediet fietsparkeren');
    final before = c.remarks(doc.subject).length;
    await c.postRemark(doc.subject, 'Waarom geen ondergrondse stalling?');
    final mine = c.remarks(doc.subject).last;
    expect(c.remarks(doc.subject), hasLength(before + 1));
    expect(mine.mine, isTrue);
    expect(mine.channel, Channel.fractie);
    expect(backend.comments.last.drive, c.drives.caucus);

    await c.postRemark(doc.subject, 'Voor mezelf', to: Audience(Channel.prive));
    expect(c.remarks(doc.subject).last.channel, Channel.prive);
    // A reply stays where the comment it answers is.
    await c.postRemark(doc.subject, 'Eens',
        to: Audience(Channel.raad), replyTo: mine.id);
    expect(c.remarks(doc.subject).last.channel, Channel.fractie);
    expect(c.remarks(doc.subject).last.replyTo, mine.id);

    // Someone of another party names me on a meeting, in the council drive.
    final other = c.members
        .firstWhere((m) => m.subject != c.drives.me && m.party != c.me.party);
    expect(c.canRead(other, Channel.fractie), isFalse);
    expect(c.canRead(other, Channel.raad), isTrue);
    final meeting = c.meetings.first.subject;
    backend.agent = other.agent;
    await c.postRemark(
        meeting, 'Kwispelvraag voor ${Comment.mention(c.me.agent, c.me.name)}',
        to: Audience(Channel.raad));
    backend.agent = c.drives.me;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final forMe = c.forMe.first;
    expect(forMe.about, meeting);
    expect(forMe.member?.subject, other.subject);
    expect(forMe.channel, Channel.raad);
    expect(c.searchRemarks('kwispelvraag').single.id, forMe.id);

    await c.editRemark(mine.id, 'Toch een ondergrondse stalling?');
    expect(c.remark(mine.id)?.editedAt, isNotNull);
    await c.deleteRemark(mine.id);
    expect(c.remark(mine.id), isNull);
  });

  test('exports to OpenBesluitvorming and imports back', () async {
    final m = c.myMeetings.firstWhere((x) => x.name == 'Commissie Ruimte');
    final ori = Ori.meeting(c, m);
    expect(ori['type'], 'Meeting');
    expect(ori['status'], 'gepland');
    final agenda = ori['agenda'] as List;
    expect(agenda, hasLength(7));
    expect((agenda.first as Map)['is_heading'], true);
    expect((agenda[1] as Map)['classification'], 'hamerstuk');
    expect(((agenda[3] as Map)['documents'] as List), hasLength(3));

    final folder = m.parent!;
    final copy = await Ori.importMeeting(c.store, folder, m.gremium!, ori);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    // Round trip: same ORI ids, same agenda and documents.
    final again = Ori.meeting(c, c.meeting(copy)!);
    expect(again['id'], ori['id']);
    List<Object?> ids(Map<String, Object?> o) => [
          for (final i in o['agenda'] as List) ...[
            (i as Map)['id'],
            for (final d in i['documents'] as List) (d as Map)['id'],
          ]
        ];
    expect(ids(again), ids(ori));

    final motie = c.meetings
        .expand((x) => c.agenda(x.subject))
        .expand((i) => c.docs(i.subject))
        .firstWhere((d) => d.kind == DocKind.motie);
    final ballots = Ori.ballots(c, c.votes(motie.subject).single);
    expect(ballots, hasLength(12));
    expect(ballots.where((b) => b['option'] == 'voor'), hasLength(9));
    expect(ballots.first['type'], 'Vote');
    expect(ballots.first['document'], motie.subject);
  });

  test('search finds meetings, documents and comments', () async {
    expect((await c.search('omgevingsvisie')).length, greaterThanOrEqualTo(2));
    expect(c.searchRemarks('landschapsplan'), isNotEmpty);
    expect(await c.search(''), isEmpty);
  });
}
