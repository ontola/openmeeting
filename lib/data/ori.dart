import 'package:atomic_sync/atomic_sync.dart';

import 'council.dart';
import 'models.dart';
import 'ns.dart';

/// Mapping to and from OpenBesluitvorming (the woozi entity schemas in
/// `openbesluitvorming/schemas`, which keep the ORI field names). See
/// docs/ORI-MAPPING.md for the table, including ODS Open Raadsinformatie v2.
///
/// Identity: a resource that came from ORI keeps its id in
/// [OmProp.oriIdentifier]; one made here exports with its Atomic subject as
/// id, so a round trip keeps the same id either way.
abstract final class Ori {
  static String idOf(View v) => v.text(OmProp.oriIdentifier).isNotEmpty
      ? v.text(OmProp.oriIdentifier)
      : v.subject;

  /// A meeting with its agenda and documents, as an ORI `Meeting` entity.
  static Map<String, Object?> meeting(Council c, Meeting m) {
    final gremium = c.gremium(m.gremium);
    List<Map<String, Object?>> documents(String of) => [
          for (final d in c.docs(of))
            if (c.isPublic(d.r))
              {
                'id': idOf(d),
                'name': d.name,
                'classification': d.kind.name,
                if (d.url.isNotEmpty) 'original_url': d.url,
              }
        ];
    final loose = documents(m.subject);
    Map<String, Object?> item(AgendaItem i) => {
          'id': idOf(i),
          if (c.resource(i.parent)?.isA(OmClass.agendaItem) ?? false)
            'parent': idOf(AgendaItem(c.resource(i.parent)!)),
          'title': i.name,
          if (i.description.isNotEmpty) 'description': i.description,
          'number': i.number,
          'order': i.sortOrder,
          'is_heading': i.kind == ItemKind.kop,
          if (i.kind == ItemKind.hamerstuk) 'classification': 'hamerstuk',
          'documents': documents(i.subject),
        };
    return {
      'id': idOf(m),
      'type': 'Meeting',
      'name': m.name,
      'classification': [if (gremium != null) gremium.kind.name],
      'status': switch (m.state) {
        MeetingState.cancelled => 'geannuleerd',
        MeetingState.ended => 'gehouden',
        MeetingState.planned => 'gepland',
      },
      if (m.location.isNotEmpty) 'location': m.location,
      'start_date': m.startsAt.toUtc().toIso8601String(),
      if (m.endsAt != null) 'end_date': m.endsAt!.toUtc().toIso8601String(),
      if (gremium != null) 'committee': idOf(gremium),
      'agenda': [
        for (final i in c.agenda(m.subject))
          if (c.isPublic(i.r)) item(i)
      ],
      if (loose.isNotEmpty) 'documents': loose,
      'recordings': [
        for (final r
            in c.isPublic(m.r) ? c.recordings(m.subject) : const <Recording>[])
          {
            'id': idOf(r),
            'type': 'Recording',
            'media_type': r.isAudio ? 'audio' : 'video',
            if (r.streamUrl.isNotEmpty) 'stream_url': r.streamUrl,
            if (r.mediaUrl.isNotEmpty) 'media_url': r.mediaUrl,
            if (r.playerUrl.isNotEmpty) 'player_url': r.playerUrl,
            if (r.duration > Duration.zero)
              'duration_seconds': r.duration.inSeconds,
            'transcript_kind': r.machineTranscript ? 'asr' : 'corrected',
            'chapters': [
              for (final ch in r.chapters)
                {
                  'title': ch.title,
                  'start_seconds': ch.start,
                  if (ch.end != null) 'end_seconds': ch.end,
                  if (c.item(ch.item) case final i? when c.isPublic(i.r))
                    'agenda_item': idOf(i)
                  else if (ch.ori != null)
                    'agenda_item': ch.ori,
                }
            ],
            'segments': [
              for (final s in r.segments)
                {'start_seconds': s.start, 'end_seconds': s.end, 'text': s.text}
            ],
            if (r.speakers.isNotEmpty)
              'speakers': [
                for (final s in r.speakers)
                  {
                    'name': s.name,
                    'start_seconds': s.start,
                    if (s.end != null) 'end_seconds': s.end,
                    if (c.member(s.member) case final p?) 'person': idOf(p),
                  }
              ],
          }
      ],
      'source_info': {'supplier': 'openmeeting', 'source': c.drives.council},
    };
  }

