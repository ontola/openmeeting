import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/archive_export.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/seed.dart';

void main() {
  late InMemoryBackend backend;
  late Council c;
  late String meeting, doc, secret;
  final pdf = File('test/fixtures/versie1.pdf').readAsBytesSync();

  setUp(() async {
    backend = InMemoryBackend();
    final store = Store(backend: backend);
    c = Council(store, await seedDemo(store, now: DateTime(2026, 10, 30, 15)));
    await c.load();
    meeting = await c.createMeeting(
        gremium: c.gremia.firstWhere((g) => g.kind == GremiumKind.raad).subject,
        name: 'Raad & begroting',
        start: DateTime(2019, 3, 7, 19, 30));
    final item = await c.addItem(meeting, name: 'Zwembad');
    doc = await c.addDoc(item,
        name: 'Voorstel <zwembad>', file: PickedFile('Voorstel 1.PDF', pdf));
    await c.addDoc(item, name: 'Zonder bestand');
    secret = await c.addDoc(item, name: 'Taxatie');
    await c.setDocSecrecy(secret, Secrecy.besloten);
    await c.setMeetingEnded(meeting, true, at: DateTime(2019, 3, 7, 22));
  });

  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  test('a meeting with its files, their metadata and how they belong together',
      () async {
    expect(ArchiveExport.years(c)[2019], 1);
    final export = ArchiveExport(c, now: DateTime(2026, 12, 22));
    final bytes = await export.year(2019);
    if (Platform.environment['ARCHIVE_OUT'] case final out?) {
      File(out).writeAsBytesSync(bytes);
    }
    final zip = ZipDecoder().decodeBytes(bytes);
    String read(String name) => utf8.decode(zip.findFile(name)!.content);
    const at = '2019-03-07-raad-begroting';
    expect(zip.findFile('$at/voorstel-zwembad/voorstel-1.pdf')!.content, pdf);

    final file = read('$at/voorstel-zwembad/voorstel-1.pdf.mdto.xml');
    expect(file, contains('<omvang>${pdf.length}</omvang>'));
    expect(file, contains('${sha256.convert(pdf)}'));
    final object = read('$at/voorstel-zwembad/voorstel-zwembad.mdto.xml');
    expect(object, contains('<naam>Voorstel &lt;zwembad&gt;</naam>'));
    expect(object, contains('Agendapunt 1: Zwembad'));
    expect(object, contains(meeting));
    expect(read('$at/$at.mdto.xml'), contains(doc));

    final data = jsonDecode(read('$at/vergadering/vergadering.json')) as Map;
    expect(((data['agenda'] as List).single['documents'] as List).first['id'],
        doc);

    expect(export.missing, ['$at: Zonder bestand']);
    expect(read('ontbreekt.txt'), contains('Zonder bestand'));
    // Nothing besloten, not even its name.
    for (final f in zip.files) {
      expect(f.name, isNot(contains('taxatie')));
      if (f.name.endsWith('.pdf')) continue;
      expect(utf8.decode(f.content), isNot(contains('Taxatie')),
          reason: f.name);
    }
  });
}
