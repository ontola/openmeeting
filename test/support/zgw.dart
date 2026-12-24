// A case system that answers the ZGW calls the app makes, in memory. It
// refuses what a real one refuses (tried against Open Zaak, see
// zgw_live_test.dart).
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openmeeting/data/zgw.dart';

class FakeZgw {
  static const zaken = 'https://zgw.test/zaken/api/v1/';
  static const documenten = 'https://zgw.test/documenten/api/v1/';
  static const catalogi = 'https://zgw.test/catalogi/api/v1/';

  static final config = ZgwConfig.of(
      zaken: zaken,
      clientId: 'openmeeting',
      secret: 'geheim',
      rsin: '002220647');

  late final http.Client client = MockClient(_answer);

  /// Every request: its method and path.
  final calls = <String>[];

  /// Documents by id, each with its versions, the last one now.
  final docs = <String, List<Map<String, Object?>>>{};
  final files = <String, List<int>>{};
  final relations = <Map<String, Object?>>[];
  final _locks = <String, String>{};

  /// A method and part of a path to answer once with a status.
  (String, String, int)? fail;

  final zaak = <String, Object?>{
    'url': '${zaken}zaken/1',
    'identificatie': 'Z2027-00123',
    'omschrijving': 'Herinrichting Kwartelplein',
    'zaaktype': '${catalogi}zaaktypen/1',
  };

  /// Adds a document to the case and returns its URL.
  String add(String title,
      {String filename = '',
      String level = 'openbaar',
      String text = 'tekst',
      String note = ''}) {
    final url = _version('${docs.length + 1}', {
      'titel': title,
      'bestandsnaam': filename.isEmpty ? '$title.pdf' : filename,
      'formaat': 'application/pdf',
      'vertrouwelijkheidaanduiding': level,
      'inhoud': base64Encode(utf8.encode(text)),
    })['url'];
    _relate({'informatieobject': url, 'titel': title, 'beschrijving': note});
    return '$url';
  }

  /// A new version in the case system itself.
  void edit(String url, String text) => _version(
      url.split('/').last, {'inhoud': base64Encode(utf8.encode(text))});

  String textOf(String url) => utf8.decode(files[url]!);

  Map<String, Object?> _version(String id, Map<String, Object?> change) {
    final url = '${documenten}enkelvoudiginformatieobjecten/$id';
    final list = docs[id] ??= [];
    final body = {...change}..remove('lock');
    final content = base64Decode('${body.remove('inhoud')}');
    files[url] = content;
    list.add({
      if (list.isNotEmpty) ...list.last,
      ...body,
      'url': url,
      'versie': list.length + 1,
      'bestandsomvang': content.length,
      'inhoud': '$url/download?versie=${list.length + 1}',
    });
    return list.last;
  }

  Map<String, Object?> _relate(Map<String, Object?> body) {
    final n = relations.length + 1;
    relations.add({
      ...body,
      'zaak': zaak['url'],
      'url': '${zaken}zaakinformatieobjecten/$n',
      'registratiedatum': '2026-11-01T10:00:${'$n'.padLeft(2, '0')}Z',
    });
    return relations.last;
  }

  Future<http.Response> _answer(http.Request r) async {
    calls.add('${r.method} ${r.url.path}');
    http.Response json(Object? body, [int status = 200]) =>
        http.Response.bytes(utf8.encode(jsonEncode(body)), status);
    if (!r.headers['Authorization']!.startsWith('Bearer ')) {
      return json({}, 403);
    }
    if (fail case (final m, final p, final s)
        when m == r.method && r.url.path.contains(p)) {
      fail = null;
      return json({'detail': 'nu even niet'}, s);
    }
    final body = r.body.isEmpty
        ? const <String, Object?>{}
        : jsonDecode(r.body) as Map<String, Object?>;
    final path = r.url.path.split('/api/v1/').last.split('/');
    switch ((r.method, path)) {
      case ('GET', ['zaken']):
        final n = r.url.queryParameters['identificatie'];
        final hits = [if (n == null || n == zaak['identificatie']) zaak];
        return json({'count': hits.length, 'next': null, 'results': hits});
      case ('GET', ['zaken', _]):
        return json(zaak);
      case ('GET', ['zaaktypen']):
        return json({'count': 0, 'next': null, 'results': []});
      case ('GET', ['zaaktypen', _]):
        return json({
          'informatieobjecttypen': [
            for (final i in [1, 2, 3]) '${catalogi}informatieobjecttypen/$i'
          ]
        });
      case ('GET', ['informatieobjecttypen', final id]):
        return json({
          'url': '${catalogi}informatieobjecttypen/$id',
          'omschrijving': [
            'Raadsvoorstel',
            'Bijlage',
            'Oud'
          ][int.parse(id) - 1],
          'eindeGeldigheid': id == '3' ? '2020-01-01' : null,
        });
      case ('GET', ['zaakinformatieobjecten']):
        return json(relations);
      case ('POST', ['zaakinformatieobjecten']):
        return json(_relate(body), 201);
      case ('PATCH', ['zaakinformatieobjecten', final id]):
        return json(relations[int.parse(id) - 1]..addAll(body));
      case ('GET', ['enkelvoudiginformatieobjecten']):
        return json({'count': 0, 'next': null, 'results': []});
      case ('POST', ['enkelvoudiginformatieobjecten']):
        for (final k in [
          'bronorganisatie', 'creatiedatum', 'titel', 'auteur', 'taal', //
          'informatieobjecttype'
        ]) {
          if ('${body[k] ?? ''}'.isEmpty) {
            return json({
              'invalidParams': [
                {'name': k, 'reason': 'Dit veld is vereist.'}
              ]
            }, 400);
          }
        }
        return json(_version('${docs.length + 1}', body), 201);
      case ('GET', ['enkelvoudiginformatieobjecten', final id]):
        return json(docs[id]!.last);
      case ('GET', ['enkelvoudiginformatieobjecten', _, 'download']):
        return http.Response.bytes(
            files['${r.url}'.split('/download').first]!, 200);
      case ('POST', ['enkelvoudiginformatieobjecten', final id, 'lock']):
        if (_locks.containsKey(id)) {
          return json({'detail': 'al vergrendeld'}, 400);
        }
        return json({'lock': _locks[id] = 'slot-$id'});
      case ('POST', ['enkelvoudiginformatieobjecten', final id, 'unlock']):
        _locks.remove(id);
        return http.Response('', 204);
      case ('PATCH', ['enkelvoudiginformatieobjecten', final id]):
        if (body['lock'] == null || body['lock'] != _locks[id]) {
          return json({'detail': 'geen slot'}, 400);
        }
        return json(_version(id, body));
    }
    return json({'detail': 'onbekend: ${r.method} ${r.url}'}, 404);
  }

  bool get locked => _locks.isNotEmpty;
}
