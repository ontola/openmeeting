import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

import 'council.dart';
import 'models.dart';
import 'open_export.dart';
import 'ori.dart';

/// Meetings that were held, with their documents, for an archive (e-depot):
/// a folder per meeting, and beside everything in it its metadata in MDTO
/// (https://nationaalarchief.nl/mdto/MDTO-XML1.0.1.html). Which document was
/// on which agenda item, who voted what, and who spoke when is in
/// `vergadering.json`, with the field names of Open Raadsinformatie.
///
/// Only what is openbaar. Files are as they were uploaded, not converted. A
/// recording stays at its supplier: its address is in the metadata.
class ArchiveExport {
  ArchiveExport(this.c, {DateTime? now}) : at = now ?? DateTime.now();
  final Council c;
  final DateTime at;

  /// What should have been in the last [year], and is not: a document without
  /// a file here.
  final List<String> missing = [];

  late final _council =
      c.resource(c.drives.council)?.getString(_name) ?? 'Gemeente';
  late final _votes =
      (OpenExport(c, now: at).data['vote_events'] as List).cast<Map>();

  /// The years with meetings to archive, the latest first, and how many.
  static Map<int, int> years(Council c) {
    final out = <int, int>{};
    for (final m in _held(c)) {
      out.update(m.startsAt.year, (n) => n + 1, ifAbsent: () => 1);
    }
    return Map.fromEntries(
        out.entries.toList()..sort((a, b) => b.key.compareTo(a.key)));
  }

  static Iterable<Meeting> _held(Council c) => c.meetings.where((m) =>
      m.kind == CalendarKind.vergadering &&
      m.state == MeetingState.ended &&
      c.exportable(m.r));

  /// Everything of the meetings in [year], as a zip.
  Future<Uint8List> year(int year) async {
    missing.clear();
    final zip = Archive();
    final folders = <String>{}, done = <String>{};
    for (final m in _held(c).where((m) => m.startsAt.year == year)) {
      final folder = _unique(folders, '${_day(m.startsAt)}-${_file(m.name)}');
      await _meeting(zip, folder, m, done);
    }
    if (missing.isNotEmpty) {
      zip.addFile(ArchiveFile.bytes(
          'ontbreekt.txt', utf8.encode('${missing.join('\n')}\n')));
    }
    return ZipEncoder().encodeBytes(zip);
  }

  Future<void> _meeting(
      Archive zip, String folder, Meeting m, Set<String> done) async {
    final part = _ref(m.name, Ori.idOf(m));
    final json = Ori.meeting(c, m);
    final docs = [
      for (final d in c.meetingDocs(m.subject))
        if (c.exportable(d.r)) d
    ];
    final ids = {for (final d in docs) Ori.idOf(d)};
    final recordings = c.recordings(m.subject);
    final dataId = '${Ori.idOf(m)}#gegevens';

    void object(String path, String xml) => zip.addFile(ArchiveFile.bytes(
        '$folder/$path.mdto.xml', utf8.encode(_document(xml))));

    object(
        folder,
        _object(
          id: Ori.idOf(m),
          name: '${m.name}, ${_day(m.startsAt)}',
          level: 'Dossier',
          about: [if (m.location.isNotEmpty) 'Plaats: ${m.location}'],
          from: m.startsAt,
          to: m.endsAt ?? m.startsAt,
          parts: [
            _ref('Gegevens van de vergadering', dataId),
            for (final d in docs) _ref(d.name, Ori.idOf(d)),
            for (final r in recordings) _ref(_recording(r), Ori.idOf(r)),
          ],
          by: c.gremium(m.gremium)?.name,
        ));

    void file(
        String path, String name, String id, String type, Uint8List bytes) {
      zip.addFile(ArchiveFile.bytes('$folder/$path', bytes));
      object(path, _bestand(path.split('/').last, id, type, bytes, name));
    }

    final data = {
      ...json,
      'vote_events': [
        for (final v in _votes)
          if (ids.contains(v['document'])) v
      ],
    };
    object(
        'vergadering/vergadering',
        _object(
          id: dataId,
          name: 'Gegevens van de vergadering',
          level: 'Archiefstuk',
          about: const ['Agenda, stemmingen, sprekers en hoofdstukken'],
          within: part,
          files: [_ref('vergadering.json', '$dataId/bestand')],
        ));
    file(
        'vergadering/vergadering.json',
        'Gegevens van de vergadering',
        dataId,
        'application/json',
        utf8.encode(const JsonEncoder.withIndent('  ').convert(data)));

    final names = {folder, 'vergadering'};
    for (final d in docs) {
      if (!done.add(d.subject)) continue;
      final id = Ori.idOf(d);
      final info = c.fileOf(d);
      final bytes = info == null ? null : await c.fileBytes(info.subject);
      final dir = _unique(names, _file(d.name));
      if (info == null || bytes == null) {
        missing.add('$folder: ${d.name}'
            '${d.url.isEmpty ? '' : ' (${d.url})'}');
      }
      final item = c.item(d.agendaItem);
      final filename = info == null ? '' : _filename(info.filename);
      object(
          '$dir/$dir',
          _object(
            id: id,
            name: d.name,
            level: 'Archiefstuk',
            about: [
              'Soort: ${d.kind.name}',
              if (item != null) 'Agendapunt ${item.number}: ${item.name}',
            ],
            at: d.url,
            within: part,
            files: [if (bytes != null) _ref(filename, '$id/bestand')],
          ));
      if (bytes != null) {
        file('$dir/$filename', d.name, id, info!.mimetype, bytes);
      }
    }
    for (final r in recordings) {
      final dir = _unique(names, 'opname');
      object(
          '$dir/$dir',
          _object(
            id: Ori.idOf(r),
            name: _recording(r),
            level: 'Archiefstuk',
            about: [
              if (r.duration > Duration.zero)
                'Duur: ${r.duration.inMinutes} minuten',
            ],
            at: [r.mediaUrl, r.streamUrl, r.playerUrl]
                .firstWhere((u) => u.isNotEmpty, orElse: () => ''),
            within: part,
          ));
    }
  }

