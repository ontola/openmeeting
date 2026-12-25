import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/join.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/ns.dart';
import 'package:openmeeting/data/rights.dart';
import 'package:openmeeting/data/seed.dart';

/// The rights a council's drives carry for each role. That the server
/// enforces them is tested in atomic-server
/// (`server/tests/it/drive_audiences.rs`).
void main() {
  late InMemoryBackend backend;
  late Council c;

  /// Fake agents on every card, as after each person signed in once.
  String agent(String name) => 'did:ad:agent:${name.split(' ').first}';
  Doc firstDoc() {
    final ruimte = c.myMeetings.firstWhere((m) => m.name == 'Commissie Ruimte');
    final item = c
        .agenda(ruimte.subject)
        .firstWhere((i) => i.name.startsWith('Omgevingsvisie'));
    return c.docs(item.subject).first;
  }

  Member card(String name) => Member(c.all.firstWhere(
      (r) => r.isA(OmClass.member) && r.getString(Props.name) == name));

  setUp(() async {
    backend = InMemoryBackend();
    final store = Store(backend: backend);
    final drives = await seedDemo(store, now: DateTime(2026, 10, 30, 15));
    c = Council(store, drives);
    await c.load();
    for (final r in c.all.where((r) => r.isA(OmClass.member)).toList()) {
      r.set(OmProp.agent, LinkValue(agent(r.getString(Props.name)!)));
      await r.save();
    }
    // In this test I am the clerk.
    await c.setRoles(c.drives.me, {MemberAccess.griffie});
  });

  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  test('access follows the role on the card, unless the clerk set it', () {
    expect(accessFromRole('Griffier'), {MemberAccess.griffie});
    expect(accessFromRole('Raadslid'), {MemberAccess.raadslid});
    expect(accessFromRole('Fractievoorzitter'), {MemberAccess.raadslid});
    expect(accessFromRole('Wethouder Ruimte'), {MemberAccess.college});
    expect(accessFromRole('Burgemeester'), {MemberAccess.college});
    expect(accessFromRole('Fractieassistent'), {MemberAccess.fractie});
    expect(accessFromRole('Burgerlid'), {MemberAccess.fractie});
    expect(accessFromRole('Oud-raadslid', stored: 'geen'), isEmpty);
    expect(accessFromRole(''), isEmpty);
  });

  test('several roles on one card are kept, and none is no access', () {
    const two = {MemberAccess.raadslid, MemberAccess.griffie};
    expect(storedAccess(two), 'griffie raadslid');
    expect(accessFromRole('Raadslid', stored: storedAccess(two)), two);
    expect(accessFromRole('Raadslid', stored: storedAccess({})), isEmpty);
  });

  test('a council member who is also a clerk has the rights of both', () async {
    final henk = card('Henk Mulder').subject;
    await c.setRoles(henk, {MemberAccess.raadslid, MemberAccess.griffie});
    expect(c.resource(c.drives.council)!.getLinks(Props.write),
        contains(agent('Henk')));
    final doc = firstDoc();
    final vote = await c.openVote(doc.subject);
    expect(c.votersOf(vote.subject), contains(henk));
    await c.setDocSecrecy(doc.subject, Secrecy.geheim, readers: []);
    final drive = c.driveOf(doc.subject)!;
    expect(c.resource(drive)!.getLinks(Props.read), contains(agent('Henk')));

    // Back to one role: the clerk's rights go, the vote stays.
    await c.setRoles(henk, {MemberAccess.raadslid});
    expect(c.resource(drive)!.getLinks(Props.read),
        isNot(contains(agent('Henk'))));
    expect(c.resource(c.drives.council)!.getLinks(Props.write),
        isNot(contains(agent('Henk'))));
    expect(c.votersOf(vote.subject), contains(henk));
  });

  test('the council drive: everyone with a role reads, the clerk writes',
      () async {
    final council = c.resource(c.drives.council)!;
    final read = council.getLinks(Props.read).toSet();
    expect(read, contains(agent('Sanne')));
    expect(read, contains(agent('Koen'))); // wethouder
    expect(read, contains(agent('Esther'))); // griffier
    expect(council.getLinks(Props.write).toSet(),
        {agent('Sanne'), agent('Esther')});
  });

  test('a fractie member who is not in the council reads no besloten',
      () async {
    await c.setRoles(card('Noor el Amrani').subject, {MemberAccess.fractie});
    final doc = firstDoc();
    await c.setDocSecrecy(doc.subject, Secrecy.besloten);
    final drive = c.resource(c.doc(doc.subject)!.parent)!;
    final read = drive.getLinks(Props.read).toSet();
    expect(read, containsAll([agent('Sanne'), agent('Thijs'), agent('Koen')]));
    expect(read, isNot(contains(agent('Noor'))));
    // She still reads the openbare council drive and her fractie's drive.
    expect(c.resource(c.drives.council)!.getLinks(Props.read),
        contains(agent('Noor')));
    expect(c.resource(c.drives.caucus)!.getLinks(Props.read),
        contains(agent('Noor')));
  });

  test('the fractie drive: its own members, and not the clerk', () {
    final caucus = c.resource(c.drives.caucus)!;
    final read = caucus.getLinks(Props.read).toSet();
    expect(read, containsAll([agent('Thijs'), agent('Noor')]));
    expect(read, isNot(contains(agent('Henk')))); // another party
    expect(read, isNot(contains(agent('Esther'))));
    expect(caucus.getLinks(Props.write).toSet(), read);
  });

  test('geheim: its own drive, its readers and the clerks, on their cards',
      () async {
    final doc = firstDoc();
    await c
        .setDocSecrecy(doc.subject, Secrecy.geheim, readers: [agent('Henk')]);
    final drive = c.resource(c.doc(doc.subject)!.parent)!;
    expect(drive.getLinks(Props.read).toSet(),
        {agent('Henk'), agent('Sanne'), agent('Esther')});
    expect(card('Henk Mulder').r.getLinks(OmProp.secretDrives),
        contains(drive.subject));
    expect(card('Ria van Dijk').r.getLinks(OmProp.secretDrives),
        isNot(contains(drive.subject)));
    // Rights applied again change nothing.
    expect(await c.applyRights(), 0);
  });

  test('a geheim agenda item: its documents leave the open drive', () async {
    final item = c.item(firstDoc().agendaItem)!.subject;
    final before = c.docs(item).map((d) => d.subject).toList();
    expect(before, isNotEmpty);
    await c.setItemSecrecy(item, Secrecy.geheim);
    final late = await c.addDoc(item, name: 'Nagekomen');
    expect(c.docs(item).map((d) => d.subject), [...before, late]);
    for (final d in c.docs(item)) {
      expect(c.driveOf(d.subject), isNot(c.drives.council), reason: d.name);
      expect(c.resource(c.driveOf(d.subject))!.getLinks(Props.read),
          isNot(contains(agent('Koen'))));
    }
  });

  test('a vote: its voters may add a ballot, each writes only their own',
      () async {
    final doc = firstDoc();
    final vote = await c.openVote(doc.subject);
    final append = vote.r.getLinks(Props.append).toSet();
    expect(append, isNotEmpty);
    expect(append, isNot(contains(agent('Esther'))));
    expect(append, isNot(contains(agent('Koen'))));
    await c.castBallot(vote.subject, Choice.voor);
    final mine = c.ballots(vote.subject).single;
    expect(mine.r.getLinks(Props.write), [agent('Sanne')]);
  });

  test('a geheim document from the old layout leaves its folder', () async {
    // The old layout: one confidential drive with a Geheim folder in it.
    final doc = firstDoc();
    await c.setDocSecrecy(doc.subject, Secrecy.besloten);
    final besloten = c.doc(doc.subject)!.parent!;
    final folder = c.store.newResource(parent: besloten, isA: [
      Classes.folder
    ], props: {
      Props.name: 'Geheim',
      Props.read: [agent('Ria'), agent('Sanne')],
    });
    await folder.save();
    final r = c.doc(doc.subject)!.r;
    r.set(OmProp.secrecy, Secrecy.geheim.name);
    r.moveTo(folder.subject);
    await r.save();
    final again = Council(c.store, c.drives);
    await again.load();

    await again.applyRights();
    final drive = again.resource(again.doc(doc.subject)!.parent)!;
    expect(drive.subject, isNot(besloten));
    expect(drive.getLinks(Props.read).toSet(),
        {agent('Ria'), agent('Sanne'), agent('Esther')});
    again.dispose();
  });

  test('not the clerk: applying rights does nothing', () async {
    await c.setRoles(c.drives.me, {MemberAccess.raadslid});
    expect(c.rolesOf(c.me), {MemberAccess.raadslid});
    expect(await c.applyRights(), 0);
  });

  test('joining: the agent that opened the claim is put on the card', () async {
    final ria = card('Ria van Dijk');
    final claim = await c.claimFor(ria.subject);
    expect(await c.claimFor(ria.subject), claim, reason: 'unopened, reused');
    // The server adds whoever accepted the invite to the claim's writers.
    final r = c.resource(claim)!;
    r.set(Props.write, [...r.getLinks(Props.write), 'did:ad:agent:nieuw']);
    await r.save();
    await c.applyRights();
    expect(c.member(ria.subject)!.agent, 'did:ad:agent:nieuw');
    expect(c.resource(c.drives.council)!.getLinks(Props.read),
        contains('did:ad:agent:nieuw'));
    // A new link for Ria is a new claim.
    expect(await c.claimFor(ria.subject), isNot(claim));
  });

  test('a join link survives being pasted with words around it', () {
    const link = JoinLink(
        server: 'https://eemdal.atomic.place',
        invite: 'https://eemdal.atomic.place/app/invite?token=a%2Bb',
        council: 'did:ad:raad',
        caucus: 'did:ad:fractie',
        member: 'did:ad:kaart');
    final text = 'Hoi Ria, open deze link: ${link.encode()} groet, Esther';
    final back = JoinLink.parse(text)!;
    expect(back.server, link.server);
    expect(back.invite, link.invite);
    expect(back.council, link.council);
    expect(back.caucus, link.caucus);
    expect(back.member, link.member);
    expect(JoinLink.parse('geen link'), isNull);
    expect(
        JoinLink.parse(
            'openmeeting://join?server=ftp://x&invite=i&council=c&caucus=f&member=m'),
        isNull);
  });

  test('a join link for the web app keeps the invite behind the #', () {
    const link = JoinLink(
        server: 'https://eemdal.atomic.place',
        invite: 'https://eemdal.atomic.place/app/invite?token=a%2Bb',
        council: 'atomic:raad',
        caucus: 'atomic:fractie',
        member: 'atomic:kaart');
    final web = link.encodeWeb('https://openmeeting.eu/app/');
    expect(web, startsWith('https://openmeeting.eu/app/#join?'));
    expect(Uri.parse(web).query, isEmpty);
    final back = JoinLink.parse('Open deze link: $web groet, Esther')!;
    expect(back.invite, link.invite);
    expect(back.council, link.council);
    // Without an invite: for who has access already.
    final known = JoinLink(
        server: link.server,
        council: link.council,
        caucus: link.caucus,
        member: link.member);
    expect(JoinLink.parse(known.encode())!.invite, isNull);
    expect(JoinLink.parse('https://openmeeting.eu/app/'), isNull);
  });
}