  /// The ballots of [vote], each as an ORI `Vote` entity (ODS `Stem`). The
  /// vote itself is the `vote_event`; its document is what was voted on.
  static List<Map<String, Object?>> ballots(Council c, Vote vote) => [
        for (final b in c.ballots(vote.subject))
          if (b.choice != null)
            {
              'id': idOf(b),
              'type': 'Vote',
              'option': b.choice!.name,
              'voter': b.voter,
              'voter_name': c.member(b.voter)?.name,
              'group_name': c.member(b.voter)?.party,
              'vote_event': idOf(vote),
              if (vote.about != null)
                'document': idOf(Doc(c.resource(vote.about)!)),
            }
      ];

  /// Puts an ORI `Meeting` entity (with its agenda and document links) into
  /// [folder] of the council drive, under [gremium]. Returns the meeting's
  /// subject. Without an [OriImporter] index this always makes new resources.
  static Future<String> importMeeting(Store store, String folder,
          String gremium, Map<String, Object?> json) =>
      OriImporter(store).meeting(folder, gremium, json);
}

/// Imports ORI entities, in the export shape of [Ori] or the entity shape of
/// openbesluitvorming.nl (`/api/entities/{id}`), into Atomic resources.
///
/// Upsert: [existing] maps `oriIdentifier` to a resource already in the
/// drive; that one is updated instead of a second copy made, so loading the
/// same source again is safe. New resources are added to [existing].
class OriImporter {
  OriImporter(this.store, {Map<String, Resource>? existing})
      : existing = existing ?? {};

  final Store store;
  final Map<String, Resource> existing;

  /// Resources (subjects) to leave as they are, because somebody changed them
  /// here since.
  Set<String> keep = const {};

  /// The drive for a document that fewer people may read than its agenda item
  /// (`apart` in the JSON: `besloten` or `geheim`). It is made there straight
  /// away, so it is never readable for more people.
  Future<String> Function(String level)? apartDrive;

  /// Hears of every resource written.
  void Function(Resource)? onWrite;

  /// Resources written (made or changed), for progress.
  int written = 0;

  static final _kinds = {for (final k in DocKind.values) k.name};

  /// The key of a document in [existing]: a document can be on several
  /// agenda items, and is a resource under each.
  static String docKey(String parent, String oriId) => '$parent|$oriId';

  /// The resource for [oriId] (found in [existing] by [key], the [oriId] when
  /// not given): the existing one with [props] set (moved under [parent] when
  /// it moved, unless [move] is false), or a new one. A new one that is
  /// [apart] goes in the drive for that level, with a link to [parent].
  Future<String> put(
      String parent, String cls, String oriId, Map<String, Object> props,
      {String? key, bool move = true, Object? apart}) async {
    final found = existing[key ?? oriId];
    if (found != null && keep.contains(found.subject)) return found.subject;
    if (found != null) {
      var changed = false;
      for (final e in props.entries) {
        // Changing who may read it takes a move too: that is the clerk's.
        if (e.key == OmProp.secrecy) continue;
        if (found.get(e.key) != Value.of(e.value)) {
          found.set(e.key, e.value);
          changed = true;
        }
      }
      // A besloten or geheim document lives in the confidential drive and
      // links to its item: leave it there.
      final at =
          found.getLink(OmProp.agendaItem) ?? found.getLink(Props.parent);
      if (move && at != parent) {
        found.remove(OmProp.agendaItem);
        found.moveTo(parent);
        changed = true;
      }
      if (changed) {
        await found.save();
        written++;
        onWrite?.call(found);
      }
      return found.subject;
    }
    final drive = apart is String ? await apartDrive!(apart) : null;
    final r = store.newResource(parent: drive ?? parent, isA: [
      cls
    ], props: {
      ...props,
      OmProp.oriIdentifier: oriId,
      if (drive != null) OmProp.agendaItem: LinkValue(parent),
    });
    await r.save();
    existing[key ?? oriId] = r;
    written++;
    onWrite?.call(r);
    return r.subject;
  }

  static DateTime? _date(Object? v) =>
      v is String ? DateTime.tryParse(v.replaceFirst(' ', 'T')) : null;

  static Map<String, Object> _secrecy(Map<String, Object?> json) => {
        if (json['secrecy'] case final String s when s != 'openbaar')
          OmProp.secrecy: s,
      };

