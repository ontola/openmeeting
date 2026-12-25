part of 'council.dart';

/// The meetings of the source under one name, and where they go.
class MigrationGroup {
  MigrationGroup(this.name, this.meetings, this.target);

  /// The gremium as the source calls it, empty when it does not say.
  final String name;
  final List<String> meetings;

  /// How many of [meetings] got here by what their agenda says, as the source
  /// names no gremium.
  int guessed = 0;

  /// The gremium here, by name; null leaves these meetings behind.
  String? target;
}

enum MigrationPhase { reading, review, running, done }

/// Something the clerk should look at after a migration.
class MigrationProblem {
  const MigrationProblem(this.meeting, this.what, this.problem,
      {this.serious = true});

  /// The meeting it is about: its date and name.
  final String meeting;
  final String what;
  final String problem;

  /// Whether something is missing or in the wrong place; else it is only good
  /// to know.
  final bool serious;
}

/// How many the source has of something, and how many of those are here.
class MigrationCount {
  int source = 0;
  int here = 0;
}

/// Moves the history of a council out of another system into this one:
/// meetings, agendas, documents with their files, motions with their votes,
/// and recordings.
///
/// Running it again goes on where it stopped and brings what is new, without
/// copies. What a clerk changed here meanwhile stays as it is. At the end it
/// reads everything back from the store and puts it next to the source
/// ([counts], [problems]).
class Migration extends ChangeNotifier {
  Migration(this.c, this.source);
  final Council c;
  final MigrationSource source;

  static const other = 'Overige bijeenkomsten';

  MigrationPhase phase = MigrationPhase.reading;
  List<MigrationGroup> groups = const [];

  /// Whether the files come along, or only their addresses.
  bool withFiles = true;

  int done = 0;
  int total = 0;
  int files = 0;
  int bytes = 0;
  bool checking = false;

  /// Why it ended before everything was here; null when it did not.
  String? stopped;
  bool _stop = false;

  final List<MigrationProblem> problems = [];
  final Map<String, MigrationCount> counts = {};
  bool get complete =>
      phase == MigrationPhase.done &&
      stopped == null &&
      !problems.any((p) => p.serious);

  List<String> _ids = const [];

  /// How many things did not say who may read them.
  int _unmarked = 0;
  final List<Map<String, Object?>> _expected = [];
  late OriImporter _ori;
  late Set<String> _kept;
  DateTime _told = DateTime(2000);
  bool _disposed = false;

  @override
  void dispose() {
    _stop = true;
    _disposed = true;
    super.dispose();
  }

  void _tell({bool now = false}) {
    if (_disposed) return;
    final at = DateTime.now();
    if (!now && at.difference(_told).inMilliseconds < 200) return;
    _told = at;
    notifyListeners();
  }

  /// Stops after what it is doing now. What is here stays.
  void stop() => _stop = true;

  // Vooraf: which gremia are there, and where do they go.

  /// Reads the names of all meetings from [from] on, for the clerk to say
  /// where they go.
  Future<void> read({DateTime? from}) async {
    phase = MigrationPhase.reading;
    done = 0;
    final ids = await source.meetings(from: from);
    _ids = ids;
    total = ids.length;
    _tell(now: true);
    final names = <String, String>{};
    final agendas = <String, String>{};
    await _each(ids, 6, (id) async {
      final Map<String, Object?> json;
      try {
        json = await source.meeting(id);
      } catch (_) {
        // Tried again, and reported, when it is its turn.
        names[id] = '';
        return;
      }
      names[id] = SourceName.of(json).gremium ?? '';
      if (names[id]!.isEmpty) agendas[id] = _opening(json);
      done++;
      _tell();
    });
    if (_stop) return;
    final by = <String, MigrationGroup>{};
    // In the order of the source, whatever came first.
    for (final id in ids) {
      final name = names[id]!;
      by
          .putIfAbsent(name.toLowerCase(), () => MigrationGroup(name, [], null))
          .meetings
          .add(id);
    }
    final known = [
      for (final g in by.values)
        if (g.name.isNotEmpty && g.meetings.length > 2) g
    ];
    for (final id in [...?by['']?.meetings]) {
      final text = agendas[id];
      if (text == null) continue;
      final fits = [
        for (final g in known)
          if (text.contains(_core(g.name))) g
      ];
      if (fits.length != 1) continue;
      by['']!.meetings.remove(id);
      fits.single.meetings.add(id);
      fits.single.guessed++;
    }
    for (final g in by.values) {
      g.target = _suggest(g);
    }
    groups = by.values.where((g) => g.meetings.isNotEmpty).toList()
      ..sort((a, b) => b.meetings.length.compareTo(a.meetings.length));
    phase = MigrationPhase.review;
    _tell(now: true);
  }

