import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'council.dart';
import 'csv.dart';
import 'models.dart';
import 'ori.dart';

/// Everything of a council that is openbaar, for another system: as one JSON
/// or XML file, or as tables that a database takes. Every row has an id that
/// stays the same, so a next export updates the last one.
class OpenExport {
  OpenExport(this.c, {DateTime? now}) : at = now ?? DateTime.now();
  final Council c;
  final DateTime at;

  late final List<Meeting> _meetings = [
    for (final m in c.meetings)
      if (c.exportable(m.r)) m
  ];

  late final Map<String, Object?> data = {
    'exported_at': at.toUtc().toIso8601String(),
    'council': c.resource(c.drives.council)?.getString(_name),
    'committees': [
      for (final g in c.gremia)
        if (!g.secret)
          {'id': Ori.idOf(g), 'name': g.name, 'classification': g.kind.name}
    ],
    'persons': [
      for (final m in c.members)
        {
          'id': Ori.idOf(m),
          'name': m.name,
          if (m.role.isNotEmpty) 'role': m.role,
          if (m.party.isNotEmpty) 'group_name': m.party,
        }
    ],
    'meetings': [for (final m in _meetings) Ori.meeting(c, m)],
    'vote_events': [
      for (final d in c.allDocs)
        if (c.exportable(d.r))
          for (final v in c.votes(d.subject))
            if (v.closedAt != null && !v.isCancelled)
              {
                'id': Ori.idOf(v),
                'document': Ori.idOf(d),
                'closed_at': v.closedAt!.toUtc().toIso8601String(),
                'result': v.result,
                if (v.outcome != null) 'outcome': v.outcome!.name,
                'votes': Ori.ballots(c, v),
              }
    ],
    'follow_ups': [
      for (final f in c.followUps)
        if (c.exportable(f.r))
          {
            'id': Ori.idOf(f),
            'classification': f.isMotion
                ? 'motie'
                : f.isQuestion
                    ? 'schriftelijke_vragen'
                    : 'toezegging',
            'name': f.name,
            'status': f.status.name,
            if (f.due != null) 'due_date': _date(f.due!),
            if (f.settledAt != null) 'settled_at': _date(f.settledAt!),
            if (c.member(f.responsible) case final m?)
              'responsible': Ori.idOf(m),
            if (f.note.isNotEmpty) 'note': f.note,
          }
    ],
  };

  Uint8List json() =>
      utf8.encode(const JsonEncoder.withIndent('  ').convert(data));

  /// The same as [json]: a list is its items, each named after the list.
  Uint8List xml() {
    final out = StringBuffer('<?xml version="1.0" encoding="UTF-8"?>\n');
    void write(String name, Object? value) {
      out.write('<$name>');
      switch (value) {
        case final Map<String, Object?> map:
          map.forEach(write);
        case final List<Object?> list:
          for (final v in list) {
            write(_single(name), v);
          }
        case null:
        case _:
          out.write(const HtmlEscape(HtmlEscapeMode.element).convert(
              '${value ?? ''}'
                  .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '')));
      }
      out.write('</$name>');
    }

    write('export', data);
    return utf8.encode('$out');
  }

  static String _single(String list) => switch (list) {
        'agenda' => 'item',
        'classification' => 'value',
        _ when list.endsWith('s') => list.substring(0, list.length - 1),
        _ => 'item',
      };

  /// A zip with a csv for each table, joined by their ids.
  Uint8List tables() {
    final items = <List<String>>[], docs = <List<String>>[];
    for (final m in _meetings) {
      final json = Ori.meeting(c, m);
      void documents(Object? list, String item) {
        for (final d in (list as List? ?? const []).cast<Map>()) {
          docs.add([
            '${d['id']}', '${json['id']}', item, '${d['name']}', //
            '${d['classification']}', '${d['original_url'] ?? ''}'
          ]);
        }
      }

      for (final i in (json['agenda'] as List).cast<Map>()) {
        items.add([
          '${i['id']}', '${json['id']}', '${i['parent'] ?? ''}', //
          '${i['number']}', '${i['title']}'
        ]);
        documents(i['documents'], '${i['id']}');
      }
      documents(json['documents'], '');
    }
    List<Map<String, Object?>> rows(String key) =>
        (data[key] as List).cast<Map<String, Object?>>();
    List<List<String>> table(String key, List<String> columns) => [
          columns,
          for (final r in rows(key))
            [for (final col in columns) '${r[col] ?? ''}']
        ];
    final files = {
      'committees': table('committees', ['id', 'name', 'classification']),
      'persons': table('persons', ['id', 'name', 'role', 'group_name']),
      'meetings': table('meetings', [
        'id', 'name', 'committee', 'status', 'start_date', 'end_date', //
        'location'
      ]),
      'agenda_items': [
        ['id', 'meeting', 'parent', 'number', 'title'],
        ...items
      ],
      'documents': [
        ['id', 'meeting', 'agenda_item', 'name', 'classification', 'url'],
        ...docs
      ],
      'vote_events': table(
          'vote_events', ['id', 'document', 'closed_at', 'result', 'outcome']),
      'votes': [
        ['id', 'vote_event', 'voter', 'option'],
        for (final v in rows('vote_events'))
          for (final b in (v['votes'] as List).cast<Map>())
            [
              '${b['id']}', '${b['vote_event']}', '${b['voter'] ?? ''}', //
              '${b['option']}'
            ],
      ],
      'follow_ups': table('follow_ups', [
        'id', 'classification', 'name', 'status', 'due_date', 'settled_at', //
        'responsible', 'note'
      ]),
    };
    final zip = Archive();
    for (final MapEntry(:key, :value) in files.entries) {
      zip.addFile(ArchiveFile.bytes('$key.csv', csvBytes(value)));
    }
    return ZipEncoder().encodeBytes(zip);
  }

  static const _name = 'https://atomicdata.dev/properties/name';
  static String _date(DateTime t) => t.toIso8601String().substring(0, 10);
}
