import 'dart:typed_data';

import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/ns.dart';
import 'package:openmeeting/data/ods_feed.dart';
import 'package:openmeeting/data/ori.dart';
import 'package:openmeeting/data/seed.dart';

/// Gives an uploaded file a public address, as a server does.
class _ServedFiles extends InMemoryBackend {
  @override
  Future<String> uploadFile(
      String parent, String filename, String mimetype, Uint8List bytes) async {
    final subject = await super.uploadFile(parent, filename, mimetype, bytes);
    final file = await Store(backend: this).getResource(subject, fresh: true);
    file.set(Props.downloadUrl,
        'https://raad.example.nl/download/${Uri.encodeComponent(subject)}');
    await file.save();
    return subject;
  }
}

void main() {
  late InMemoryBackend backend;
  late Council c;

  setUp(() async {
    backend = _ServedFiles();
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

  Future<List<Map>> entries(Publication p) async {
    final council = await c.store.getResource(c.drives.council);
    final feed =
        await c.store.getResource(council.getLink(OmProp.publicationFeed)!);
    return [
      for (final s in await feed.childSubjects(limit: 100000))
        if ((await c.store.getResource(s)).getJson(AtomicNs.feedRecord)
            case final Map r)
          r
    ];
  }

  test('records follow the ODS shape and leave out what is not openbaar', () {
    final records = Ods.records(c, organisatiecode: 'gm9999');
    expect(records, isNotEmpty);
    final types = records.values.map((r) => r['resourceType']).toSet();
    expect(types, {'Vergadering', 'Agendapunt', 'Informatieobject'});

    final ruimte = c.meetings.firstWhere((m) => m.name == 'Commissie Ruimte');
    final m = records[Ods.keyOf('Vergadering', Ori.idOf(ruimte))]!;
    expect(m['op'], 'upsert');
    expect(m['resource'],
        {'organisatiecode': 'gm9999', 'bronidentificatie': Ori.idOf(ruimte)});
    final data = m['data'] as Map;
    expect(data['dossiertype'], 'vergadering');
    expect(data['naam'], 'Commissie Ruimte');
    expect((data['organisatie'] as Map)['gemeente'], 'gm9999');
    expect(data['agendapunten'], isNotEmpty);

    for (final r in records.values) {
      final d = r['data'] as Map;
      // Required by ODS 0.0.3.
      expect(d['bronidentificatie'], isNotEmpty);
      expect(d['organisatie'], isNotNull);
      switch (r['resourceType']) {
        case 'Vergadering':
          expect(d['naam'], isNotNull);
        case 'Agendapunt':
          expect(d['agendapuntnaam'], isNotNull);
          expect(d['vergadering'], isNotNull);
        case 'Informatieobject':
          expect(d['titel'], isNotNull);
          expect(d['wooinformatiecategorie'], Ods.vergaderstuk);
      }
    }

    // Nothing of a fractie meeting, nothing besloten or geheim.
    final published = records.values
        .map((r) => (r['resource'] as Map)['bronidentificatie'])
        .toSet();
    for (final meeting in c.meetings) {
      if (!c.exportable(meeting.r)) {
        expect(published, isNot(contains(Ori.idOf(meeting))));
      }
      for (final d in c.meetingDocs(meeting.subject)) {
        if (!c.isPublic(d.r)) {
          expect(published, isNot(contains(Ori.idOf(d))));
        }
      }
    }
  });

  test('start, sync, nothing new, then withdraw and redact', () async {
    final pings = <String>[];
    final p = Publication(c, ping: (url) async => pings.add(url));
    expect(await p.sync(), isA<SyncResult>());
    expect(() => p.start('Soest'), throwsArgumentError);
    await p.start('GM0342');
    expect(await p.organisatiecode(), 'gm0342');
    final service = await p.serviceUrl('https://raad.example.nl/');
    expect(service, startsWith('https://raad.example.nl/sync-feed/'));

    final first = await p.sync(server: 'https://raad.example.nl');
    final want = Ods.records(c, organisatiecode: 'gm0342');
    expect(first.written, want.length);
    expect(pings, [service]);
    expect(await entries(p), hasLength(want.length));

    // Again: nothing changed, nothing written, no ping.
    final again = await p.sync(server: 'https://raad.example.nl');
    expect(again.changed, isFalse);
    expect(pings, hasLength(1));

    // A document that becomes besloten is taken back.
    final doc = c.meetings
        .expand((m) => c.meetingDocs(m.subject))
        .firstWhere((d) => c.isPublic(d.r) && c.exportable(d.r));
    await c.setDocSecrecy(doc.subject, Secrecy.besloten);
    final third = await p.sync();
    expect(third.withdrawn, greaterThanOrEqualTo(1));
    final gone = (await entries(p)).firstWhere(
        (r) => (r['resource'] as Map)['bronidentificatie'] == Ori.idOf(doc));
    expect(gone['op'], 'delete');
    expect(gone['verwijderreden'], 'niet_langer_openbaar');
    expect(gone.containsKey('data'), isFalse);

    final ruimte = c.meetings.firstWhere((m) => m.name == 'Commissie Ruimte');
    final before = (await entries(p)).length;
    expect(await p.redact('Vergadering', Ori.idOf(ruimte)), isTrue);
    // The redact was written, then the entry destroyed: it is gone, and the
    // next sync does not publish the meeting again.
    expect((await entries(p)).length, before - 1);
    await p.sync(server: 'https://raad.example.nl');
    expect(
        (await entries(p)).where((r) =>
            (r['resource'] as Map)['bronidentificatie'] == Ori.idOf(ruimte)),
        isEmpty);
  });

  test('the drive is readable by everyone, the feed describes itself',
      () async {
    final p = Publication(c);
    final feed = await p.start('gm0342');
    final drive = await c.store.getResource(feed.parent!);
    expect(drive.getLinks(Props.read), [Props.publicAgent]);
    final description = feed.getJson(AtomicNs.feedDescription) as Map;
    expect(description['rol'], 'bronhouder');
    expect(description['resourceTypes'],
        ['Vergadering', 'Agendapunt', 'Informatieobject']);
    // Starting again keeps the same feed and only changes the code.
    final again = await p.start('gm0343');
    expect(again.subject, feed.subject);
    expect(await p.organisatiecode(), 'gm0343');
  });

  test('the public page gets the text, the contact, the colour and the logo',
      () async {
    final p = Publication(c);
    await expectLater(
        p.setPage((text: 'Welkom', contact: '')), throwsStateError);
    final feed = await p.start('gm0342');
    Future<Map?> page() async => ((await c.store.getResource(feed.subject))
        .getJson(AtomicNs.feedDescription) as Map)[Publication.pageKey] as Map?;
    await p.setPage((text: ' Welkom ', contact: 'griffie@example.nl'));
    await expectLater(
        p.setPage((text: '', contact: 'geen adres')), throwsArgumentError);
    expect(await p.page(), (text: 'Welkom', contact: 'griffie@example.nl'));

    final logo = PickedFile('logo.png', Uint8List.fromList([1, 2, 3]));
    await c.setBrandColor('#1F6FA8');
    await c.setLogo(logo);
    await p.sync();
    final first = (await page())!;
    expect(first['kleur'], '#1F6FA8');
    expect(first['logo'], startsWith('https://raad.example.nl/download/'));
    expect(first['tekst'], 'Welkom');
    // The public reads a copy, not the council's own file.
    expect(first['logo'], isNot(contains(Uri.encodeComponent(c.logo!))));

    // The same logo is not copied again; another code keeps the page.
    await p.sync();
    await p.start('gm0343');
    expect(await page(), first);

    final copy =
        (await c.store.getResource(feed.subject)).getLink(OmProp.publishedFile);
    await c.setLogo(null);
    await c.setBrandColor('');
    await p.sync();
    expect(await page(), {'tekst': 'Welkom', 'contact': 'griffie@example.nl'});
    expect(await c.store.getResourceOrNull(copy!), isNull);
    await p.setPage((text: '', contact: ''));
    expect(await page(), isNull);
  });
}
