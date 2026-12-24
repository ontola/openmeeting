import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'models.dart';

/// Where the case system (zaaksysteem) of a council is, and the application
/// it knows this app as. The addresses are the roots of the ZGW APIs of VNG,
/// such as `https://zaken.voorbeeld.nl/zaken/api/v1/`.
class ZgwConfig {
  const ZgwConfig({
    required this.zaken,
    required this.documenten,
    required this.catalogi,
    required this.clientId,
    required this.secret,
    required this.rsin,
  });

  /// The addresses as typed. An empty [documenten] or [catalogi] is taken to
  /// be next to [zaken], as most systems have it.
  factory ZgwConfig.of({
    required String zaken,
    String documenten = '',
    String catalogi = '',
    required String clientId,
    required String secret,
    required String rsin,
  }) {
    final root = _root(zaken, 'Zaken API');
    Uri other(String typed, String name) {
      if (typed.trim().isNotEmpty) {
        return _root(typed, '${name[0].toUpperCase()}${name.substring(1)} API');
      }
      if (!'$root'.contains('zaken')) {
        throw ZgwException('Vul ook het adres van de $name-API in.');
      }
      return Uri.parse('$root'.replaceAll('zaken', name));
    }

    if (!RegExp(r'^\d{9}$').hasMatch(rsin.trim())) {
      throw const ZgwException('Een RSIN heeft negen cijfers.');
    }
    return ZgwConfig(
      zaken: root,
      documenten: other(documenten, 'documenten'),
      catalogi: other(catalogi, 'catalogi'),
      clientId: clientId.trim(),
      secret: secret.trim(),
      rsin: rsin.trim(),
    );
  }

  final Uri zaken;
  final Uri documenten;
  final Uri catalogi;
  final String clientId;

  /// Signs every request, and is never sent itself.
  final String secret;

  /// The number of the municipality, on every document it adds.
  final String rsin;

  static Uri _root(String typed, String name) {
    final uri = Uri.tryParse(typed.trim());
    if (uri == null || uri.host.isEmpty) {
      throw ZgwException('Het adres van de $name klopt niet.');
    }
    final local = uri.host == 'localhost' || uri.host == '127.0.0.1';
    if (uri.scheme != 'https' && !(local && uri.scheme == 'http')) {
      throw ZgwException('Het adres van de $name moet met https:// beginnen.');
    }
    return uri.path.endsWith('/') ? uri : uri.replace(path: '${uri.path}/');
  }

  Map<String, String> toJson() => {
        'zaken': '$zaken',
        'documenten': '$documenten',
        'catalogi': '$catalogi',
        'clientId': clientId,
        'secret': secret,
        'rsin': rsin,
      };

  static ZgwConfig fromJson(Map<String, Object?> json) => ZgwConfig(
        zaken: Uri.parse('${json['zaken']}'),
        documenten: Uri.parse('${json['documenten']}'),
        catalogi: Uri.parse('${json['catalogi']}'),
        clientId: '${json['clientId']}',
        secret: '${json['secret']}',
        rsin: '${json['rsin']}',
      );
}

/// What went wrong, in words for the clerk.
class ZgwException implements Exception {
  const ZgwException(this.message, {this.status});
  final String message;
  final int? status;
  @override
  String toString() => message;
}

/// A case (zaak).
class Zaak {
  const Zaak(
      {required this.url,
      required this.number,
      required this.name,
      required this.type});
  final String url;

  /// Its `identificatie`, the number people know it by.
  final String number;
  final String name;

  /// The URL of its zaaktype.
  final String type;
}

/// A document in a case: an enkelvoudig informatieobject with its relation
/// to the case.
class ZaakDocument {
  const ZaakDocument({
    required this.url,
    required this.relation,
    required this.name,
    required this.filename,
    required this.mimetype,
    required this.size,
    required this.version,
    required this.secrecy,
    required this.content,
    required this.note,
    this.registered,
  });

