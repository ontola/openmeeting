import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/migration_source.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/ns.dart';
import 'package:openmeeting/data/obv.dart';
import 'package:openmeeting/data/seed.dart';

/// A package as docs/MIGRATIE.md describes it: an openbare raadsvergadering
/// with something besloten and geheim on it, and a besloten one.
Map<String, Object> package() => {
      'migratie.json': {
        'format': 'openmeeting-migratie',
        'version': 1,
        'organization': 'Eemdal',
      },
      'vergaderingen/1.json': {
        'id': 'meeting:oud:1',
        'name': 'Raad',
        'committee': {'name': 'Gemeenteraad'},
        'start_date': '2019-03-07T19:30:00Z',
        'secrecy': 'openbaar',
        'documents': [
          {
            'id': 'doc:oproep',
            'name': 'Oproep',
            'secrecy': 'openbaar',
            'file': 'bestanden/oproep.pdf',
          }
        ],
        'agenda': [
          {
            'id': 'item:1',
            'title': 'Zwembad',
            'number': '1',
            'secrecy': 'openbaar',
            'documents': [
              {
                'id': 'doc:voorstel',
                'name': 'Voorstel zwembad',
                'classification': 'voorstel',
                'secrecy': 'openbaar',
                'file': 'bestanden/voorstel.pdf',
                'sha256': '${sha256.convert(utf8.encode('voorstel'))}',
              },
              {
                'id': 'doc:raming',
                'name': 'Raming aannemer',
                'secrecy': 'besloten',
                'file': 'bestanden/raming.pdf',
              },
              {'id': 'doc:zoek', 'name': 'Zoekgeraakt', 'secrecy': 'openbaar'},
            ],
            'agenda_items': [
              {
                'id': 'item:1a',
                'title': 'Moties',
                'secrecy': 'openbaar',
                'documents': <Object>[],
              }
            ],
          },
          {
            'id': 'item:2',
            'title': 'Grondaankoop Kerkpad',
            'description': 'Bod op perceel 12',
            'number': '2',
            'secrecy': 'geheim',
            'documents': [
              {
                'id': 'doc:bod',
                'name': 'Bod',
                'secrecy': 'openbaar',
                'file': 'bestanden/bod.pdf',
              },
            ],
          },
        ],
        'motions': [
          {
            'id': 'motie:1',
            'name': 'Motie duikplank',
            'agenda_item': 'item:1a',
            'secrecy': 'openbaar',
            'result': 'aangenomen',
            'file': 'bestanden/motie.pdf',
            'votes': [
              {
                'voter': 'p:1',
                'voter_name': 'A. Oud',
                'option': 'voor',
                'group_name': 'Lokaal'
              },
              {'voter': 'p:2', 'voter_name': 'B. Oud', 'option': 'tegen'},
            ],
          }
        ],
        'recordings': [
          {'id': 'rec:1', 'media_url': 'https://example.nl/raad.mp4'}
        ],
      },
      'vergaderingen/2.json': {
        'id': 'meeting:oud:2',
        'name': 'Presidium',
        'start_date': '2019-04-01T19:30:00Z',
        'agenda': [
          {
            'id': 'item:3',
            'title': 'Klacht',
            'documents': [
              {
                'id': 'doc:klacht',
                'name': 'Klacht',
                'file': 'bestanden/klacht.pdf'
              }
            ]
          }
        ],
      },
      for (final f in [
        'oproep', 'voorstel', 'raming', 'bod', 'motie', 'klacht' //
      ])
        'bestanden/$f.pdf': f,
    };

InputStream zip(Map<String, Object> files) {
  final a = Archive();
  files.forEach((name, content) => a.addFile(ArchiveFile.bytes(
      name, utf8.encode(content is String ? content : jsonEncode(content)))));
  return InputMemoryStream(ZipEncoder().encodeBytes(a));
}

