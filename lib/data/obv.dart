import 'package:atomic_sync/atomic_sync.dart';

import 'council.dart';
import 'migration_source.dart';
import 'ns.dart';
import 'ori.dart';

/// Gets JSON from openbesluitvorming.nl: [path] is the path and query, such
/// as `/api/sources`. The app passes an HTTP client, tests a recording.
typedef FetchJson = Future<Object?> Function(String path);

/// What [FetchJson] throws when the source does not have what was asked.
class ObvMissing implements Exception {
  const ObvMissing(this.path);
  final String path;
  @override
  String toString() => 'openbesluitvorming.nl heeft $path niet';
}

/// An organization openbesluitvorming.nl has data of.
class ObvSource {
  const ObvSource({required this.key, required this.label, required this.type});
  final String key;
  final String label;

  /// gemeente, provincie or waterschap.
  final String type;
}

/// How far a load is, for the progress screen.
class ObvProgress {
  const ObvProgress(
      {this.meetings = 0,
      this.meetingsTotal = 0,
      this.documents = 0,
      this.motions = 0});
  final int meetings;
  final int meetingsTotal;
  final int documents;
  final int motions;
}

/// What a load made: the drives, and the parties seen in the votes, for
/// choosing my caucus.
class ObvLoad {
  const ObvLoad({required this.drives, required this.parties});
  final CouncilDrives drives;
  final List<String> parties;
}

/// Loads a municipality (or province, or water board) from
/// openbesluitvorming.nl into Atomic: its meetings from four weeks ago on,
/// with agendas, documents and the motions decided with their votes. Uses
/// the [Ori] mapping, so the ORI ids stay and loading again updates.
///
/// The public API has no committees: a meeting's title or web address
/// (Gemeenteraad, Commissie Ruimte) is its gremium, see [SourceName]. Members are the people in the votes.
class ObvLoader {
  ObvLoader(this.fetch);
  final FetchJson fetch;

  static const site = 'https://openbesluitvorming.nl';

  Future<List<ObvSource>> sources() async {
    final json =
        await fetch('/api/sources?implemented=true') as Map<String, Object?>;
    final out = [
      for (final s
          in (json['sources'] as List).whereType<Map<String, Object?>>())
        if (s['isAggregate'] != true && s['organizationType'] != 'verzameling')
          ObvSource(
              key: '${s['key']}',
              label: '${s['label']}',
              type: '${s['organizationType']}'),
    ]..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
    return out;
  }

  /// Loads [source] into [store]. With [into] (and [existing], the resources
  /// already in its drives by `oriIdentifier`) it updates that council;
  /// without it makes new drives. [me] is the name of the signed-in person.
  Future<ObvLoad> load(
    Store store,
    ObvSource source, {
    required String me,
    CouncilDrives? into,
    Map<String, Resource>? existing,
    void Function(ObvProgress)? progress,
    DateTime? now,
  }) async {
    final today = now ?? DateTime.now();
    final ori = OriImporter(store, existing: existing);
    final council =
        into?.council ?? (await store.createDrive(source.label)).subject;
    final caucus =
        into?.caucus ?? (await store.createDrive('Mijn fractie')).subject;
    String own(String what) => 'openmeeting:${source.key}:$what';
    Future<String> folder(String name) => ori
        .put(council, Classes.folder, own('folder:$name'), {Props.name: name});
    final people = await folder('Raadsleden en college');
    final gremia = await folder('Gremia');
    final meetings = await folder('Vergaderingen');
    final myCard = into?.me ??
        await ori.put(people, OmClass.member, own('me'),
            {Props.name: me, OmProp.role: 'Raadslid', Props.sortOrder: -1});

    // The meetings, oldest first, from four weeks ago on.
    final from = today.subtract(const Duration(days: 28));
    final day = '${from.year}-${_two(from.month)}-${_two(from.day)}';
    final found = <Map<String, Object?>>[];
    await for (final page in pages(source, from: day)) {
      found.addAll(page);
      if (found.length >= 300) break;
    }

    var state = ObvProgress(meetingsTotal: found.length);
    progress?.call(state);
    final parties = <String>{};
    final gremiumOf = <String, String>{};
    var colour = 0;
    for (final hit in found) {
      final id = '${hit['entityId']}';
      final json = await fetch('/api/entities/${Uri.encodeComponent(id)}')
          as Map<String, Object?>;
      final named = SourceName.of({'title': hit['title'], ...json});
      final title = named.gremium ?? named.name;
      final gremium = gremiumOf[title] ??=
          await ori.put(gremia, OmClass.gremium, own('gremium:$title'), {
        Props.name: title,
        OmProp.gremiumKind: kindOf(title),
        OmProp.color: palette[colour++ % palette.length],
        OmProp.members: [myCard],
      });
      final meeting = await ori.meeting(
          meetings, gremium, {...json, 'name': named.name, ...named.status});
      for (final rec in (json['recordings'] as List? ?? const [])
          .whereType<Map<String, Object?>>()) {
        await ori.recording(meeting, rec);
      }
      final lastItem = ori.existing[_lastItemId(json)]?.subject;
      var docs = 0;
      void count(Object? items) {
        for (final i
            in (items as List? ?? const []).whereType<Map<String, Object?>>()) {
          docs += (i['documents'] as List? ?? const []).length;
          count(i['agenda_items']);
        }
      }

      count(json['agenda']);
      var motions = 0;
      final start = DateTime.tryParse(
              '${json['sortDate'] ?? ''}'.replaceFirst(' ', 'T')) ??
          today;
      for (final m in (json['motions'] as List? ?? const [])
          .whereType<Map<String, Object?>>()) {
        final made = await ori.motion(m,
            fallbackItem: lastItem ?? meeting,
            decidedAt: start, member: (id, name, party) async {
          if (party.isNotEmpty) parties.add(party);
          return ori.put(people, OmClass.member, id,
              {Props.name: name, OmProp.party: party, OmProp.role: 'Raadslid'});
        });
        if (made != null) motions++;
      }
      state = ObvProgress(
        meetings: state.meetings + 1,
        meetingsTotal: found.length,
        documents: state.documents + docs,
        motions: state.motions + motions,
      );
      progress?.call(state);
    }
    return ObvLoad(
      drives: CouncilDrives(council: council, caucus: caucus, me: myCard),
      parties: parties.toList()..sort(),
    );
  }