  /// The first items of an agenda with their documents, such as "Vaststelling
  /// agenda commissie Ruimte".
  static String _opening(Map<String, Object?> json) => [
        for (final i in _maps(json['agenda']).take(3)) ...[
          '${i['title'] ?? ''}',
          for (final d in _maps(i['documents'])) '${d['name'] ?? ''}',
        ]
      ].join(' ').toLowerCase();

  /// What is left of a gremium's name in running text.
  static String _core(String name) =>
      name.toLowerCase().replaceFirst(RegExp(r'^(raads)?commissie\s+'), '');

  /// The gremia of this council that take meetings, by name.
  List<Gremium> get gremia => c.gremia;

  Gremium? _gremium(String name) => gremia
      .where((g) => g.name.toLowerCase() == name.toLowerCase())
      .firstOrNull;

  String? _suggest(MigrationGroup g) {
    if (g.name.isEmpty) return other;
    if (RegExp(r'\btest\b', caseSensitive: false).hasMatch(g.name)) return null;
    if (_gremium(g.name) case final here?) return here.name;
    if (RegExp(r'^(openbare )?raadsvergadering$', caseSensitive: false)
        .hasMatch(g.name)) {
      return 'Gemeenteraad';
    }
    return g.meetings.length > 2 ? g.name : other;
  }

  // De overzetting.

  /// Brings the meetings over, oldest first, and checks the result.
  Future<void> run() async {
    phase = MigrationPhase.running;
    _stop = false;
    stopped = null;
    checking = false;
    problems.clear();
    counts.clear();
    _expected.clear();
    done = files = bytes = _unmarked = _failedFiles = 0;
    final target = {
      for (final g in groups)
        if (g.target != null)
          for (final id in g.meetings) id: g.target!
    };
    final ids = [
      for (final id in _ids)
        if (target.containsKey(id)) id
    ];
    total = ids.length;
    _tell(now: true);
    _kept = {
      for (final e in c.clerkLog)
        if (e.about != null) e.about!
    };
    _ori = OriImporter(c.store, existing: oriIndex(c))
      ..keep = _kept
      ..apartDrive = _drive
      ..onWrite = (r) => c._all[r.subject] = r;
    c._quiet = true;
    var failed = 0;
    try {
      final folder = await c._folder('Vergaderingen');
      final gremiaFolder = await c._folder('Gremia');
      final people = await c._folder('Raadsleden en college');
      final gremium = <String, String>{};
      for (final id in ids) {
        if (_stop || c._disposed) {
          stopped ??= 'Je hebt het overzetten gestopt.';
          break;
        }
        final Map<String, Object?> json;
        try {
          json = await source.meeting(id);
          failed = 0;
        } catch (e) {
          problems.add(MigrationProblem(id, 'Vergadering', _reason(e)));
          if (++failed == 3) {
            stopped = 'De bron antwoordt niet meer.';
            break;
          }
          continue;
        }
        final name = target[id]!;
        final of = gremium[name] ??= await _gremiumFor(name, gremiaFolder);
        await _meeting(json, folder, of, people);
        done++;
        _tell();
      }
      if (_stop) stopped ??= 'Je hebt het overzetten gestopt.';
      checking = true;
      _tell(now: true);
      await _check();
      counts['Vergaderingen']!.source = total;
      if (_unmarked > 0) {
        problems.add(MigrationProblem(
            'Alle',
            '$_unmarked onderdelen',
            'De bron zegt niet of het openbaar is: '
                '${source.unmarked.name} gemaakt',
            serious: false));
      }
      await c._log(
          stopped == null ? 'Overgezet uit ander systeem' : 'Deels overgezet',
          name: source.label,
          detail: [
            for (final MapEntry(:key, :value) in counts.entries)
              '$key: ${value.here} van ${value.source}',
          ].join('\n'));
    } catch (e, s) {
      debugPrint('[migration] $e\n$s');
      stopped = 'Het overzetten brak af: ${_reason(e)}';
    } finally {
      c._quiet = false;
      c._notify();
      phase = MigrationPhase.done;
      _tell(now: true);
    }
    // The text of the new files, to search in.
    if (withFiles && !_disposed) unawaited(c.readMissingText());
  }