  /// A meeting with its agenda (and sub-items) and the documents per item. One
  /// that is here already stays in the drive it is in: the clerk may have made
  /// it besloten.
  Future<String> meeting(
      String folder, String gremium, Map<String, Object?> json,
      {String? location}) async {
    final start =
        _date(json['start_date'] ?? json['sortDate']) ?? DateTime.now();
    final end = _date(json['end_date']);
    final held = json['status'] == 'gehouden' ||
        (json['status'] == null &&
            start.isBefore(DateTime.now().subtract(const Duration(hours: 12))));
    final meeting = await put(
        folder,
        AtomicNs.meeting,
        '${json['id'] ?? json['entityId']}',
        move: false,
        {
          ..._secrecy(json),
          Props.name:
              (json['name'] ?? json['title']) as String? ?? 'Vergadering',
          OmProp.gremium: LinkValue(gremium),
          OmProp.startsAt: start,
          if (end != null) OmProp.endsAt: end,
          if ((json['location'] ?? location) case final String l)
            OmProp.location: l,
          if (json['status'] == 'geannuleerd')
            OmProp.meetingStatus: 'geannuleerd',
          if (held) AtomicNs.meetingEndedAt: end ?? start,
        });

    Future<void> documents(String under, Object? list) async {
      var order = 0;
      for (final d
          in (list as List? ?? const []).whereType<Map<String, Object?>>()) {
        final kind = '${d['classification'] ?? ''}';
        await put(
            under,
            OmClass.document,
            '${d['id']}',
            key: docKey(under, '${d['id']}'),
            apart: d['apart'],
            {
              ..._secrecy(d),
              Props.name: d['name'] as String? ?? 'Document',
              if (d['original_url'] case final String u) OmProp.documentUrl: u,
              OmProp.docKind: _kinds.contains(kind) ? kind : 'bijlage',
              if (d['description'] case final String t when t.isNotEmpty)
                Props.description: t,
              Props.sortOrder: order++,
            });
      }
    }

    var order = 0;
    Future<void> items(String parent, Object? list) async {
      if (list is! List) return;
      for (final raw in list.whereType<Map<String, Object?>>()) {
        final heading = raw['is_heading'] == true;
        final hamer =
            '${raw['classification'] ?? ''}'.toLowerCase().contains('hamer');
        final sort = (raw['order'] as num?)?.toInt() ?? order++;
        final item = await put(parent, OmClass.agendaItem, '${raw['id']}', {
          ..._secrecy(raw),
          Props.name: raw['title'] as String? ?? 'Agendapunt',
          OmProp.itemNumber: '${raw['number'] ?? sort}',
          OmProp.itemKind: heading
              ? 'kop'
              : hamer
                  ? 'hamerstuk'
                  : 'bespreekpunt',
          Props.sortOrder: sort,
          if (raw['description'] case final String d when d.isNotEmpty)
            Props.description: d,
        });
        await documents(item, raw['documents']);
        await items(item, raw['agenda_items']);
      }
    }

    await items(meeting, json['agenda']);
    await documents(meeting, json['documents']);
    return meeting;
  }