  factory ZaakDocument.fromJson(
      Map<String, Object?> relation, Map<String, Object?> json) {
    final filename = '${json['bestandsnaam'] ?? ''}'.trim();
    final title = '${json['titel'] ?? ''}'.trim();
    return ZaakDocument(
      url: '${json['url']}',
      relation: '${relation['url']}',
      name: title.isEmpty ? filename : title,
      filename: filename,
      mimetype: '${json['formaat'] ?? ''}'.trim(),
      size: (json['bestandsomvang'] as num?)?.toInt() ?? 0,
      version: (json['versie'] as num?)?.toInt() ?? 1,
      secrecy: secrecyFrom('${json['vertrouwelijkheidaanduiding'] ?? ''}'),
      content: '${json['inhoud'] ?? ''}',
      note: '${relation['beschrijving'] ?? ''}',
      registered: DateTime.tryParse('${relation['registratiedatum'] ?? ''}'),
    );
  }

  final String url;

  /// The URL of the zaakinformatieobject.
  final String relation;
  final String name;
  final String filename;
  final String mimetype;
  final int size;
  final int version;
  final Secrecy secrecy;

  /// Where the file is downloaded from.
  final String content;

  /// The description of the document in this case.
  final String note;
  final DateTime? registered;

  /// `openbaar` is the only level everyone may read. What the case system
  /// says nothing about is besloten until the clerk says otherwise.
  static Secrecy secrecyFrom(String level) => switch (level) {
        'openbaar' => Secrecy.openbaar,
        'confidentieel' || 'geheim' || 'zeer_geheim' => Secrecy.geheim,
        _ => Secrecy.besloten,
      };

  static String levelOf(Secrecy secrecy) => switch (secrecy) {
        Secrecy.openbaar => 'openbaar',
        Secrecy.besloten => 'vertrouwelijk',
        Secrecy.geheim => 'geheim',
      };
}

/// A kind of document a case may have (informatieobjecttype).
class ZaakDocumentType {
  const ZaakDocumentType(this.url, this.name);
  final String url;
  final String name;
}

/// Talks to a case system over the ZGW APIs of VNG: Zaken 1.x, Documenten
/// 1.x and Catalogi 1.x. Only what all their versions have is used.
class ZgwClient {
  ZgwClient(this.config,
      {http.Client? client, this.userId = '', this.user = ''})
      : _http = client ?? http.Client();
  final ZgwConfig config;
  final http.Client _http;

  /// Who does this, for the audit trail of the case system.
  final String userId;
  final String user;

  static const _wait = Duration(seconds: 30);
  static const _transferWait = Duration(minutes: 5);

  void close() => _http.close();

  /// Whether the three APIs take the client id and secret.
  Future<void> check() async {
    await _get(config.zaken.resolve('zaken'));
    await _get(config.documenten.resolve('enkelvoudiginformatieobjecten'));
    await _get(config.catalogi.resolve('zaaktypen'));
  }

  /// The cases numbered [number]: more than one when several organizations
  /// use the same number.
  Future<List<Zaak>> find(String number) async => [
        for (final z in await _list(config.zaken
            .resolve('zaken')
            .replace(queryParameters: {'identificatie': number.trim()})))
          _zaak(z)
      ];

  Future<Zaak> zaak(String url) async => _zaak(await _get(Uri.parse(url)));

  static Zaak _zaak(Map<String, Object?> json) => Zaak(
        url: '${json['url']}',
        number: '${json['identificatie']}',
        name: '${json['omschrijving'] ?? ''}'.trim(),
        type: '${json['zaaktype']}',
      );

  /// The documents of [zaak] in the order they were added, and how many this
  /// app may not read.
  Future<(List<ZaakDocument>, int)> documents(String zaak) async {
    final relations = await _list(config.zaken
        .resolve('zaakinformatieobjecten')
        .replace(queryParameters: {'zaak': zaak}));
    var hidden = 0;
    final out = await _each(relations, (r) async {
      try {
        return ZaakDocument.fromJson(
            r, await _get(Uri.parse('${r['informatieobject']}')));
      } on ZgwException catch (e) {
        if (e.status != 403 && e.status != 404) rethrow;
        hidden++;
        return null;
      }
    });
    final never = DateTime.utc(9999);
    return (
      out.nonNulls.toList()
        ..sort(
            (a, b) => (a.registered ?? never).compareTo(b.registered ?? never)),
      hidden
    );
  }

  /// The document at [url] as it is now, outside a case.
  Future<ZaakDocument> document(String url) async =>
      ZaakDocument.fromJson(const {}, await _get(Uri.parse(url)));

