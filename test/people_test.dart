import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/ns.dart';
import 'package:openmeeting/data/open_export.dart';
import 'package:openmeeting/data/rights.dart';
import 'package:openmeeting/data/seed.dart';

void main() {
  late InMemoryBackend backend;
  late Store store;
  late Council c;

  Member card(String name) => c.members.firstWhere((m) => m.name == name);
  String agent(String name) => 'did:ad:agent:${name.toLowerCase()}';
  List<String> readers(String drive) => c.resource(drive)!.getLinks(Props.read);

  setUp(() async {
    backend = InMemoryBackend();
    store = Store(backend: backend);
    final drives = await seedDemo(store, now: DateTime(2026, 10, 30, 15));
    backend.agent = drives.me;
    c = Council(store, drives);
    await c.load();
    for (final m in c.members) {
      m.r.set(OmProp.agent, LinkValue(agent(m.name.split(' ').first)));
      await m.r.save();
    }
    await c.setAccess(drives.me, MemberAccess.griffie);
  });
  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  String raad() => c.gremia.firstWhere((g) => g.name == 'Gemeenteraad').subject;

  test('a new member, moved to another fractie, then removed', () async {
    final m = await c.addMember(
        name: ' Ali Demir ',
        role: 'Raadslid',
        party: 'Eemdal Lokaal',
        gremia: {raad()});
    expect(c.member(m)!.name, 'Ali Demir');
    expect(c.gremium(raad())!.members, contains(m));
    expect(
        c.membersByParty['Eemdal Lokaal']!.map((x) => x.subject), contains(m));
    await c.updateMember(m,
        name: 'Ali Demir',
        role: 'Fractieassistent',
        party: 'Liberaal Eemdal',
        access: MemberAccess.fractie,
        gremia: const {});
    expect(c.gremium(raad())!.members, isNot(contains(m)));
    expect(c.member(m)!.party, 'Liberaal Eemdal');
    expect(c.removeBlocked(m), isNull);
    await c.removeMember(m);
    expect(c.member(m), isNull);
    for (final g in c.gremia) {
      expect(g.members, isNot(contains(m)), reason: g.name);
    }
  });

  test('who voted stays on the record and can only be blocked', () async {
    final voter = c
        .ballots(c
            .votingRecord({for (final m in c.members) m.subject})
            .first
            .vote
            .subject)
        .firstWhere((b) => b.voter != c.drives.me)
        .voter!;
    expect(c.removeBlocked(voter), contains('gestemd'));
    await expectLater(c.removeMember(voter), throwsStateError);
  });

  test('the last clerk who can sign in keeps their role', () async {
    await c.setAccess(card('Esther Kok').subject, MemberAccess.raadslid);
    expect(c.clerkAgents, hasLength(1));
    await expectLater(
        c.setAccess(c.drives.me, MemberAccess.geen), throwsStateError);
    expect(c.myAccess, MemberAccess.griffie);
  });

  test('blocked, or no longer a clerk: out of the geheim drives too', () async {
    final doc = c.allDocs.first;
    await c.setDocSecrecy(doc.subject, Secrecy.geheim,
        readers: [agent('Henk'), agent('Femke')]);
    final drive = c.driveOf(doc.subject)!;
    expect(readers(drive), containsAll([agent('Henk'), agent('Esther')]));
    await c.setAccess(card('Henk Mulder').subject, MemberAccess.geen);
    expect(readers(drive), isNot(contains(agent('Henk'))));
    expect(readers(c.drives.council), isNot(contains(agent('Henk'))));
    await c.setAccess(card('Esther Kok').subject, MemberAccess.raadslid);
    expect(readers(drive), isNot(contains(agent('Esther'))));
    expect(readers(drive), contains(agent('Femke')));
  });

  test('a new fractie keeps its drive until somebody joined', () async {
    final f = await c.addGremium('Nieuw Eemdal', GremiumKind.fractie);
    final drive = c.gremium(f)!.drive!;
    final writers = (await store.getResource(drive)).getLinks(Props.write);
    final m = await c.addMember(name: 'Bo Vos', party: 'Nieuw Eemdal');
    expect(c.gremium(f)!.members, [m]);
    expect(c.caucusFor(m), drive);
    expect((await store.getResource(drive)).getLinks(Props.write), writers);
    c.resource(m)!.set(OmProp.agent, LinkValue(agent('Bo')));
    await c.resource(m)!.save();
    await c.applyRights();
    expect(
        (await store.getResource(drive)).getLinks(Props.read), [agent('Bo')]);

    expect(c.removeGremiumBlocked(f), contains('leden'));
    await c.renameGremium(f, 'Eemdal Vooruit');
    expect(c.member(m)!.party, 'Eemdal Vooruit');
    expect(c.caucusFor(m), drive);
    await expectLater(c.addGremium('eemdal vooruit', GremiumKind.commissie),
        throwsArgumentError);
    expect(c.removeGremiumBlocked(raad()), contains('vergaderingen'));
  });

  test('what is kept about somebody', () async {
    final id = c.drives.me;
    final m = await c.createMeeting(
        gremium: raad(),
        name: 'Werkbezoek',
        start: DateTime(2027),
        kind: CalendarKind.evenement,
        signUp: true);
    await c.signUp(m, true);
    final data = c.personalData(id);
    bool has(String kind, [String text = '']) =>
        data.any((d) => d.$1 == kind && d.$2.contains(text));
    expect(has('Naam', 'Sanne'), isTrue);
    expect(has('Lid van', 'Gemeenteraad'), isTrue);
    expect(has('Stem'), isTrue);
    expect(has('Aangemeld', 'Werkbezoek'), isTrue);
  });

  test('the export: the same in every format, and only what is openbaar',
      () async {
    final secret = c.allDocs.first;
    await c.setDocSecrecy(secret.subject, Secrecy.geheim);
    final item = c.item(c.allDocs.last.agendaItem)!;
    await c.setItemSecrecy(item.subject, Secrecy.besloten);
    final e = OpenExport(c, now: DateTime.utc(2026, 11));
    final text = utf8.decode(e.json());
    final json = jsonDecode(text) as Map;
    expect(json['meetings'], isNotEmpty);
    expect(json['persons'], hasLength(c.members.length));
    final xml = utf8.decode(e.xml());
    final zip = ZipDecoder().decodeBytes(e.tables());
    final csv = [
      for (final f in zip) utf8.decode(Uint8List.fromList(f.readBytes()!))
    ].join();
    for (final out in [text, xml, csv]) {
      expect(out, isNot(contains(secret.name)));
      expect(out, isNot(contains(item.name)));
      expect(out, isNot(contains('Stiekem')));
      expect(out, isNot(contains('Fractievergadering')));
    }
    expect(
        '<meeting>'.allMatches(xml).length, (json['meetings'] as List).length);
    final docs = utf8.decode(zip.findFile('documents.csv')!.readBytes()!);
    expect('\r\n'.allMatches(docs).length,
        greaterThan(3)); // a header and its rows
  });

  test('the status of the long-term agenda', () async {
    final now = DateTime(2026, 10, 30);
    final lines = c.longTermAgenda(now);
    for (final l in lines) {
      if (l.view case final FollowUp f) {
        expect(l.status(now),
            f.overdue(now) ? PlanStatus.telaat : isNot(PlanStatus.telaat));
      } else if (l.view is AgendaItem) {
        expect(l.status(now), PlanStatus.geagendeerd);
      }
    }
  });
}