  static String _reason(Object e) => switch (e) {
        NoFile() ||
        FormatException() =>
          e is FormatException ? e.message : '$e',
        TimeoutException() => 'De bron antwoordde niet op tijd',
        _ => '$e',
      };

  Future<String> _drive(String level) => level == Secrecy.besloten.name
      ? c._beslotenDrive()
      // Only the clerks, until they say who else may read it: who was in the
      // gremium then is not who is in it now.
      : c._geheimDrive(const []);

  Future<String> _gremiumFor(String name, String folder) async {
    if (_gremium(name) case final here?) return here.subject;
    final r = c.store.newResource(parent: folder, isA: [
      OmClass.gremium
    ], props: {
      Props.name: name,
      OmProp.gremiumKind: ObvLoader.kindOf(name),
      OmProp.color:
          ObvLoader.palette[c.gremia.length % ObvLoader.palette.length],
      Props.sortOrder: c.gremia.length,
    });
    await r.save();
    c._all[r.subject] = r;
    return r.subject;
  }

  Future<void> _meeting(Map<String, Object?> json, String folder,
      String gremium, String people) async {
    final id = '${json['id'] ?? json['entityId']}';
    final here = _ori.existing[id];
    final label = _label(json);
    final Map<String, Object?> plan;
    final closed = _level(json, label, 'Vergadering');
    final g = c.gremium(gremium);
    final String home;
    if (here != null) {
      if (!_kept.contains(here.subject) &&
          closed.index > c.secrecyOfMeeting(Meeting(here)).index) {
        await _close(here, closed);
      }
      home = c.driveOf(here.subject) ?? c.drives.council;
    } else if (g != null &&
        g.drive != null &&
        (g.secret || g.kind == GremiumKind.fractie)) {
      home = g.drive!;
    } else {
      home = closed == Secrecy.openbaar ? folder : await _drive(closed.name);
    }
    try {
      plan = _plan(json, label, closed, c._levelOf(c.driveOf(home) ?? home));
    } on FormatException catch (e) {
      problems.add(MigrationProblem(label, 'Vergadering', e.message));
      return;
    }
    _expected.add(plan);
    final meeting = await _ori.meeting(home, gremium, plan);
    if (here == null && closed == Secrecy.geheim) {
      // Without this a later change would open it to the gremium.
      final r = _ori.existing[id]!;
      r.set(OmProp.participants, [c.drives.me]);
      await r.save();
    }
    final last = _maps(plan['agenda']).lastOrNull?['id'];
    final at = DateTime.parse('${plan['start_date']}');
    for (final m in _maps(plan['motions'])) {
      final made = await _ori.motion(m,
          fallbackItem: _ori.existing[last]?.subject ?? meeting,
          decidedAt: at,
          member: (id, name, party) => _member(people, id, name, party, at));
      if (made != null) m['_at'] = _placeOf(made);
      if (_ori.existing['${m['agenda_item']}'] == null) {
        problems.add(MigrationProblem(label, '${m['name'] ?? 'Motie'}',
            'De bron zegt niet bij welk agendapunt: bij het laatste gezet',
            serious: false));
      }
    }
    for (final r in _maps(plan['recordings'])) {
      await _ori.recording(meeting, r);
    }
    // Hours of transcript: not kept for the check.
    plan['recordings'] = [
      for (final r in _maps(plan['recordings']))
        {'id': r['id'], 'name': r['name']}
    ];
    await _tighten(plan);
    if (withFiles) await _files(plan, label);
  }

