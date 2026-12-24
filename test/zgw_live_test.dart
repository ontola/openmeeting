// The case connection against a real case system, one with test data only: it
// adds a document to the case. Skipped without an address. For Open Zaak on
// this computer:
//
//   flutter test test/zgw_live_test.dart \
//     --dart-define=ZGW=http://localhost:8000/zaken/api/v1/ \
//     --dart-define=ZGW_ID=admin --dart-define=ZGW_SECRET=admin \
//     --dart-define=ZGW_RSIN=002220647 --dart-define=ZGW_ZAAK=Z2027-00123
import 'dart:convert';

import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/rights.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/data/zgw.dart';

const _zaken = String.fromEnvironment('ZGW');
const _number = String.fromEnvironment('ZGW_ZAAK');

void main() {
  test('a document goes to the case and comes back', () async {
    await initializeDateFormatting('nl');
    final backend = InMemoryBackend();
    final store = Store(backend: backend);
    final drives = await seedDemo(store, now: DateTime(2026, 12, 1, 15));
    backend.agent = drives.me;
    final c = Council(store, drives);
    await c.load();
    await c.setRoles(drives.me, {MemberAccess.griffie});
    final client = ZgwClient(
        ZgwConfig.of(
            zaken: _zaken,
            documenten: const String.fromEnvironment('ZGW_DOCUMENTEN'),
            catalogi: const String.fromEnvironment('ZGW_CATALOGI'),
            clientId: const String.fromEnvironment('ZGW_ID'),
            secret: const String.fromEnvironment('ZGW_SECRET'),
            rsin: const String.fromEnvironment('ZGW_RSIN')),
        userId: 'test',
        user: 'OpenMeeting test');
    addTearDown(() {
      client.close();
      c.dispose();
      backend.dispose();
    });

    await client.check();
    final zaak = (await client.find(_number)).first;
    final type = (await client.documentTypes(zaak.type)).first;

    Future<String> agendaItem(String meeting, DateTime at) async {
      final m = await c.createMeeting(
          gremium: c.gremia.first.subject,
          name: meeting,
          start: at,
          concept: true);
      final i = await c.addItem(m, name: 'Koppeling proberen');
      await c.setZaak(i, zaak);
      return i;
    }

    final name = 'Proefstuk ${DateTime.now().toIso8601String()}';
    final a = await agendaItem('Commissie', DateTime(2027, 1, 14, 20));
    final doc = await c.addDoc(a,
        name: name,
        secrecy: Secrecy.besloten,
        file: PickedFile('proef.txt', utf8.encode('een é')));
    Future<ZaakDocument> there() async =>
        (await client.documents(zaak.url)).$1.firstWhere((d) => d.name == name);
    Future<void> send(String item, String doc) async =>
        c.sendToZaak(client, item, c.doc(doc)!,
            there: (await client.documents(zaak.url)).$1, type: type.url);

    await send(a, doc);
    expect((await there()).version, 1);
    expect((await there()).secrecy, Secrecy.besloten);
    expect(utf8.decode(await client.download(await there())), 'een é');

    await c.attachFile(doc, PickedFile('proef.txt', utf8.encode('twee')));
    await c.setDecisions({a: 'Akkoord'});
    await send(a, doc);
    expect((await there()).version, 2);
    expect(utf8.decode(await client.download(await there())), 'twee');
    expect((await there()).note, contains('Besluit: Akkoord'));

    // Another council, without this document, fetches it.
    final b = await agendaItem('Raad', DateTime(2027, 2, 4, 20));
    await c.fetchFromZaak(client, b, [await there()]);
    final fetched = c.docs(b).single;
    expect(utf8.decode((await c.fileBytes(fetched.file!))!), 'twee');
    expect(c.secrecyOfDoc(fetched), Secrecy.besloten);
    await send(b, fetched.subject);
    expect((await there()).note.split('\n'), hasLength(2));
    expect(c.zaakRows(b, [await there()]).map((r) => r.state),
        [ZaakDocState.same]);
  }, skip: _zaken.isEmpty ? 'No case system given' : null);
}