void main() {
  late InMemoryBackend backend;
  late Store store;
  late Council c;

  setUp(() async {
    backend = InMemoryBackend();
    store = Store(backend: backend);
    c = Council(store, await seedDemo(store));
    await c.load();
  });
  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  Future<Migration> migrate(MigrationSource source,
      {void Function(Migration)? review}) async {
    final m = Migration(c, source);
    await m.read();
    review?.call(m);
    await m.run();
    return m;
  }

  Resource byId(String id) =>
      c.all.singleWhere((r) => r.getString(OmProp.oriIdentifier) == id);
  Map<String, (int, int)> counts(Migration m) =>
      m.counts.map((k, v) => MapEntry(k, (v.source, v.here)));
  List<String> serious(Migration m) => [
        for (final p in m.problems)
          if (p.serious) '${p.what}: ${p.problem}'
      ];

  group('a package', () {
    test('comes over whole, each part where only its readers can read it',
        () async {
      final m = await migrate(PackageMigration.open(zip(package())));
      expect(m.stopped, isNull);
      expect(counts(m), {
        'Vergaderingen': (2, 2),
        'Agendapunten': (4, 4),
        // The real title of the geheim item is a document of its own.
        'Stukken': (7, 7),
        'Bestanden': (7, 6),
        'Moties': (1, 1),
        'Stemmen': (2, 2),
        'Opnames': (1, 1),
      });
      expect(serious(m), [
        'Zoekgeraakt: Geen bestand: Het pakket noemt geen bestand',
      ]);
      expect(m.complete, isFalse);

      String driveOf(String id) => c.driveOf(byId(id).subject)!;
      final open = c.drives.council;
      final council = c.resource(open)!;
      final besloten = council.getLink(OmProp.confidentialDrive)!;
      expect(driveOf('meeting:oud:1'), open);
      expect(driveOf('doc:voorstel'), open);
      expect(driveOf('motie:1'), open);
      expect(driveOf('doc:raming'), besloten);
      // Does not say it is openbaar, so it is not.
      expect(driveOf('meeting:oud:2'), besloten);
      expect(driveOf('doc:klacht'), besloten);
      final geheim = driveOf('doc:bod');
      expect(council.getLinks(OmProp.geheimDrives), contains(geheim));
      expect(c.resource(geheim)!.getLinks(Props.read).toSet(),
          {...c.clerkAgents, c.me.agent});

      // Nothing in the open drive gives away what the geheim item is.
      for (final r in c.all.where((r) => c.driveOf(r.subject) == open)) {
        expect('${r.props}', isNot(contains('Kerkpad')));
        expect('${r.props}', isNot(contains('perceel 12')));
      }
      expect(AgendaItem(byId('item:2')).name, 'Geheim agendapunt');
      final title = Doc(byId('item:2#titel'));
      expect(title.name, 'Grondaankoop Kerkpad');
      expect(title.description, 'Bod op perceel 12');
      expect(driveOf('item:2#titel'), geheim);

      // The files, and who voted.
      final file = Doc(byId('doc:bod')).file!;
      expect(utf8.decode((await c.fileBytes(file))!), 'bod');
      expect(c.driveOf(file), geheim);
      final voter = Member(byId('p:1'));
      expect(voter.role, 'Voormalig raadslid');
      expect(c.rolesOf(voter), isEmpty);
      expect(c.clerkLog.first.name, contains('vergezet'));
      expect(m.rows.first, hasLength(4));
    });

    test('again brings what is new and leaves what the clerk did', () async {
      await migrate(PackageMigration.open(zip(package())));
      final raad = byId('meeting:oud:1').subject;
      await c.updateItem(byId('item:1').subject,
          name: 'Zwembad De Duiker', kind: ItemKind.bespreekpunt);
      await c.setMeetingSecrecy(raad, Secrecy.besloten);
      final before = backend.resources.length;
      final drive = c.driveOf(raad);

      final next = package();
      final json = next['vergaderingen/1.json'] as Map<String, Object?>;
      final item = (json['agenda'] as List).first as Map<String, Object?>;
      // A new version, and one that was found again.
      final docs = item['documents'] as List;
      (docs[0] as Map)['sha256'] = '${sha256.convert(utf8.encode('nieuw'))}';
      next['bestanden/voorstel.pdf'] = 'nieuw';
      (docs[2] as Map)['file'] = 'bestanden/zoek.pdf';
      next['bestanden/zoek.pdf'] = 'terug';
      final m = await migrate(PackageMigration.open(zip(next)));

      expect(serious(m), isEmpty);
      expect(m.complete, isTrue);
      expect(m.files, 2);
      expect(byId('item:1').getString(Props.name), 'Zwembad De Duiker');
      expect(c.driveOf(raad), drive);
      expect(m.problems.map((p) => p.problem),
          contains('Hier gewijzigd door de griffie, zo gelaten'));
      final voorstel = Doc(byId('doc:voorstel'));
      expect(utf8.decode((await c.fileBytes(voorstel.file!))!), 'nieuw');
      expect(
          c.resource(voorstel.file)!.getLink(OmProp.previousFile), isNotNull);
      // Two files and a line in the log.
      expect(backend.resources.length, before + 3);
    });

    test('closes what the source closed since', () async {
      await migrate(PackageMigration.open(zip(package())));
      final next = package();
      final json = next['vergaderingen/1.json'] as Map<String, Object?>;
      final item = (json['agenda'] as List).first as Map<String, Object?>;
      ((item['documents'] as List)[0] as Map)['secrecy'] = 'geheim';
      final m = await migrate(PackageMigration.open(zip(next)));
      final doc = byId('doc:voorstel');
      expect(c.driveOf(doc.subject), c.driveOf(byId('doc:bod').subject));
      expect(m.problems.where((p) => p.problem.contains('te lezen')), isEmpty);
    });

    test('is refused when it is not one, and a damaged file reported',
        () async {
      Object? error(InputStream s) {
        try {
          PackageMigration.open(s);
          return null;
        } on FormatException catch (e) {
          return e.message;
        }
      }

      expect(
          error(InputMemoryStream(Uint8List.fromList([1, 2, 3]))), isNotNull);
      expect(error(zip({'a.txt': 'a'})), contains('migratie.json'));
      expect(error(zip({...package(), 'vergaderingen/3.json': '{'})),
          contains('vergaderingen/3.json'));
      expect(
          error(zip({
            ...package(),
            'vergaderingen/3.json': {'id': 'x'}
          })),
          contains('start_date'));

      final m = await migrate(PackageMigration.open(
          zip({...package(), 'bestanden/voorstel.pdf': 'anders'})));
      expect(serious(m).join(), contains('beschadigd'));
    });

    test('of more than a thousand meetings is there after a restart', () async {
      final before = c.meetings.length;
      final m = await migrate(PackageMigration.open(zip({
        'migratie.json': package()['migratie.json']!,
        for (var i = 0; i < 1100; i++)
          'vergaderingen/$i.json': {
            'id': 'meeting:oud:$i',
            'name': 'Presidium',
            'start_date': '2019-04-01T19:30:00Z',
            'secrecy': 'openbaar',
          },
      })));
      expect(m.complete, isTrue);
      final again = Council(store, c.drives);
      addTearDown(again.dispose);
      await again.load();
      expect(again.meetings, hasLength(before + 1100));
    });

    test('an unknown word for secrecy is geheim', () async {
      final p = package();
      (p['vergaderingen/2.json'] as Map)['secrecy'] = 'embargo';
      await migrate(PackageMigration.open(zip(p)));
      final m = Meeting(byId('meeting:oud:2'));
      expect(c.secrecyOfMeeting(m), Secrecy.geheim);
      // It stays with the clerks when they edit it.
      final drive = c.driveOf(m.subject);
      await c.updateMeeting(m.subject,
          gremium: m.gremium!, name: 'Presidium 1', start: m.startsAt);
      expect(c.driveOf(m.subject), drive);
    });
  });

  group('openbesluitvorming.nl', () {
    final fixture =
        jsonDecode(File('test/fixtures/obv_houten.json').readAsStringSync())
            as Map<String, Object?>;
    const houten = ObvSource(key: 'houten', label: 'Houten', type: 'gemeente');
    final list = fixture.entries
        .firstWhere((e) => e.key.startsWith('/api/search?organization=houten'))
        .value;
    Future<Object?> fetch(String path) async => path.startsWith('/api/search')
        ? list
        : fixture[path] ?? (throw StateError('Not in the recording: $path'));
    final pdf = Uint8List.fromList(utf8.encode('%PDF-1.7'));

    test('comes with the files and the votes', () async {
      final asked = <Uri>[];
      final m = await migrate(ObvMigration(ObvLoader(fetch), houten, (u) async {
        asked.add(u);
        return (bytes: pdf, type: 'application/pdf');
      }));
      expect(serious(m), isEmpty);
      expect(m.complete, isTrue);
      expect(counts(m)['Vergaderingen'], (2, 2));
      expect(counts(m)['Agendapunten'], (28, 28));
      expect(counts(m)['Moties'], (3, 3));
      expect(counts(m)['Stemmen'], (90, 90));
      expect(asked.every((u) => u.host == 'openbesluitvorming.nl'), isTrue);
      // The gremium that was here already.
      expect(c.gremia.where((g) => g.name == 'Gemeenteraad'), hasLength(1));
    });

    test('stops when the source is gone, and says so', () async {
      final m = await migrate(ObvMigration(ObvLoader(fetch), houten,
          (_) async => throw const SocketException('weg')));
      expect(m.stopped, 'De bron geeft geen bestanden meer.');
      expect(m.complete, isFalse);
    });

    test('leaves out the meetings the clerk does not want', () async {
      final before = c.meetings.length;
      final m = await migrate(
          ObvMigration(ObvLoader(fetch), houten,
              (_) async => (bytes: pdf, type: 'application/pdf')),
          review: (m) => m.groups.single.target = null);
      expect(m.total, 0);
      expect(c.meetings, hasLength(before));
    });
  });

  test('the name of a meeting, per supplier', () {
    SourceName of(String title, [String? url]) =>
        SourceName.of({'title': title, 'sourceUrl': url});
    final n = of('Vergadering 2024-12-09 19:30:00',
        'https://x.raadsinformatie.nl/vergadering/1/Commissie+Ruimte+(geannuleerd)++');
    expect((n.name, n.gremium, n.cancelled),
        ('Commissie Ruimte', 'Commissie Ruimte', true));
    expect(of('Vergadering 2011-10-13 19:30:00').gremium, isNull);
    expect(
        of('Vergadering - Presidium Alblasserdam - 2026-10-13T17:30:00Z')
            .gremium,
        'Presidium Alblasserdam');
    expect(
        of('<p>BIJEENKOMST<br />De raad &amp; meer</p>').name, 'BIJEENKOMST');
    expect(of('Gemeenteraad').gremium, 'Gemeenteraad');
    expect(of('Vergadering 2024-12-09', 'https://x/vergadering/1/100%').gremium,
        isNull);
  });
}