  /// The agenda item (or meeting) the document [subject] is on.
  String? _placeOf(String subject) {
    final r = c._all[subject];
    return r == null ? null : Doc(r).agendaItem;
  }

  /// [json] as it is imported, and as it is checked afterwards: its times and
  /// names filled in, each secrecy one of ours, and what is more closed than
  /// the drive of the meeting ([base]) marked `apart`.
  ///
  /// An agenda item stays on the agenda whoever reads it, so a closed one is
  /// called "Besloten agendapunt" there. What it was really called goes in a
  /// document that is as closed as the item.
  Map<String, Object?> _plan(
      Map<String, Object?> json, String label, Secrecy closed, Secrecy base) {
    final start = '${json['start_date'] ?? json['sortDate'] ?? ''}'
        .replaceFirst(' ', 'T');
    if (DateTime.tryParse(start) == null) {
      throw const FormatException('De vergadering heeft geen datum');
    }
    String idOf(Map<String, Object?> of, String what) {
      final id = of['id'];
      if (id == null || '$id'.isEmpty) {
        throw FormatException('$what "${of['title'] ?? of['name']}" '
            'heeft geen id');
      }
      return '$id';
    }

    final seen = <String>{};
    Map<String, Object?> document(Map<String, Object?> d, Secrecy around) {
      final own = _level(d, label, '${d['name'] ?? 'Stuk'}');
      final level = stricter(own, around);
      return {
        ...d,
        'id': idOf(d, 'Het stuk'),
        'secrecy': own.name,
        '_level': level.name,
        if (level.index > base.index) 'apart': level.name,
      };
    }

    List<Map<String, Object?>> documents(Object? list, Secrecy around) {
      final ids = <String>{};
      return [
        for (final d in _maps(list))
          if (ids.add(idOf(d, 'Het stuk'))) document(d, around)
      ];
    }

    var n = 0;
    final levels = <String, Secrecy>{};
    List<Map<String, Object?>> items(Object? list, Secrecy around) => [
          for (final i in _maps(list))
            if (seen.add(idOf(i, 'Het agendapunt')))
              () {
                final own = _level(i, label, '${i['title'] ?? 'Agendapunt'}');
                final level = stricter(own, around);
                levels['${i['id']}'] = level;
                final hide = level.index > base.index;
                final order = (i['order'] as num?)?.toInt() ?? n;
                n++;
                return {
                  ...i,
                  'id': '${i['id']}',
                  'order': order,
                  'secrecy': own.name,
                  if (hide) ...{
                    'title': '${level.name[0].toUpperCase()}'
                        '${level.name.substring(1)} agendapunt',
                    'description': null,
                  } else
                    'title': '${i['title'] ?? 'Agendapunt'}',
                  'documents': documents([
                    if (hide)
                      {
                        'id': '${i['id']}#titel',
                        'name': '${i['title'] ?? 'Agendapunt'}',
                        'description': i['description'],
                        'secrecy': level.name,
                        '_text': true,
                      },
                    ..._maps(i['documents']),
                  ], level),
                  'agenda_items': items(i['agenda_items'], level),
                };
              }()
        ];

    final named = SourceName.of(json);
    final agenda = items(json['agenda'], closed);
    return {
      ...json,
      'id': '${json['id'] ?? json['entityId']}',
      'name': named.name,
      ...named.status,
      'start_date': start,
      'secrecy': closed.name,
      '_label': label,
      '_level': stricter(closed, base).name,
      'agenda': agenda,
      'documents': documents(json['documents'], closed),
      'motions': [
        for (final m in _maps(json['motions']))
          document(m, levels['${m['agenda_item']}'] ?? closed)
      ],
      'recordings': [
        for (final r in _maps(json['recordings']))
          if ((r['stream_url'] ?? r['media_url'] ?? r['player_url']) != null) r
      ],
    };
  }

