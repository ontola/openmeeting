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
  late Council c;

  String agent(String name) => 'did:ad:agent:${name.split(' ').first}';
  Member card(String name) => c.members.firstWhere((m) => m.name == name);
  LogEntry last() => c.clerkLog.first;

  setUp(() async {
    backend = InMemoryBackend();
    store = Store(backend: backend);
    final drives = await seedDemo(store, now: DateTime(2026, 10, 30, 15));
    c = Council(store, drives);
    await c.load();
    for (final m in c.members) {
      m.r.set(OmProp.agent, LinkValue(agent(m.name)));
      await m.r.save();
    }
    await c.setRoles(drives.me, {MemberAccess.griffie});
  });

  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  test('a meeting from concept to published, with what changed', () async {
    final g = c.gremia.firstWhere((g) => g.kind == GremiumKind.raad).subject;
    final start = DateTime(2026, 11, 5, 19, 30);
    final m = await c.createMeeting(
        gremium: g, name: 'Extra raad', start: start, concept: true);
    expect(last().name, 'Vergadering toegevoegd');
    expect(last().aboutName, 'Extra raad');
    expect(last().by, c.drives.me);

    await c.updateMeeting(m, gremium: g, name: 'Raad', start: start);
    expect(last().name, 'Vergadering gewijzigd');
    expect(last().description, 'naam: Extra raad → Raad');

    // Saved without a change: nothing happened.
    final n = c.clerkLog.length;
    await c.updateMeeting(m, gremium: g, name: 'Raad', start: start);
    expect(c.clerkLog, hasLength(n));

    await c.publish(m);
    expect(last().name, 'Vergadering gepubliceerd');
    await c.deleteTree(m);
    expect(last().name, 'Vergadering verwijderd');
    expect(last().aboutName, 'Raad');
  });

  test('roles, secrecy and who reads it', () async {
    await c.setRoles(card('Henk Mulder').subject,
        {MemberAccess.raadslid, MemberAccess.griffie});
    expect(last().name, 'Lid gewijzigd');
    expect(last().aboutName, 'Henk Mulder');
    expect(last().description, 'rollen: Raadslid → Griffie, Raadslid');

    final doc = c.allDocs.first;
    await c
        .setDocSecrecy(doc.subject, Secrecy.geheim, readers: [agent('Femke')]);
    final [readers, secrecy] = c.clerkLog.take(2).toList();
    expect(readers.name, 'Lezers van geheim stuk');
    expect(readers.description, contains('Femke Smit'));
    expect(readers.description, isNot(contains('Thijs')));
    expect(secrecy.description, contains('→ geheim'));
  });

  test('only the clerks read the log', () async {
    await c.addGremium('Commissie Zorg', GremiumKind.commissie);
    final drive = c.driveOf(last().subject)!;
    expect(drive, isNot(c.drives.council));
    expect((await store.getResource(drive)).getLinks(Props.read).toSet(),
        c.clerkAgents);
  });

  test('a document that goes to another item', () async {
    final m = c.myMeetings.firstWhere((m) => m.name == 'Commissie Ruimte');
    final [a, b, ...] = [
      for (final i in c.agenda(m.subject))
        if (c.docs(i.subject).isNotEmpty) i
    ];
    await c.moveDocTo(c.docs(a.subject).first.subject, b.subject);
    expect(last().description, 'agendapunt: ${a.name} → ${b.name}');
  });

  test('what a fractie does, and what a member does, is not logged', () async {
    final n = c.clerkLog.length;
    await c.setSaved(c.allDocs.first.subject, Channel.fractie, true);
    expect(c.clerkLog, hasLength(n));
    await c.setRoles(c.drives.me, {MemberAccess.raadslid});
    final m = c.clerkLog.length;
    await c.setMyParty('Groen Eemdal');
    expect(c.clerkLog, hasLength(m));
  });
}