  static String _recording(Recording r) => r.name.isNotEmpty
      ? r.name
      : r.isAudio
          ? 'Geluidsopname'
          : 'Video-opname';

  // MDTO. The order of the elements is fixed.

  String _document(String xml) => '<?xml version="1.0" encoding="UTF-8"?>\n'
      '<MDTO xmlns="https://www.nationaalarchief.nl/mdto">$xml</MDTO>\n';

  String _object({
    required String id,
    required String name,
    required String level,
    List<String> about = const [],
    DateTime? from,
    DateTime? to,
    String at = '',
    String? within,
    List<String> parts = const [],
    List<String> files = const [],
    String? by,
  }) =>
      _tag('informatieobject', [
        _id('identificatie', id),
        _text('naam', name),
        _term('aggregatieniveau', level, 'Aggregatieniveaus MDTO'),
        for (final a in about) _text('omschrijving', a),
        if (at.isNotEmpty)
          _tag('raadpleeglocatie',
              [_text('raadpleeglocatieOnline', Uri.encodeFull(at))]),
        if (from != null)
          _tag('dekkingInTijd', [
            _term(
                'dekkingInTijdType', 'Looptijd', 'Dekking in tijd typen MDTO'),
            _text('dekkingInTijdBegindatum', _day(from)),
            if (to != null) _text('dekkingInTijdEinddatum', _day(to)),
          ]),
        _text('taal', 'nl'),
        _term('waardering', 'Blijvend te bewaren', 'Waarderingen MDTO',
            code: 'B'),
        if (within != null) _tag('isOnderdeelVan', [within]),
        for (final p in parts) _tag('bevatOnderdeel', [p]),
        for (final f in files) _tag('heeftRepresentatie', [f]),
        _tag('archiefvormer', [_text('verwijzingNaam', _council)]),
        if (by != null)
          _tag('betrokkene', [
            _term('betrokkeneTypeRelatie', 'Vergaderend orgaan', 'OpenMeeting'),
            _tag('betrokkeneActor', [_text('verwijzingNaam', by)]),
          ]),
        _tag('beperkingGebruik',
            [_term('beperkingGebruikType', 'Openbaar', 'OpenMeeting')]),
      ]);

  String _bestand(String filename, String of, String type, Uint8List bytes,
          String name) =>
      _tag('bestand', [
        _id('identificatie', '$of/bestand'),
        _text('naam', filename),
        _text('omvang', '${bytes.length}'),
        _term('bestandsformaat', type, 'IANA Media Types'),
        _tag('checksum', [
          _term('checksumAlgoritme', 'SHA-256', 'Checksum algoritmen MDTO'),
          _text('checksumWaarde', '${sha256.convert(bytes)}'),
          _text('checksumDatum',
              '${at.toUtc().toIso8601String().split('.')[0]}Z'),
        ]),
        _tag('isRepresentatieVan', [_ref(name, of)]),
      ]);

  static String _ref(String name, String id) =>
      _text('verwijzingNaam', name) + _id('verwijzingIdentificatie', id);

  static String _id(String tag, String id) => _tag(tag, [
        _text('identificatieKenmerk', id),
        _text('identificatieBron', 'OpenMeeting'),
      ]);

  static String _term(String tag, String label, String list, {String? code}) =>
      _tag(tag, [
        _text('begripLabel', label),
        if (code != null) _text('begripCode', code),
        _tag('begripBegrippenlijst', [
          _text('verwijzingNaam',
              list == 'OpenMeeting' ? list : 'Begrippenlijst $list')
        ]),
      ]);

  static String _tag(String tag, List<String> inner) =>
      '<$tag>${inner.join()}</$tag>';

  static String _text(String tag, String text) => _tag(tag, [
        const HtmlEscape(HtmlEscapeMode.element).convert(
            text.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), ''))
      ]);

  // Names that every system takes.

  static String _day(DateTime t) => t.toIso8601String().substring(0, 10);

  static String _file(String name) {
    final s = name
        .toLowerCase()
        .replaceAll(RegExp('[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (s.isEmpty) return 'stuk';
    return s.length > 60 ? s.substring(0, 60) : s;
  }

  static String _filename(String name) {
    final dot = name.lastIndexOf('.');
    return dot <= 0
        ? _file(name)
        : '${_file(name.substring(0, dot))}.${_file(name.substring(dot + 1))}';
  }

  static String _unique(Set<String> taken, String name) {
    var s = name;
    for (var n = 2; !taken.add(s); n++) {
      s = '$name-$n';
    }
    return s;
  }

  static const _name = 'https://atomicdata.dev/properties/name';
}