  /// The secrecy the source gives [of]. What it does not say is as the source
  /// has it by rule, and a word we do not know is the strictest.
  Secrecy _level(Map<String, Object?> of, String meeting, String what) {
    final raw = of['secrecy'];
    switch ('${raw ?? ''}'.trim().toLowerCase()) {
      case '':
        if (source.unmarked != Secrecy.openbaar) _unmarked++;
        return source.unmarked;
      case 'openbaar':
        return Secrecy.openbaar;
      case 'besloten' || 'vertrouwelijk':
        return Secrecy.besloten;
      case 'geheim':
        return Secrecy.geheim;
    }
    problems.add(MigrationProblem(
        meeting, what, 'Onbekende openbaarheid "$raw": geheim gemaakt',
        serious: false));
    return Secrecy.geheim;
  }

  /// The card of a voter: the one from this source, else of a member with that
  /// name, else a new one without any rights.
  Future<String> _member(
      String people, String id, String name, String party, DateTime at) async {
    if (!_ori.existing.containsKey(id)) {
      final same = c.members
          .where((m) => m.name.toLowerCase() == name.toLowerCase())
          .toList();
      if (same.length == 1) return same.single.subject;
    }
    // Meetings come oldest first, so a role follows the last vote.
    final now = at.isAfter(DateTime.now().subtract(const Duration(days: 365)));
    return _ori.put(people, OmClass.member, id, {
      Props.name: name,
      if (party.isNotEmpty) OmProp.party: party,
      OmProp.role: now ? 'Raadslid' : 'Voormalig raadslid',
      OmProp.access: now ? MemberAccess.raadslid.name : noAccess,
    });
  }

  /// Closes what the source closed after it was brought over. The other way,
  /// opening, is up to the clerk.
  Future<void> _tighten(Map<String, Object?> plan) async {
    Future<void> docs(String under, Object? list) async {
      for (final d in _maps(list)) {
        final r = _ori.existing[OriImporter.docKey(under, '${d['id']}')];
        if (r == null || _kept.contains(r.subject)) continue;
        final want = Secrecy.values.byName('${d['_level']}');
        if (want.index > c.secrecyOfDoc(Doc(r)).index) await _close(r, want);
      }
    }

    Future<void> items(Object? list) async {
      for (final i in _maps(list)) {
        final r = _ori.existing['${i['id']}'];
        if (r == null) continue;
        final want = Secrecy.values.byName('${i['secrecy']}');
        if (!_kept.contains(r.subject) &&
            want.index > c.secrecyOfItem(AgendaItem(r)).index) {
          await c.setItemSecrecy(r.subject, want,
              readers: want == Secrecy.geheim ? const [] : null);
        }
        await docs(r.subject, i['documents']);
        await items(i['agenda_items']);
      }
    }

    final meeting = _ori.existing['${plan['id']}']!.subject;
    await items(plan['agenda']);
    await docs(meeting, plan['documents']);
    for (final m in _maps(plan['motions'])) {
      if (m['_at'] case final String at) await docs(at, [m]);
    }
  }

  Future<void> _close(Resource r, Secrecy level) async {
    if (!r.isA(AtomicNs.meeting)) {
      return c.setDocSecrecy(r.subject, level,
          readers: level == Secrecy.geheim ? const [] : null);
    }
    if (level == Secrecy.geheim) {
      r.set(OmProp.participants, [c.drives.me]);
    }
    await c.setMeetingSecrecy(r.subject, level);
  }

