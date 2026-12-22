import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/annotations.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/ns.dart';
import 'package:openmeeting/data/rights.dart';
import 'package:openmeeting/data/seed.dart';

/// Notes shared with people picked by name.
void main() {
  late InMemoryBackend backend;
  late Store store;
  late CouncilDrives drives;
  late Council c;

  setUp(() async {
    backend = InMemoryBackend();
    store = Store(backend: backend);
    drives = await seedDemo(store, now: DateTime(2026, 10, 30, 15));
    c = Council(store, drives);
    await c.load();
  });

  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  Doc doc() => c.all
      .where((r) => r.isA(OmClass.document))
      .map(Doc.new)
      .firstWhere((d) => d.name.startsWith('Raadsvoorstel Omgevingsvisie'));

  /// Raadsleden outside my fractie.
  List<Member> others() => [
        for (final m in c.members)
          if (m.subject != drives.me &&
              m.party != c.me.party &&
              c.accessOf(m) == MemberAccess.raadslid)
            m
      ];

  Future<Council> asMember(Member m) async {
    final caucus = await store.createDrive(m.party);
    final other = Council(
        store,
        CouncilDrives(
            council: drives.council, caucus: caucus.subject, me: m.subject));
    await other.load();
    return other;
  }

  const pen = CanvasStroke(
      color: 0xFF1F3A93, width: 2.2, path: [Offset(10, 20), Offset(30, 40)]);

  test('only who I picked sees what I share', () async {
    final [bram, noor, ...] = others();
    final d = doc();
    final to = await c.shareWith([bram.subject]);
    expect(c.audienceLabel(to), bram.name);
    expect(c.audiencesFor(d.subject), contains(to));
    await c.postRemark(d.subject, 'Trekken we samen op?', to: to);
    await c.setStrokes(d.subject, 1, [pen], to: to);
    expect(c.canReadIn(bram, to), isTrue);
    expect(c.canReadIn(noor, to), isFalse);

    final his = await asMember(bram);
    addTearDown(his.dispose);
    final got = his.remarks(d.subject).singleWhere((r) => r.to == to);
    expect(got.plain, 'Trekken we samen op?');
    expect(his.annotations(d.subject).where((a) => a.to == to).single.strokes,
        hasLength(1));
    expect(his.audienceLabel(to), c.me.name);

    // An answer stays between us.
    await his.postRemark(d.subject, 'Graag', replyTo: got.id);
    expect(his.remarks(d.subject).last.to, to);

    final hers = await asMember(noor);
    addTearDown(hers.dispose);
    expect(hers.noteGroups, isEmpty);
    expect(hers.remarks(d.subject).where((r) => r.channel == Channel.groep),
        isEmpty);
    expect(hers.annotations(d.subject).where((a) => a.to == to), isEmpty);
  });

  test('the same people share one drive', () async {
    final [bram, noor, ...] = others();
    final both = await c.shareWith([bram.subject, noor.subject]);
    expect(await c.shareWith([noor.subject, bram.subject]), both);
    expect(await c.shareWith([bram.subject]), isNot(both));
    expect(c.noteGroups, hasLength(2));
    await expectLater(c.shareWith([]), throwsStateError);
  });

  test('its lists follow the accounts of its members', () async {
    final bram = others().first;
    final to = await c.shareWith([bram.subject]);
    Future<List<String>> readers() async =>
        (await store.getResource(to.group!)).getLinks(Props.read);
    expect(await readers(), [c.me.agent]);

    final card = await store.getResource(bram.subject);
    card.set(OmProp.agent, const LinkValue('did:ad:agent:bram'));
    await card.save();
    Future<Council> restart() async {
      final again = Council(store, drives);
      await again.load();
      addTearDown(again.dispose);
      return again;
    }

    await restart();
    expect(await readers(), unorderedEquals([c.me.agent, 'did:ad:agent:bram']));

    card.set(OmProp.access, MemberAccess.geen.name);
    await card.save();
    await restart();
    expect(await readers(), [c.me.agent]);
  });

  test('not on what they cannot read', () async {
    final d = doc();
    final outsider = c.members.firstWhere(
        (m) => m.party != c.me.party && c.accessOf(m) == MemberAccess.raadslid);
    final card = await store.getResource(outsider.subject);
    card.set(OmProp.access, MemberAccess.fractie.name);
    await card.save();
    final mine = Council(store, drives);
    await mine.load();
    addTearDown(mine.dispose);
    final to = await mine.shareWith([outsider.subject]);
    expect(mine.audiencesFor(d.subject), contains(to));

    // Besloten: a fractie member outside the council does not read it.
    await mine.setDocSecrecy(d.subject, Secrecy.besloten);
    expect(mine.peopleFor(d.subject).map((m) => m.subject),
        isNot(contains(outsider.subject)));
    expect(mine.audiencesFor(d.subject), isNot(contains(to)));
    // And what I still send there stays with me.
    await mine.postRemark(d.subject, 'Voor mij dan', to: to);
    expect(mine.remarks(d.subject).last.to, Audience.prive);
    await expectLater(
        mine.setStrokes(d.subject, 1, [pen], to: to), throwsStateError);

    await mine.setDocSecrecy(d.subject, Secrecy.geheim);
    expect(mine.peopleFor(d.subject), isEmpty);
    expect(mine.strokeAudiences(d.subject), [Audience.prive]);
  });
}