  /// The meetings of [source] from the day [from] on, oldest first, a page at
  /// a time.
  Stream<List<Map<String, Object?>>> pages(ObvSource source,
      {String? from}) async* {
    for (var offset = 0;; offset += 100) {
      final page = await fetch(
          '/api/search?organization=${Uri.encodeQueryComponent(source.key)}'
          '&entityType=Meeting${from == null ? '' : '&dateFrom=$from'}'
          '&sort=date_asc&limit=100&offset=$offset') as Map<String, Object?>;
      final results =
          (page['results'] as List).whereType<Map<String, Object?>>().toList();
      yield results;
      if (page['hasMore'] != true || results.isEmpty) return;
    }
  }

  /// The text of a document, from its ORI id, as Markdown; empty when the
  /// source has none.
  Future<String> text(String oriId) async {
    try {
      final json = await fetch('/api/entities/${Uri.encodeComponent(oriId)}')
          as Map<String, Object?>;
      return '${json['markdownText'] ?? ''}'.trim();
    } on ObvMissing {
      return '';
    }
  }

  static String? _lastItemId(Map<String, Object?> meeting) {
    final agenda = meeting['agenda'];
    if (agenda is! List || agenda.isEmpty) return null;
    return '${(agenda.last as Map)['id']}';
  }

  /// raad, commissie or fractie, from its name.
  static String kindOf(String title) {
    final t = title.toLowerCase();
    if (t.contains('commissie')) return 'commissie';
    if (t.contains('fractie')) return 'fractie';
    if (t == 'gemeenteraad' ||
        t.contains('raadsvergadering') ||
        t == 'raad' ||
        t.contains('gemeenteraad') ||
        t.contains('provinciale staten') ||
        t.contains('algemeen bestuur')) {
      return 'raad';
    }
    return 'commissie';
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static const palette = [
    'B23A26',
    '2F6F6A',
    '7A4E9C',
    '9C6B1E',
    '1F6FA8',
    '4C7A2A',
    'C0392B',
    '6B4FA0'
  ];
}

/// The resources of [council] by their `oriIdentifier` (documents by
/// [OriImporter.docKey]), for an upsert.
Map<String, Resource> oriIndex(Council council) => {
      for (final r in council.all)
        if (r.getString(OmProp.oriIdentifier) case final id? when id.isNotEmpty)
          r.isA(OmClass.document)
              ? OriImporter.docKey(
                  r.getLink(OmProp.agendaItem) ?? r.getLink(Props.parent) ?? '',
                  id)
              : id: r
    };