  // Bestanden.

  /// Every document of [plan] with the item (or meeting) it is on.
  Iterable<(String, Map<String, Object?>)> _documents(
      Map<String, Object?> plan, String? Function(String oriId) at) sync* {
    if (at('${plan['id']}') case final m?) {
      for (final d in _maps(plan['documents'])) {
        yield (m, d);
      }
    }
    Iterable<(String, Map<String, Object?>)> items(Object? list) sync* {
      for (final i in _maps(list)) {
        if (at('${i['id']}') case final item?) {
          for (final d in _maps(i['documents'])) {
            yield (item, d);
          }
        }
        yield* items(i['agenda_items']);
      }
    }

    yield* items(plan['agenda']);
    for (final m in _maps(plan['motions'])) {
      if (m['_at'] case final String place) yield (place, m);
    }
  }

  /// The File of a document by its id at the source, for one on two agendas.
  final Map<String, String> _fileOf = {};
  int _failedFiles = 0;

  Future<void> _files(Map<String, Object?> plan, String label) async {
    final todo = <(Resource, Map<String, Object?>)>[];
    for (final (at, d)
        in _documents(plan, (id) => _ori.existing[id]?.subject)) {
      final r = _ori.existing[OriImporter.docKey(at, '${d['id']}')];
      if (r == null || d['_text'] == true) continue;
      final has = r.getLink(OmProp.file);
      if (has != null) {
        _fileOf['${d['id']}'] = has;
        final from = c._all[has]?.getString(OmProp.documentUrl);
        // Uploaded by the clerk, or still the version the source has.
        if (from == null || from == _version(d) || _kept.contains(r.subject)) {
          continue;
        }
      }
      todo.add((r, d));
    }
    await _each(todo, 4, (job) async {
      final (r, d) = job;
      final PickedFile file;
      try {
        final known = _fileOf['${d['id']}'];
        final info = known == null || r.getLink(OmProp.file) != null
            ? null
            : c._all[known];
        final bytes = info == null ? null : await c.fileBytes(known!);
        file = bytes == null
            ? await source.file(d)
            : PickedFile(FileInfo(info!).filename, bytes,
                mimetype: FileInfo(info).mimetype);
        _failedFiles = 0;
      } catch (e) {
        problems.add(MigrationProblem(
            label, '${d['name'] ?? 'Stuk'}', 'Geen bestand: ${_reason(e)}'));
        d['_reported'] = true;
        // The source is gone, or this device is offline.
        if (e is! NoFile && ++_failedFiles >= 12) {
          stopped = 'De bron geeft geen bestanden meer.';
          _stop = true;
        }
        return;
      }
      // A store that takes no files ends the migration.
      _fileOf['${d['id']}'] = await _upload(r, file, _version(d));
      files++;
      bytes += file.bytes.length;
      _tell();
    });
  }

  /// What tells one version of a document's file from the next.
  static String _version(Map<String, Object?> d) =>
      '${d['sha256'] ?? d['original_url'] ?? d['download_url'] ?? d['file'] ?? d['id']}';

  Future<String> _upload(Resource doc, PickedFile file, String version) async {
    final store = c.store.files ??
        (throw StateError('Deze opslag kan geen bestanden bewaren'));
    final subject = await store.uploadFile(
        doc.subject, file.name, file.mimetype, file.bytes);
    final f = await c.store.getResource(subject);
    f.set(OmProp.documentUrl, version);
    if (doc.getLink(OmProp.file) case final before?) {
      f.set(OmProp.previousFile, LinkValue(before));
      f.set(OmProp.replacedAt, DateTime.now());
    }
    await f.save();
    c._all[subject] = f;
    doc.set(OmProp.file, LinkValue(subject));
    await doc.save();
    c._all[doc.subject] = doc;
    return subject;
  }

  // De controle.