  /// A recording of [meeting] (openbesluitvorming.nl `recordings[]`, ORI
  /// `Recording`): the URLs, the chapters with the agenda items they point
  /// to (by ORI id, so the items must be loaded first) and the transcript.
  /// The media themselves stay at the supplier. Null without anything to
  /// play.
  Future<String?> recording(String meeting, Map<String, Object?> json) async {
    final stream = json['stream_url'] as String?;
    final media = json['media_url'] as String?;
    final player = json['player_url'] as String?;
    if ((stream ?? media ?? player) == null) return null;
    double? sec(Object? v) => (v as num?)?.toDouble();
    final chapters = [
      for (final c in (json['chapters'] as List? ?? const [])
          .whereType<Map<String, Object?>>())
        if (sec(c['start_seconds']) case final start?)
          Chapter(
            start: start,
            end: sec(c['end_seconds']),
            title: '${c['title'] ?? ''}',
            ori: c['agenda_item'] as String?,
            item: existing[c['agenda_item']]?.subject,
          ).toJson()
    ];
    final segments = [
      for (final s in (json['segments'] as List? ?? const [])
          .whereType<Map<String, Object?>>())
        if (sec(s['start_seconds']) case final start?)
          Segment(
                  start: start,
                  end: sec(s['end_seconds']) ?? start,
                  text: '${s['text'] ?? ''}'.trim())
              .toJson()
    ];
    final speakers = [
      for (final s in (json['speakers'] as List? ?? const [])
          .whereType<Map<String, Object?>>())
        if (sec(s['start_seconds']) case final start?)
          Speaker(
            start: start,
            end: sec(s['end_seconds']),
            name: '${s['name'] ?? ''}',
            member: existing[s['person']]?.subject,
          ).toJson()
    ];
    return put(meeting, OmClass.recording, '${json['id']}', {
      Props.name: json['name'] as String? ?? 'Opname',
      OmProp.mediaType: json['media_type'] == 'audio' ? 'audio' : 'video',
      if (stream != null) OmProp.streamUrl: stream,
      if (media != null) OmProp.mediaUrl: media,
      if (player != null) OmProp.playerUrl: player,
      if (json['duration_seconds'] case final num d)
        OmProp.durationSeconds: d.round(),
      if (json['transcript_kind'] case final String k) OmProp.transcriptKind: k,
      OmProp.chapters: JsonValue.encode(chapters),
      OmProp.segments: JsonValue.encode(segments),
      if (speakers.isNotEmpty) OmProp.speakers: JsonValue.encode(speakers),
    });
  }

  /// A motion of a meeting (openbesluitvorming.nl `motions[]`), as a document
  /// of kind motie under its agenda item ([fallbackItem] when the item is
  /// unknown), with its closed vote and a ballot per member. [member] gives
  /// the member card for an ORI person id, name and party.
  Future<String?> motion(Map<String, Object?> json,
      {required String? fallbackItem,
      required DateTime decidedAt,
      required Future<String> Function(String id, String name, String party)
          member}) async {
    final item = existing[json['agenda_item']]?.subject ?? fallbackItem;
    if (item == null) return null;
    final id = '${json['id']}';
    final amendment =
        '${json['motion_type'] ?? ''}'.toLowerCase().contains('amendement');
    final doc = await put(
        item,
        OmClass.document,
        id,
        key: docKey(item, id),
        apart: json['apart'],
        {
          ..._secrecy(json),
          Props.name: json['name'] as String? ?? 'Motie',
          OmProp.docKind: amendment ? 'amendement' : 'motie',
          if (json['download_url'] case final String u) OmProp.documentUrl: u,
          Props.sortOrder: 1000,
        });
    final votes = (json['votes'] as List? ?? const [])
        .whereType<Map<String, Object?>>()
        .toList();
    final result = '${json['result'] ?? ''}';
    if (votes.isEmpty && result.isEmpty) return doc;
    final voor = votes.where((v) => v['option'] == 'voor').length;
    final tegen = votes.where((v) => v['option'] == 'tegen').length;
    final tally = json['tally'];
    final summary = [
      if (result.isNotEmpty) '${result[0].toUpperCase()}${result.substring(1)}',
      if (votes.isNotEmpty)
        '$voor voor, $tegen tegen'
      else if (tally is Map)
        '${tally['in_favour'] ?? 0} voor, ${tally['against'] ?? 0} tegen',
    ].join(', ');
    final vote = await put(doc, OmClass.vote, 'vote_event:$id', {
      Props.name: 'Stemming over ${json['name'] ?? 'motie'}',
      OmProp.about: LinkValue(doc),
      OmProp.openedAt: decidedAt,
      OmProp.closedAt: decidedAt,
      OmProp.voteResult: summary,
    });
    var n = 0;
    for (final v in votes) {
      final voter = '${v['voter'] ?? ''}';
      final option = '${v['option'] ?? ''}';
      if (voter.isEmpty || (option != 'voor' && option != 'tegen')) continue;
      final card = await member(voter, '${v['voter_name'] ?? voter}',
          partyName('${v['group_name'] ?? ''}'));
      await put(vote, OmClass.ballot, 'vote:$id:$voter', {
        Props.name: 'Stem',
        OmProp.voter: LinkValue(card),
        OmProp.choice: option,
        Props.sortOrder: n++,
      });
    }
    return doc;
  }

  /// "Partij D66" is D66: iBabs puts "Partij " before every party.
  static String partyName(String raw) =>
      raw.startsWith('Partij ') ? raw.substring(7) : raw;
}
