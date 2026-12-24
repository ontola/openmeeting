import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

import 'models.dart';
import 'obv.dart';

/// Where a [Migration] gets a council's history from: the public site
/// ([ObvMigration]) or a package a supplier delivered ([PackageMigration]).
/// Either gives meetings in the entity shape of openbesluitvorming.nl; see
/// docs/MIGRATIE.md.
abstract interface class MigrationSource {
  /// Such as "Nunspeet, van openbesluitvorming.nl".
  String get label;

  /// The secrecy of what does not say.
  Secrecy get unmarked;

  /// The ids of the meetings, oldest first, from [from] on.
  Future<List<String>> meetings({DateTime? from});

  /// A meeting with its agenda, documents, motions and recordings.
  Future<Map<String, Object?>> meeting(String id);

  /// The file of a document or motion; throws [NoFile] when the source has
  /// none.
  Future<PickedFile> file(Map<String, Object?> doc);
}

/// Why a document came without its file.
class NoFile implements Exception {
  const NoFile(this.reason);
  final String reason;
  @override
  String toString() => reason;
}

/// Bytes from the web, with the media type the server gave.
typedef FetchBytes = Future<({Uint8List bytes, String type})> Function(Uri url);

/// What to call a meeting. Suppliers give the name of the gremium in
/// different places, and some only a date.
class SourceName {
  const SourceName(this.name, {this.gremium, this.cancelled = false});
  final String name;
  final String? gremium;
  final bool cancelled;

  Map<String, Object?> get status =>
      cancelled ? const {'status': 'geannuleerd'} : const {};

  static final _cancelled =
      RegExp(r'\s*\(?\bgeannuleerd\b\)?', caseSensitive: false);

  static SourceName of(Map<String, Object?> json) {
    var title = _plain('${json['name'] ?? json['title'] ?? ''}');
    String? gremium;
    if (json['committee'] case {'name': final String n}
        when n.trim().isNotEmpty) {
      gremium = _plain(n);
    } else if (RegExp(r'^Vergadering\s+\d{4}-\d\d-\d\d').hasMatch(title)) {
      // NotuBiz: the name is only in the address of the page.
      title = _fromUrl('${json['sourceUrl'] ?? json['source_url'] ?? ''}');
    } else if (RegExp(r'^Vergadering - (.+?) - \d{4}-\d\d-\d\d')
            .firstMatch(title)
        case final m?) {
      // GemeenteOplossingen.
      title = m[1]!;
    }
    final cancelled = _cancelled.hasMatch(title);
    title = title.replaceAll(_cancelled, '').trim();
    if (title.length > 120) title = '${title.substring(0, 119).trimRight()}…';
    if (gremium == null && title.isNotEmpty) gremium = title;
    return SourceName(title.isEmpty ? gremium ?? 'Vergadering' : title,
        gremium: gremium, cancelled: cancelled);
  }

  static String _fromUrl(String url) {
    final m = RegExp(r'/vergadering/\d+/([^/?#]+)').firstMatch(url);
    if (m == null) return '';
    try {
      return _plain(Uri.decodeQueryComponent(m[1]!));
    } on ArgumentError {
      return '';
    }
  }

  static String _plain(String s) => s
      .split(RegExp(r'<br\s*/?>|</p>'))
      .map((l) => l.replaceAll(RegExp(r'<[^>]*>'), ' '))
      .map((l) => l.replaceAll('&nbsp;', ' ').replaceAll('&amp;', '&'))
      .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
      .firstWhere((l) => l.isNotEmpty, orElse: () => '');
}

/// Everything openbesluitvorming.nl has of one organization: public only, the
/// same for NotuBiz, iBabs, GemeenteOplossingen and Parlaeus.
class ObvMigration implements MigrationSource {
  ObvMigration(this.loader, this.source, this.fetchBytes);
  final ObvLoader loader;
  final ObvSource source;
  final FetchBytes fetchBytes;

  @override
  String get label => '${source.label}, van openbesluitvorming.nl';

  @override
  Secrecy get unmarked => Secrecy.openbaar;

  @override
  Future<List<String>> meetings({DateTime? from}) async => {
        await for (final page in loader.pages(source,
            from: from?.toIso8601String().substring(0, 10)))
          for (final m in page) '${m['entityId']}'
      }.toList();

  @override
  Future<Map<String, Object?>> meeting(String id) async =>
      await loader.fetch('/api/entities/${Uri.encodeComponent(id)}')
          as Map<String, Object?>;