  /// Reads everything back from the store, apart from what the import thinks
  /// it wrote, and compares it with what the source had.
  Future<void> _check() async {
    final all = <String, Resource>{};
    Future<void> walk(String parent, int depth) async {
      if (depth > 8) return;
      for (final s in await c._childrenOf(parent)) {
        final r = await c.store.getResourceOrNull(s, fresh: true);
        if (r == null || all.containsKey(s)) continue;
        all[s] = r;
        await walk(s, depth + 1);
      }
    }

    final council = await c.store.getResource(c.drives.council, fresh: true);
    final open = c.drives.council;
    final confidential = council.getLink(OmProp.confidentialDrive);
    for (final d in {
      ...c.myDrives,
      open,
      if (confidential != null) confidential,
      ...council.getLinks(OmProp.geheimDrives),
    }) {
      await walk(d, 0);
    }
    Secrecy levelOf(Resource r) {
      var at = r.subject;
      for (var n = 0; n < 10 && all[at] != null; n++) {
        at = all[at]!.getLink(Props.parent) ?? at;
      }
      return at == open
          ? Secrecy.openbaar
          : at == confidential
              ? Secrecy.besloten
              : Secrecy.geheim;
    }

    final byId = <String, Resource>{};
    final under = <String, List<Resource>>{};
    for (final r in all.values) {
      final at = r.getLink(OmProp.agendaItem) ?? r.getLink(Props.parent);
      if (at != null) (under[at] ??= []).add(r);
      final id = r.getString(OmProp.oriIdentifier);
      if (id == null || id.isEmpty) continue;
      byId[r.isA(OmClass.document) ? OriImporter.docKey(at ?? '', id) : id] = r;
    }
    int count(String at, String cls) =>
        (under[at] ?? const []).where((r) => r.isA(cls)).length;

    for (final kind in [
      'Vergaderingen', 'Agendapunten', 'Stukken', 'Bestanden', 'Moties', //
      'Stemmen', 'Opnames'
    ]) {
      counts[kind] = MigrationCount();
    }
    for (final plan in _expected) {
      final label = '${plan['_label']}';
      final meeting = byId['${plan['id']}'];
      void wrong(String what, String problem, {bool serious = true}) => problems
          .add(MigrationProblem(label, what, problem, serious: serious));

      /// Counts [r] as here, after comparing who may read it.
      bool found(String kind, String what, Resource? r, String? level) {
        counts[kind]!.source++;
        if (r == null) {
          wrong(what, 'Ontbreekt in OpenMeeting');
          return false;
        }
        counts[kind]!.here++;
        if (level != null) {
          final want = Secrecy.values.byName(level), now = levelOf(r);
          if (now.index < want.index) {
            _kept.contains(r.subject)
                ? wrong(what,
                    'Is ${want.name} in de bron, en hier door de griffie geopend',
                    serious: false)
                : wrong(what,
                    'Is ${want.name} in de bron, en hier voor meer mensen te lezen');
          } else if (now.index > want.index) {
            wrong(what, 'Is hier strenger afgeschermd dan in de bron',
                serious: false);
          }
        }
        return true;
      }

      void same(Resource r, String what, String prop, Object? want) {
        if (want == null || r.get(prop) == Value.of(want)) return;
        _kept.contains(r.subject)
            ? wrong(what, 'Hier gewijzigd door de griffie, zo gelaten',
                serious: false)
            : wrong(what, 'Wijkt af van de bron');
      }

      if (!found(
          'Vergaderingen', 'Vergadering', meeting, '${plan['_level']}')) {
        continue;
      }
      same(meeting!, 'Vergadering', Props.name, plan['name']);
      same(meeting, 'Vergadering', OmProp.startsAt,
          DateTime.parse('${plan['start_date']}'));

      final known = <String>{};
      void items(Object? list, String parent) {
        for (final i in _maps(list)) {
          final r = byId['${i['id']}'];
          final what = '${i['title']}';
          known.add('${i['id']}');
          if (found('Agendapunten', what, r, null)) {
            if (r!.getLink(Props.parent) != parent) {
              wrong(what, 'Staat op een andere plek op de agenda');
            }
            same(r, what, Props.name, i['title']);
            same(r, what, Props.sortOrder, i['order']);
          }
          items(i['agenda_items'], r?.subject ?? '');
        }
      }

      items(plan['agenda'], meeting.subject);
      for (final a in under[meeting.subject] ?? const <Resource>[]) {
        final id = a.getString(OmProp.oriIdentifier) ?? '';
        if (a.isA(OmClass.agendaItem) && id.isNotEmpty && !known.contains(id)) {
          wrong(a.getString(Props.name) ?? 'Agendapunt',
              'Staat niet meer in de bron',
              serious: false);
        }
      }

      final motions = _maps(plan['motions']).toSet();
      for (final (at, d) in _documents(plan, (id) => byId[id]?.subject)) {
        final what = '${d['name'] ?? 'Stuk'}';
        final r = byId[OriImporter.docKey(at, '${d['id']}')];
        final motion = motions.contains(d);
        if (!found(motion ? 'Moties' : 'Stukken', what, r, '${d['_level']}')) {
          continue;
        }
        if (motion) {
          final want = _maps(d['votes'])
              .where((v) =>
                  '${v['voter'] ?? ''}'.isNotEmpty &&
                  (v['option'] == 'voor' || v['option'] == 'tegen'))
              .length;
          final votes = [
            for (final v in under[r!.subject] ?? const <Resource>[])
              if (v.isA(OmClass.vote)) count(v.subject, OmClass.ballot)
          ].fold(0, (int a, b) => a + b);
          counts['Stemmen']!
            ..source += want
            ..here += math.min(votes, want);
          if (votes < want) {
            wrong(what, '$votes van de $want stemmen zijn hier');
          }
        }
        if (d['_text'] == true || !withFiles) continue;
        counts['Bestanden']!.source++;
        final f = all[r!.getLink(OmProp.file)];
        final kept = f == null ? null : await c.fileBytes(f.subject);
        if (f != null && kept?.length == FileInfo(f).size) {
          counts['Bestanden']!.here++;
        } else if (d['_reported'] != true) {
          wrong(what,
              f == null ? 'Geen bestand' : 'Het bestand is niet volledig');
        }
      }
      for (final rec in _maps(plan['recordings'])) {
        found('Opnames', '${rec['name'] ?? 'Opname'}', byId['${rec['id']}'],
            '${plan['_level']}');
      }
      _tell();
    }
  }

