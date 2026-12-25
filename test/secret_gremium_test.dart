import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/ns.dart';
import 'package:openmeeting/data/ori.dart';
import 'package:openmeeting/data/seed.dart';

/// A geheime commissie (a "commissie stiekem") lives in its own drive that
/// only its members read. Who is not a member loads nothing of it.
void main() {
  late InMemoryBackend backend;
  late Store store;
  late CouncilDrives drives;
  late Council c;

  setUp(() async {
    backend = InMemoryBackend();
    store = Store(backend: backend);
    drives = await seedDemo(store, now: DateTime(2026, 10, 30, 15));
    backend.agent = drives.me;
    c = Council(store, drives);
    await c.load();
  });

  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  /// The council as [name] sees it, on the same device.
  Future<Council> as(String name) async {
    final card = c.members.firstWhere((m) => m.name == name).subject;
    final other = Council(
        store,
        CouncilDrives(
            council: drives.council, caucus: drives.caucus, me: card));
    await other.load();
    addTearDown(other.dispose);
    return other;
  }

  Gremium stiekem(Council c) =>
      c.gremia.firstWhere((g) => g.name == 'Commissie Stiekem');

  test('members see the geheime commissie with its meeting and stukken',
      () async {
    final g = stiekem(c);
    expect(g.secret, isTrue);
    expect(c.myGremia, contains(g));
    final m = c.myMeetings.firstWhere((m) => m.gremium == g.subject);
    final item = c.agenda(m.subject).last;
    final doc = c.docs(item.subject).single;
    expect(c.secretGremiumOf(doc.subject), g);
    expect(c.secrecyOfItem(item), Secrecy.geheim);
    expect(c.secrecyOfDoc(doc), Secrecy.geheim);
    expect(c.isPublic(m.r), isFalse);
    expect(c.driveOf(doc.subject), g.drive);
  });

  test('for a non-member it does not exist', () async {
    final pieter = await as('Pieter de Graaf');
    expect(
        pieter.gremia.map((g) => g.name), isNot(contains('Commissie Stiekem')));
    expect(pieter.meetings.map((m) => m.name),
        isNot(contains('Commissie Stiekem')));
    expect(await pieter.search('grondaankoop'), isEmpty);
  });

  test('comments go to the commissie, never to the fractie', () async {
    final g = stiekem(c);
    final m = c.meetings.firstWhere((m) => m.gremium == g.subject);
    expect(c.channelsFor(m.subject), [Channel.commissie, Channel.prive]);
    // Even when Fractie is asked for.
    await c.postRemark(m.subject, 'Wie heeft de taxatie gezien?',
        to: Audience(Channel.fractie));
    final r = c.remarks(m.subject).single;
    expect(r.channel, Channel.commissie);
    expect(backend.comments.last.drive, g.drive);
    final henk = c.members.firstWhere((m) => m.name == 'Henk Mulder');
    final noor = c.members.firstWhere((m) => m.name == 'Noor el Amrani');
    expect(c.canRead(henk, Channel.commissie, about: m.subject), isTrue);
    expect(c.canRead(noor, Channel.commissie, about: m.subject), isFalse);

    final pieter = await as('Pieter de Graaf');
    expect(pieter.remarks(m.subject), isEmpty);
    expect(pieter.searchRemarks('taxatie'), isEmpty);
  });

  test('a new geheime commissie; members come and go', () async {
    final noorCard = c.members.firstWhere((m) => m.name == 'Noor el Amrani');
    final g = await c.createSecretGremium('Commissie Integriteit',
        members: [drives.me, noorCard.subject]);
    final gremium = c.gremium(g)!;
    expect(gremium.secret, isTrue);
    expect(c.gremia, contains(gremium));
    final drive = await store.getResource(gremium.drive!, fresh: true);
    expect(drive.getLinks(Props.read), contains(noorCard.agent));

    final meeting = await c.createMeeting(
        gremium: g, name: 'Integriteit', start: DateTime(2026, 11, 9, 19));
    expect(c.driveOf(meeting), gremium.drive);

    final noor = await as('Noor el Amrani');
    expect(noor.meeting(meeting), isNotNull);
    final pieter = await as('Pieter de Graaf');
    expect(pieter.meeting(meeting), isNull);

    await c.setGremiumMembers(g, [drives.me]);
    final card = await store.getResource(noorCard.subject, fresh: true);
    expect(card.getLinks(OmProp.secretDrives), isNot(contains(gremium.drive)));
    final after = await store.getResource(gremium.drive!, fresh: true);
    expect(after.getLinks(Props.read), isNot(contains(noorCard.agent)));
    final noorLater = await as('Noor el Amrani');
    expect(noorLater.meeting(meeting), isNull);
  });

  test('a meeting moved to an open gremium leaves the secret drive', () async {
    final g = stiekem(c);
    final m = c.meetings.firstWhere((m) => m.gremium == g.subject);
    final ruimte = c.gremia.firstWhere((g) => g.name == 'Commissie Ruimte');
    await c.updateMeeting(m.subject,
        gremium: ruimte.subject, name: m.name, start: m.startsAt);
    expect(c.driveOf(m.subject), drives.council);
    expect(c.secretGremiumOf(m.subject), isNull);
    expect(Ori.meeting(c, c.meeting(m.subject)!)['name'], m.name);
  });
}
