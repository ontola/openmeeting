// Agenda items that belong to a case: its documents come to the agenda, and
// go back with where they were discussed and what was decided.
import 'dart:convert';

import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/ns.dart';
import 'package:openmeeting/data/open_export.dart';
import 'package:openmeeting/data/rights.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/data/zgw.dart';

import 'support/zgw.dart';

void main() {
  late InMemoryBackend backend;
  late Store store;
  late Council c;
  late FakeZgw zgw;
  late ZgwClient client;
  late String meeting, item;

  setUpAll(() => initializeDateFormatting('nl'));

  setUp(() async {
    backend = InMemoryBackend();
    store = Store(backend: backend);
    final drives = await seedDemo(store, now: DateTime(2026, 12, 1, 15));
    backend.agent = drives.me;
    c = Council(store, drives);
    await c.load();
    await c.setRoles(drives.me, {MemberAccess.griffie});
    zgw = FakeZgw();
    client = ZgwClient(FakeZgw.config, client: zgw.client, user: 'Esther Kok');
    meeting = await c.createMeeting(
        gremium: c.gremia.firstWhere((g) => g.name == 'Gemeenteraad').subject,
        name: 'Gemeenteraad',
        start: DateTime(2027, 1, 14, 20),
        concept: true);
    item = await c.addItem(meeting, name: 'Kwartelplein');
  });

  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  Future<List<ZaakDocument>> there() async =>
      (await client.documents(c.zaakUrl(item)!)).$1;
  Future<Map<String, ZaakDocState>> states() async =>
      {for (final r in c.zaakRows(item, await there())) r.name: r.state};
  Future<void> connect() async =>
      c.setZaak(item, (await client.find('Z2027-00123')).single);
  Doc doc(String name) =>
      c.docs(item, withHeld: true).firstWhere((d) => d.name == name);
  Future<String> text(Doc d) async =>
      utf8.decode((await c.fileBytes(d.file!))!);
  PickedFile file(String name, String text) =>
      PickedFile(name, utf8.encode(text));
  Future<void> send(Doc d, {String type = 'type'}) async =>
      c.sendToZaak(client, item, d, there: await there(), type: type);

  test('the documents of the case come in its order, no more openbaar',
      () async {
    await connect();
    expect(c.zaakNumber(item), 'Z2027-00123');
    zgw.add('Raadsvoorstel Kwartelplein', text: 'voorstel');
    zgw.add('Grondprijzen', level: 'vertrouwelijk');
    zgw.add('Interne nota', level: '');
    zgw.add('Dading', level: 'geheim');
    await c.fetchFromZaak(client, item, await there());

    expect(c.docs(item).map((d) => d.name), [
      'Raadsvoorstel Kwartelplein', 'Grondprijzen', 'Interne nota', 'Dading' //
    ]);
    expect(doc('Raadsvoorstel Kwartelplein').kind, DocKind.voorstel);
    expect(await text(doc('Raadsvoorstel Kwartelplein')), 'voorstel');
    expect([
      for (final d in c.docs(item)) c.secrecyOfDoc(d)
    ], [
      Secrecy.openbaar, Secrecy.besloten, Secrecy.besloten, Secrecy.geheim //
    ]);
    await c.publish(meeting);
    expect(c.isPublic(doc('Grondprijzen').r), isFalse);
    expect(c.isPublic(doc('Raadsvoorstel Kwartelplein').r), isTrue);
  });

  test('fetching for a published agenda can wait as a concept', () async {
    await connect();
    await c.publish(meeting);
    zgw.add('Nagekomen bijlage');
    await c.fetchFromZaak(client, item, await there(), heldBack: true);
    expect(c.docs(item), isEmpty);
    expect(doc('Nagekomen bijlage').heldBack, isTrue);
  });

  test('a document goes back with its meeting, item and decision', () async {
    await connect();
    await c.addDoc(item, name: 'Besluit', file: file('besluit.pdf', 'een'));
    expect(await states(), {'Besluit': ZaakDocState.toSend});
    await send(doc('Besluit'));

    expect(zgw.docs['1']!.single, containsPair('titel', 'Besluit'));
    expect(zgw.docs['1']!.single, containsPair('bronorganisatie', '002220647'));
    expect(zgw.docs['1']!.single, containsPair('auteur', 'Esther Kok'));
    expect(zgw.relations.single['beschrijving'],
        'Behandeld in: Gemeenteraad, 14 januari 2027, agendapunt 1, Kwartelplein.');
    expect(await states(), {'Besluit': ZaakDocState.same});

    await c.setDecisions({item: 'Aangenomen\nmet 12 stemmen'});
    expect(await states(), {'Besluit': ZaakDocState.toDescribe});
    await send(doc('Besluit'));
    expect(
        zgw.relations.single['beschrijving'],
        'Behandeld in: Gemeenteraad, 14 januari 2027, agendapunt 1, '
        'Kwartelplein. Besluit: Aangenomen met 12 stemmen');
    expect(zgw.docs['1'], hasLength(1));
    expect(zgw.relations, hasLength(1));
  });

  test('what others wrote with a document in the case stays', () async {
    await connect();
    zgw.add('Voorstel', note: 'Versie van het college');
    await c.fetchFromZaak(client, item, await there());
    await send(doc('Voorstel'));
    expect('${zgw.relations.single['beschrijving']}'.split('\n'),
        ['Versie van het college', startsWith('Behandeld in: ')]);
  });

  test('of a besloten item the case gets no name or decision', () async {
    await connect();
    await c.addDoc(item, name: 'Nota', file: file('nota.pdf', 'x'));
    await c.setItemSecrecy(item, Secrecy.besloten);
    await c.setDecisions({item: 'Schikken'});
    await send(doc('Nota'));
    expect(zgw.relations.single['beschrijving'],
        'Behandeld in: Gemeenteraad, 14 januari 2027, agendapunt 1.');
    expect(
        zgw.docs['1']!.single['vertrouwelijkheidaanduiding'], 'vertrouwelijk');
  });

  test('geheim and documents without a file stay here', () async {
    await connect();
    await c.addDoc(item,
        name: 'Dading', secrecy: Secrecy.geheim, file: file('d.pdf', 'x'));
    await c.addDoc(item, name: 'Volgt nog');
    expect(await states(),
        {'Dading': ZaakDocState.stays, 'Volgt nog': ZaakDocState.stays});
    final before = zgw.calls.length;
    await expectLater(
        c.sendToZaak(client, item, doc('Dading'), there: [], type: 't'),
        throwsA(isA<ZgwException>()));
    expect(zgw.calls, hasLength(before));
  });

  test('new versions go both ways, and are not overwritten', () async {
    await connect();
    final url = zgw.add('Voorstel', text: 'een');
    await c.fetchFromZaak(client, item, await there());
    await send(doc('Voorstel'));
    expect(await states(), {'Voorstel': ZaakDocState.same});

    // Changed there: it becomes the new version of the same document.
    zgw.edit(url, 'twee');
    expect(await states(), {'Voorstel': ZaakDocState.newerThere});
    final first = doc('Voorstel');
    final was = first.file;
    await c.fetchFromZaak(client, item, await there());
    expect(c.docs(item), hasLength(1));
    expect(doc('Voorstel').subject, first.subject);
    expect(await text(doc('Voorstel')), 'twee');
    expect(c.resource(doc('Voorstel').file)!.getLink(OmProp.previousFile), was);

    // Changed here.
    await c.attachFile(first.subject, file('voorstel.pdf', 'drie'));
    expect(await states(), {'Voorstel': ZaakDocState.toSend});
    await send(doc('Voorstel'));
    expect(zgw.textOf(url), 'drie');
    expect(zgw.docs['1'], hasLength(3));
    expect(zgw.locked, isFalse);
    expect(await states(), {'Voorstel': ZaakDocState.same});

    // Changed on both sides.
    zgw.edit(url, 'vier');
    await c.attachFile(first.subject, file('voorstel.pdf', 'vijf'));
    expect(await states(), {'Voorstel': ZaakDocState.both});
    await expectLater(send(doc('Voorstel')), throwsA(isA<ZgwException>()));
    expect(zgw.textOf(url), 'vier');
  });

  test('a new version that became besloten there closes here', () async {
    await connect();
    await c.publish(meeting);
    final url = zgw.add('Voorstel', text: 'een');
    await c.fetchFromZaak(client, item, await there());
    zgw.docs['1']!.last['vertrouwelijkheidaanduiding'] = 'vertrouwelijk';
    zgw.edit(url, 'twee');
    await c.fetchFromZaak(client, item, await there());
    expect(c.secrecyOfDoc(doc('Voorstel')), Secrecy.besloten);
    expect(c.isPublic(doc('Voorstel').r), isFalse);
  });

  test('sending again after it broke off makes no second document', () async {
    await connect();
    await c.addDoc(item, name: 'Besluit', file: file('besluit.pdf', 'een'));
    zgw.fail = ('POST', 'zaakinformatieobjecten', 503);
    await expectLater(send(doc('Besluit')), throwsA(isA<ZgwException>()));
    expect(await states(), {'Besluit': ZaakDocState.toSend});
    await send(doc('Besluit'));
    expect(zgw.docs, hasLength(1));
    expect(zgw.relations, hasLength(1));

    // An upload that fails leaves no lock behind.
    await c.attachFile(doc('Besluit').subject, file('besluit.pdf', 'twee'));
    zgw.fail = ('PATCH', 'enkelvoudiginformatieobjecten', 500);
    await expectLater(send(doc('Besluit')), throwsA(isA<ZgwException>()));
    expect(zgw.locked, isFalse);
  });

  test('a document this app may not read is counted, not an error', () async {
    await connect();
    zgw.add('Een');
    zgw.fail = ('GET', 'enkelvoudiginformatieobjecten/1', 403);
    final (docs, hidden) = await client.documents(c.zaakUrl(item)!);
    expect((docs.length, hidden), (0, 1));
  });

  test('an item taken over by the council keeps its case', () async {
    await connect();
    await c.publish(meeting);
    final council = await c.createMeeting(
        gremium: c.gremia.firstWhere((g) => g.name == 'Gemeenteraad').subject,
        name: 'Raad',
        start: DateTime(2027, 2, 4, 20),
        concept: true);
    await c.copyItems([item], council);
    expect(c.zaakNumber(c.agenda(council).single.subject), 'Z2027-00123');
  });

  test('the case is not in what everyone may have', () async {
    await connect();
    await c.addDoc(item, name: 'Besluit', file: file('besluit.pdf', 'een'));
    await send(doc('Besluit'));
    await c.publish(meeting);
    final json = utf8.decode(OpenExport(c).json());
    expect(json, contains('Kwartelplein'));
    expect(json, isNot(contains('zgw.test')));
    expect(json, isNot(contains('Z2027')));
  });

  group('the connection', () {
    test('a token is a JWT signed with the secret', () {
      final token = ZgwClient(FakeZgw.config,
              userId: 'did:ad:agent:x', user: 'Esther Kok')
          .token(now: DateTime.fromMillisecondsSinceEpoch(1800000030000));
      final [head, body, sign] = token.split('.');
      Object? read(String s) =>
          jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(s))));
      expect(read(head), {'typ': 'JWT', 'alg': 'HS256'});
      expect(read(body), {
        'iss': 'openmeeting',
        'iat': 1800000000,
        'client_id': 'openmeeting',
        'user_id': 'did:ad:agent:x',
        'user_representation': 'Esther Kok',
      });
      expect(
          base64Url.decode(base64Url.normalize(sign)),
          Hmac(sha256, utf8.encode('geheim'))
              .convert(utf8.encode('$head.$body'))
              .bytes);
    });

    test('the token never goes to another address', () async {
      var asked = 0;
      final client = ZgwClient(FakeZgw.config, client: MockClient((r) async {
        asked++;
        return http.Response(
            jsonEncode({
              'count': 1,
              'next': 'https://elders.test/zaken/api/v1/zaken?page=2',
              'results': <Object>[],
            }),
            200);
      }));
      await expectLater(
          client.find('1'),
          throwsA(isA<ZgwException>()
              .having((e) => e.message, 'message', contains('elders.test'))));
      expect(asked, 1);
      await expectLater(client.zaak('https://zgw.test/elders/1'),
          throwsA(isA<ZgwException>()));
      expect(asked, 1);
    });

    test('says what is wrong with an address, a key or a number', () async {
      ZgwConfig of(String zaken, {String rsin = '002220647'}) =>
          ZgwConfig.of(zaken: zaken, clientId: 'a', secret: 'b', rsin: rsin);
      expect(() => of('http://zgw.test/zaken/api/v1'),
          throwsA(isA<ZgwException>()));
      expect(() => of('zgw.test'), throwsA(isA<ZgwException>()));
      expect(() => of('https://zgw.test/zrc/api/v1'),
          throwsA(isA<ZgwException>()));
      expect(() => of('https://zgw.test/zaken/api/v1', rsin: '12'),
          throwsA(isA<ZgwException>()));
      final config = of('https://zgw.test/zaken/api/v1');
      expect('${config.documenten}', FakeZgw.documenten);
      expect(
          '${ZgwConfig.fromJson(config.toJson()).catalogi}', FakeZgw.catalogi);
      zgw.fail = ('GET', 'zaken', 403);
      await expectLater(client.check(),
          throwsA(isA<ZgwException>().having((e) => e.status, 'status', 403)));
      await client.check();
    });

    test('only document kinds that are valid now', () async {
      final types = await client.documentTypes('${zgw.zaak['zaaktype']}');
      expect(types.map((t) => t.name), ['Bijlage', 'Raadsvoorstel']);
    });
  });
}