  static String _label(Map<String, Object?> json) {
    final at = DateTime.tryParse(
        '${json['start_date'] ?? json['sortDate']}'.replaceFirst(' ', 'T'));
    final name = SourceName.of(json).name;
    return at == null
        ? name
        : '${DateFormat('y-MM-dd').format(at.toLocal())} $name';
  }

  /// The report as a table, for a spreadsheet: the counts, then what needs a
  /// look.
  List<List<Object>> get rows => [
        const ['Vergadering', 'Onderdeel', 'Bevinding', 'Soort'],
        for (final MapEntry(:key, :value) in counts.entries)
          [
            'Totaal',
            key,
            '${value.here} van ${value.source}',
            value.here == value.source ? 'Klopt' : 'Fout',
          ],
        if (stopped != null) ['Totaal', 'Overzetten', stopped!, 'Fout'],
        for (final p in problems)
          [p.meeting, p.what, p.problem, p.serious ? 'Fout' : 'Ter info'],
      ];

  static List<Map<String, Object?>> _maps(Object? list) =>
      list is List ? list.whereType<Map<String, Object?>>().toList() : const [];

  /// Runs [job] for each of [items], [at] at a time.
  Future<void> _each<T>(
      List<T> items, int at, Future<void> Function(T) job) async {
    var next = 0;
    Future<void> worker() async {
      while (next < items.length && !_stop) {
        await job(items[next++]);
      }
    }

    await Future.wait([for (var i = 0; i < at; i++) worker()]);
  }
}