  @override
  Future<PickedFile> file(Map<String, Object?> doc) async {
    final stored = doc['downloadUrl'] ??
        (doc['attachment_id'] == null
            ? null
            : '/api/entities/'
                '${Uri.encodeComponent('${doc['attachment_id']}')}/pdf');
    // Its own copy first. The supplier's address stops with the contract, and
    // is the only one for what is not a PDF.
    final urls = [
      if (stored is String) Uri.parse('${ObvLoader.site}$stored'),
      if (doc['original_url'] case final String u)
        if (Uri.tryParse(u) case final uri? when uri.isScheme('https')) uri,
    ];
    if (urls.isEmpty || doc['content_type'] == 'directory') {
      throw const NoFile('De bron heeft geen bestand');
    }
    Object? failed;
    for (final url in urls) {
      try {
        final (:bytes, :type) = await fetchBytes(url);
        final name = _filename(doc, type);
        if (bytes.isEmpty) throw const NoFile('Het bestand is leeg');
        // An error page instead of the file.
        if (type.contains('html') || type.contains('json')) {
          throw const NoFile('De bron gaf een webpagina in plaats van het '
              'bestand');
        }
        return PickedFile(name, bytes);
      } catch (e) {
        failed ??= e;
      }
    }
    throw failed!;
  }

  static String _filename(Map<String, Object?> doc, String type) {
    final given = '${doc['file_name'] ?? ''}'.trim();
    final name = given.isNotEmpty ? given : '${doc['name'] ?? 'Document'}';
    final known = mimetypeOf(name) != 'application/octet-stream';
    return !known && type.contains('pdf') ? '$name.pdf' : name;
  }
}

/// A zip with a council's history, also what is besloten or geheim, as
/// docs/MIGRATIE.md describes: a JSON file per meeting and the files.
class PackageMigration implements MigrationSource {
  PackageMigration._(this.label, this._files, this._meetings);
  @override
  final String label;
  final Map<String, ArchiveFile> _files;

  /// Per meeting its file and start, oldest first.
  final Map<String, (ArchiveFile, DateTime?)> _meetings;

  /// Strict: what does not say it is openbaar is not.
  @override
  Secrecy get unmarked => Secrecy.besloten;

  /// Opens the package; throws a [FormatException] that says what is wrong.
  factory PackageMigration.open(InputStream zip) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeStream(zip);
    } catch (_) {
      throw const FormatException('Dit is geen zip-bestand');
    }
    final files = {
      for (final f in archive)
        if (f.isFile) f.name.replaceAll('\\', '/'): f
    };
    final about = files['migratie.json'];
    if (about == null) {
      throw const FormatException('In de zip ontbreekt migratie.json');
    }
    final json = _json(about);
    if (json['format'] != 'openmeeting-migratie' || json['version'] != 1) {
      throw const FormatException(
          'migratie.json heeft niet het verwachte formaat, versie 1');
    }
    final found = <(String, ArchiveFile, DateTime?)>[];
    final ids = <String>{};
    for (final MapEntry(key: name, value: f) in files.entries) {
      if (!name.startsWith('vergaderingen/') || !name.endsWith('.json')) {
        continue;
      }
      final m = _json(f);
      final id = m['id'];
      if (id is! String || id.isEmpty) {
        throw FormatException('$name heeft geen id');
      }
      if (!ids.add(id)) throw FormatException('$id staat twee keer in de zip');
      final at = DateTime.tryParse('${m['start_date'] ?? ''}');
      if (at == null) throw FormatException('$name heeft geen start_date');
      found.add((id, f, at));
    }
    found.sort((a, b) => a.$3!.compareTo(b.$3!));
    return PackageMigration._(
        '${json['organization'] ?? 'Pakket'}, uit een '
        'pakket',
        files,
        {for (final (id, f, at) in found) id: (f, at)});
  }

  /// The content of [f], which the zip does not hold on to: all files
  /// together do not fit in memory.
  static Uint8List _read(ArchiveFile f) {
    final out = OutputMemoryStream();
    f.writeContent(out);
    return out.getBytes();
  }

  static Map<String, Object?> _json(ArchiveFile f) {
    try {
      return jsonDecode(utf8.decode(_read(f))) as Map<String, Object?>;
    } catch (_) {
      throw FormatException('${f.name} is geen geldige JSON');
    }
  }

  @override
  Future<List<String>> meetings({DateTime? from}) async => [
        for (final MapEntry(key: id, value: (_, at)) in _meetings.entries)
          if (from == null || at == null || !at.isBefore(from)) id
      ];

  @override
  Future<Map<String, Object?>> meeting(String id) async {
    return _json(_meetings[id]!.$1);
  }

  @override
  Future<PickedFile> file(Map<String, Object?> doc) async {
    final path = doc['file'];
    if (path is! String) throw const NoFile('Het pakket noemt geen bestand');
    final f = _files[path];
    if (f == null) throw NoFile('$path zit niet in het pakket');
    final bytes = _read(f);
    if (bytes.isEmpty) throw const NoFile('Het bestand is leeg');
    if (doc['sha256'] case final String sum
        when sum.toLowerCase() != '${sha256.convert(bytes)}') {
      throw const NoFile('Het bestand is beschadigd: de controlesom klopt '
          'niet');
    }
    final given = '${doc['file_name'] ?? ''}'.trim();
    return PickedFile(given.isEmpty ? path.split('/').last : given, bytes);
  }
}