  Future<Uint8List> download(ZaakDocument doc) async {
    if (doc.content.isEmpty) {
      throw ZgwException('${doc.name} heeft geen bestand.');
    }
    final r = await _send('GET', Uri.parse(doc.content), wait: _transferWait);
    return r.bodyBytes;
  }

  /// The kinds of document a case of [zaaktype] can have now.
  Future<List<ZaakDocumentType>> documentTypes(String zaaktype) async {
    final type = await _get(Uri.parse(zaaktype));
    final today = _day(DateTime.now());
    final found = await _each(
        [for (final u in type['informatieobjecttypen'] as List? ?? []) '$u'],
        (u) => _get(Uri.parse(u)));
    return [
      for (final t in found)
        if ('${t['eindeGeldigheid'] ?? '9999'}'.compareTo(today) > 0)
          ZaakDocumentType('${t['url']}', '${t['omschrijving']}')
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  /// Adds [file] to the case system as a new document, not in a case yet.
  Future<ZaakDocument> create(PickedFile file,
      {required String name,
      required String type,
      required Secrecy secrecy,
      DateTime? created}) async {
    final json = await _post(
        config.documenten.resolve('enkelvoudiginformatieobjecten'),
        {
          'bronorganisatie': config.rsin,
          'creatiedatum': _day(created ?? DateTime.now()),
          'titel': _cut(name, 200),
          'auteur': _cut(user.isEmpty ? 'Griffie' : user, 200),
          'taal': 'dut',
          'informatieobjecttype': type,
          'vertrouwelijkheidaanduiding': ZaakDocument.levelOf(secrecy),
          ..._file(file),
        },
        wait: _transferWait);
    return ZaakDocument.fromJson(const {}, json);
  }

  /// Makes [file] the new version of the document at [url]. Whoever is
  /// working on it there keeps it: then this fails.
  Future<ZaakDocument> update(String url, PickedFile file) async {
    final at = Uri.parse(url);
    final lock = '${(await _post(_under(at, 'lock'), const {}))['lock']}';
    try {
      final r = await _send('PATCH', at,
          body: {..._file(file), 'lock': lock}, wait: _transferWait);
      return ZaakDocument.fromJson(const {}, _map(r));
    } finally {
      await _send('POST', _under(at, 'unlock'), body: {'lock': lock});
    }
  }

  /// Puts the document at [document] in the case at [zaak], and returns the
  /// URL of the relation.
  Future<String> link(String zaak, String document,
          {required String name, String note = ''}) async =>
      '${(await _post(config.zaken.resolve('zaakinformatieobjecten'), {
            'zaak': zaak,
            'informatieobject': document,
            'titel': _cut(name, 200),
            'beschrijving': note,
          }))['url']}';

  /// Changes the description of a document in a case.
  Future<void> describe(String relation, String note) =>
      _send('PATCH', Uri.parse(relation), body: {'beschrijving': note});

  static Map<String, Object?> _file(PickedFile file) => {
        'bestandsnaam': _cut(file.name, 255),
        'formaat': file.mimetype,
        'bestandsomvang': file.bytes.length,
        'inhoud': base64Encode(file.bytes),
      };

  static Uri _under(Uri at, String action) =>
      at.replace(path: '${at.path.replaceFirst(RegExp(r'/$'), '')}/$action');

  static String _cut(String s, int max) =>
      s.length <= max ? s : s.substring(0, max);

  static String _day(DateTime t) => t.toIso8601String().substring(0, 10);

  /// [run] for each of [items], a few at a time, in their order.
  static Future<List<R>> _each<T, R>(
      List<T> items, Future<R> Function(T) run) async {
    final out = <R>[];
    for (var i = 0; i < items.length; i += 6) {
      out.addAll(await Future.wait(items.skip(i).take(6).map(run)));
    }
    return out;
  }

  Future<Map<String, Object?>> _get(Uri at) async =>
      _map(await _send('GET', at));

  Future<Map<String, Object?>> _post(Uri at, Map<String, Object?> body,
          {Duration wait = _wait}) async =>
      _map(await _send('POST', at, body: body, wait: wait));

  /// Everything at [at]: the bare list some resources answer with, or all
  /// pages of the others.
  Future<List<Map<String, Object?>>> _list(Uri at) async {
    final out = <Map<String, Object?>>[];
    Uri? next = at;
    for (var page = 0; next != null && page < 50; page++) {
      final json = _json(await _send('GET', next));
      final items = json is Map ? json['results'] : json;
      if (items is! List) throw _strange;
      out.addAll(items.cast<Map<String, Object?>>());
      final after = json is Map ? json['next'] : null;
      next = after is String ? Uri.parse(after) : null;
    }
    return out;
  }

  static const _strange =
      ZgwException('Het zaaksysteem gaf een antwoord dat niet te lezen is.');

  static Object? _json(http.Response r) {
    try {
      return jsonDecode(utf8.decode(r.bodyBytes));
    } on FormatException {
      throw _strange;
    }
  }

  static Map<String, Object?> _map(http.Response r) => switch (_json(r)) {
        final Map<String, Object?> json => json,
        _ => throw _strange,
      };

  /// Whether [at] is in one of the three APIs. Answers hold URLs that are
  /// followed, and the token must not go anywhere else.
  bool _ours(Uri at) => [config.zaken, config.documenten, config.catalogi]
      .any((root) => at.origin == root.origin && at.path.startsWith(root.path));

  Future<http.Response> _send(String method, Uri at,
      {Map<String, Object?>? body, Duration wait = _wait}) async {
    if (!at.isAbsolute || !at.scheme.startsWith('http') || !_ours(at)) {
      throw ZgwException(
          'Het zaaksysteem verwijst naar een ander adres (${at.host}). '
          'Controleer de adressen bij de instellingen.');
    }
    final request = http.Request(method, at)
      ..followRedirects = false
      ..headers.addAll({
        'Authorization': 'Bearer ${token()}',
        'Accept-Crs': 'EPSG:4326',
        'Content-Crs': 'EPSG:4326',
      });
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.bodyBytes = utf8.encode(jsonEncode(body));
    }
    final http.Response r;
    try {
      r = await http.Response.fromStream(
              await _http.send(request).timeout(wait))
          .timeout(wait);
    } on TimeoutException {
      throw const ZgwException('Het zaaksysteem antwoordt niet.');
    } on SocketException {
      throw ZgwException('Het zaaksysteem op ${at.host} is niet te bereiken.');
    } on http.ClientException {
      throw ZgwException('Het zaaksysteem op ${at.host} is niet te bereiken.');
    }
    if (r.statusCode >= 200 && r.statusCode < 300) return r;
    throw _problem(r);
  }

  /// What the case system says is wrong: its own words where it has them.
  static ZgwException _problem(http.Response r) {
    final said = <String>[];
    try {
      final json = jsonDecode(utf8.decode(r.bodyBytes));
      if (json is Map) {
        for (final p in json['invalidParams'] as List? ?? const []) {
          if (p is Map) said.add('${p['name']}: ${p['reason']}');
        }
        if (said.isEmpty && json['detail'] != null) {
          said.add('${json['detail']}');
        }
      }
    } on FormatException {
      // A page of a proxy: its status has to do.
    }
    final what = switch (r.statusCode) {
      401 || 403 => 'Het zaaksysteem geeft geen toegang',
      404 => 'Dit staat niet (meer) in het zaaksysteem',
      413 => 'Het bestand is te groot voor het zaaksysteem',
      >= 500 => 'Het zaaksysteem heeft een storing',
      _ => 'Het zaaksysteem weigert dit',
    };
    return ZgwException(
        said.isEmpty ? '$what (${r.statusCode}).' : '$what: ${said.join('; ')}',
        status: r.statusCode);
  }

  /// A JWT signed with the secret, as the ZGW standard asks. Made for each
  /// request, half a minute back for a clock that runs behind.
  String token({DateTime? now}) {
    String part(Object json) =>
        base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
    final at = (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000 - 30;
    final body = '${part({'typ': 'JWT', 'alg': 'HS256'})}.${part({
          'iss': config.clientId,
          'iat': at,
          'client_id': config.clientId,
          'user_id': userId,
          'user_representation': user,
        })}';
    final sign = Hmac(sha256, utf8.encode(config.secret))
        .convert(utf8.encode(body))
        .bytes;
    return '$body.${base64Url.encode(sign).replaceAll('=', '')}';
  }
}
