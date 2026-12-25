import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:atomic_sync/atomic_sync.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import 'annotations.dart';
import 'file_text.dart';
import 'meldingen.dart';
import 'migration_source.dart';
import 'models.dart';
import 'ns.dart';
import 'obv.dart' show ObvLoader, oriIndex;
import 'ods_feed.dart';
import 'ori.dart';
import 'own_calendar.dart';
import 'rights.dart';
import 'templates.dart';
import 'version_map.dart';
import 'zgw.dart';

part 'agenda.dart';
part 'branding.dart';
part 'calendar_items.dart';
part 'clerk_log.dart';
part 'doc_versions.dart';
part 'dossiers.dart';
part 'follow_ups.dart';
part 'file_search.dart';
part 'linked_docs.dart';
part 'migration.dart';
part 'my_notes.dart';
part 'note_groups.dart';
part 'saved_docs.dart';
part 'people.dart';
part 'planning.dart';
part 'secrecy_register.dart';
part 'server_search.dart';
part 'voting_record.dart';
part 'zaak_link.dart';

/// Where a council's data lives: two drives with their own rights.
class CouncilDrives {
  const CouncilDrives({
    required this.council,
    required this.caucus,
    required this.me,
  });

  /// The municipality's drive: gremia, meetings, agendas, documents and
  /// votes. Readable by members.
  final String council;

  /// My caucus' (fractie) drive: comments on documents. Only its members can
  /// read it.
  final String caucus;

  /// My member card (a [Member]) in the council drive.
  final String me;
}

/// The resources by subject, and by what they are under or about: with years
/// of history, going through all of them for each agenda item is too slow.
class _Held extends MapBase<String, Resource> {
  final _map = <String, Resource>{};
  Map<String, List<Resource>>? _at, _about;

  /// Something in a resource changed, perhaps its place.
  void changed() => _at = _about = null;

  /// What is on [place]: under it, or in a drive of its own with a link to it.
  List<Resource> at(String place) =>
      (_at ??= _index([OmProp.agendaItem, Props.parent]))[place] ?? const [];

  List<Resource> about(String subject) =>
      (_about ??= _index([OmProp.about]))[subject] ?? const [];

  Map<String, List<Resource>> _index(List<String> props) {
    final out = <String, List<Resource>>{};
    for (final r in _map.values) {
      for (final p in props) {
        final to = r.getLink(p);
        if (to == null) continue;
        (out[to] ??= []).add(r);
        break;
      }
    }
    return out;
  }

  @override
  Resource? operator [](Object? key) => _map[key];
  @override
  void operator []=(String key, Resource value) {
    _map[key] = value;
    changed();
  }

  @override
  Resource? remove(Object? key) {
    changed();
    return _map.remove(key);
  }

  @override
  void clear() {
    changed();
    _map.clear();
  }

  @override
  Iterable<String> get keys => _map.keys;
  @override
  Iterable<Resource> get values => _map.values;
  @override
  int get length => _map.length;
  @override
  bool containsKey(Object? key) => _map.containsKey(key);
}

/// Everything a member can see, kept in memory and live: the resources of the
/// [CouncilDrives], refreshed on every store event.
///
/// A council is a few thousand resources a year, so v1 holds them all. The
/// screens read from here synchronously and rebuild on [notifyListeners].
/// Every write is one signed Atomic commit through [store].
class Council extends ChangeNotifier {
  Council(this.store, this.drives,
      {this.writing, this.readText, this.readsScans});

  final Store store;
  final CouncilDrives drives;

  /// Where documents written together are made and edited; null where the
  /// app has no editor (the web demo, tests without one).
  final CoWriting? writing;

  /// Reads the text of an uploaded file, to search in; null where files are
  /// not read (most tests).
  final FileTextReader? readText;

  /// Whether [readText] reads scans on this device.
  final Future<bool> Function()? readsScans;

  /// How many imported documents still wait for their text, while
  /// [FileSearch.loadImportedText] runs.
  int textsToLoad = 0;

  /// The text of each file as it was last searched.
  final _texts = <String, _FileText>{};

  final _Held _all = _Held();

  /// The drive for besloten and geheim documents, made on first use.
  String? _confidential;

  /// The drive for meetings that are not published, made on first use. Null
  /// for who may not read it: anyone but the clerks.
  String? _concepts;

  /// My own drive for personal annotations, made on first use.
  String? _notes;

  /// The drives of the geheim gremia I am in (from my member card). Each
  /// holds its gremium, meetings, agendas, documents and comments, and only
  /// its members can read it: for anyone else the gremium does not exist.
  Set<String> _secret = {};

  /// The drives of the [NoteGroup]s I am in, and those I asked the server for.
  Set<String> _groups = {};
  final _askedGroups = <String>{};

  /// The Atomic server the council lives on, when it is on one.
  String? server;

  /// Keeps the publication feed in line while a clerk has the app open.
  PublicationKeeper? publication;

  /// Starts syncing a drive that came up after [load]; null where the app has
  /// no server.
  Future<void> Function(String drive)? followDrive;
  bool _loaded = false;
  bool _disposed = false;

  /// Every comment I can read, oldest first: Atomic comments in the drives
  /// this store holds plus old `Opmerking` resources.
  List<Remark> _remarks = const [];
  Timer? _remarksTimer;
  bool get loaded => _loaded;

  /// My notifications (what I follow, mail, the Inbox); null where the app
  /// has no own drive of mine (the web demo).
  Meldingen? meldingen;

  /// My meetings in my own calendar app; null without a server.
  OwnCalendar? ownCalendar;

  /// The drives besides the council's where meetings I read can be: the
  /// besloten one, my fractie's and those of closed gremia and meetings.
  Set<String> get closedDrives => {
        if (_confidential != null) _confidential!,
        drives.caucus,
        ..._secret,
        for (final g in isClerk ? gremia : myGremia)
          if (g.drive != null && g.drive != drives.council) g.drive!,
      };

  /// My claim, where what I sign up for is kept.
  String? get myClaimSubject => _myClaim?.subject;

  /// The council drives I read, which my notification topics follow: the
  /// council's, the confidential one and those of my geheime gremia.
  List<String> get followDrives => [
        drives.council,
        if (_confidential != null) _confidential!,
        ..._secret,
        ..._groups,
      ];

  /// Loads the drives and starts following changes.
  Future<void> load() async {
    final council = await store.getResourceOrNull(drives.council);
    _confidential = council?.getLink(OmProp.confidentialDrive);
    final me = await store.getResourceOrNull(drives.me);
    _notes = me?.getLink(OmProp.notesDrive);
    _concepts = await _readableConcepts(
        council, me?.getLink(OmProp.agent) ?? drives.me);
    _secret = {...?me?.getLinks(OmProp.secretDrives)};
    for (final drive in [
      drives.council,
      drives.caucus,
      if (_confidential != null) _confidential!,
      if (_concepts != null) _concepts!,
      if (_notes != null) _notes!,
      ..._secret,
    ]) {
      // The drive itself too: the council's carries its name and the
      // clerk's templates folder.
      final r = await store.getResourceOrNull(drive);
      if (r != null) _all[drive] = r;
      await _walk(drive, 0);
    }
    await _findNotes(_myClaim);
    await _findGroups();
    await _readRemarks();
    _loaded = true;
    _notify();
    unawaited(_follow());
    unawaited(_migrateLegacy().then((_) => _migrateNotes()));
    // The clerk keeps every drive's lists in line with the member cards.
    if (isClerk) {
      unawaited(applyRights());
      unawaited(readMissingText());
    }
  }

  /// Everything directly under [parent]: a folder of meetings or the besloten
  /// drive holds more than the thousand a store gives by default.
  Future<List<String>> _childrenOf(String parent) =>
      store.backend.childSubjects(parent, limit: 1000000);

  Future<void> _walk(String parent, int depth) async {
    if (depth > 6) return;
    for (final subject in await _childrenOf(parent)) {
      final r = await store.getResourceOrNull(subject);
      if (r == null) continue;
      _all[subject] = r;
      await _walk(subject, depth + 1);
    }
  }

  Future<void> _follow() async {
    while (!_disposed) {
      final StoreEvent event;
      try {
        event =
            await store.backend.waitForStoreEvent(const Duration(seconds: 30));
      } catch (e) {
        debugPrint('[council] events stopped: $e');
        return;
      }
      if (_disposed) return;
      switch (event.kind) {
        case ResourceEventKind.timeout:
          continue;
        case ResourceEventKind.destroyed:
          _scheduleRemarks();
          if (_all.remove(event.subject) != null) _notify();
        case ResourceEventKind.changed:
          _scheduleRemarks();
          final r = await store.getResourceOrNull(event.subject, fresh: true);
          if (_askedGroups.contains(event.subject) &&
              !_groups.contains(event.subject)) {
            unawaited(_findGroups().then((_) => _notify()));
          }
          if (r != null && (_inScope(r) || _isMyDrive(event.subject))) {
            final arrived = !_all.containsKey(event.subject);
            _all[event.subject] = r;
            // What is below something that moved in here may be here already.
            // Not awaited: events are only heard while waiting for one.
            if (arrived) {
              unawaited(_walk(event.subject, 0).then((_) => _notify()));
            }
            if (event.subject == drives.council) unawaited(_followDrives(r));
            if (r.isA(OmClass.claim) && isClerk) {
              unawaited(applyRights());
            }
            if (r.isA(OmClass.claim) || r.isA(OmClass.member)) {
              unawaited(_findGroups().then((_) => _notify()));
            }
            if (event.subject == drives.me) await _followSecret(r);
            if (event.subject == _myClaim?.subject) await _findNotes(r);
            _notify();
          } else if (r != null && _all.containsKey(event.subject)) {
            // Moved to a drive I do not hold, such as an agenda the clerk
            // took back.
            _forget(event.subject);
            _notify();
          }
      }
    }
  }

  /// Drops [subject] and everything below it from memory.
  void _forget(String subject) {
    final gone = {subject};
    for (var grew = true; grew;) {
      grew = false;
      for (final r in _all.values) {
        if (gone.contains(r.getLink(Props.parent)) && gone.add(r.subject)) {
          grew = true;
        }
      }
    }
    gone.forEach(_all.remove);
  }

  /// The council got a drive after I started: the first besloten document,
  /// or for a clerk the first concept. Load it.
  Future<void> _followDrives(Resource council) async {
    final confidential = council.getLink(OmProp.confidentialDrive);
    if (confidential != null && confidential != _confidential) {
      _confidential = confidential;
      await _walk(confidential, 0);
      _follows(confidential);
      unawaited(meldingen?.followNewDrives());
      unawaited(ownCalendar?.refresh());
    }
    final concepts = await _readableConcepts(council, me.agent);
    if (concepts != null && concepts != _concepts) {
      _concepts = concepts;
      await _walk(concepts, 0);
      _follows(concepts);
    }
    _notify();
  }

  /// The concept drive of [council] when [agent] is on its read list, so one
  /// shared device (the demo) keeps concepts from members like a server does.
  Future<String?> _readableConcepts(Resource? council, String agent) async {
    final drive = council?.getLink(OmProp.conceptDrive);
    if (drive == null) return null;
    final r = await store.getResourceOrNull(drive);
    if (r == null || !r.getLinks(Props.read).contains(agent)) return null;
    _all[drive] = r;
    return drive;
  }

  bool _inScope(Resource r) {
    var parent = r.getLink(Props.parent);
    for (var i = 0; i < 8 && parent != null; i++) {
      if (_isMyDrive(parent)) return true;
      parent = _all[parent]?.getLink(Props.parent);
    }
    return false;
  }

  /// The drives this member's app holds: the council's, the fractie's, the
  /// besloten one, my annotations and the geheim ones on my card.
  List<String> get myDrives => [
        drives.council,
        drives.caucus,
        if (_confidential != null) _confidential!,
        if (_concepts != null) _concepts!,
        if (_notes != null) _notes!,
        ..._secret,
        ..._groups,
      ];

  bool _isMyDrive(String drive) =>
      drive == drives.council ||
      drive == drives.caucus ||
      drive == _confidential ||
      drive == _concepts ||
      drive == _notes ||
      _secret.contains(drive) ||
      _groups.contains(drive);

  /// My card lists the drives of my geheim gremia: load one I was added to,
  /// forget one I was taken out of.
  Future<void> _followSecret(Resource me) async {
    final now = {...me.getLinks(OmProp.secretDrives)};
    final added = now.difference(_secret);
    final gone = _secret.difference(now);
    _secret = now;
    for (final d in added) {
      await _walk(d, 0);
      _follows(d);
    }
    if (added.isNotEmpty) unawaited(meldingen?.followNewDrives());
    if (added.isNotEmpty || gone.isNotEmpty) {
      unawaited(ownCalendar?.refresh());
    }
    if (gone.isNotEmpty) {
      _all.removeWhere((s, r) => !_inScope(r) && s != drives.me);
    }
  }

  /// The drive [subject] lives in: the end of its parent chain.
  String? driveOf(String? subject) {
    var at = subject;
    for (var i = 0; i < 10 && at != null; i++) {
      if (_isMyDrive(at)) return at;
      final r = _all[at];
      if (r == null) return null;
      at = r.getLink(Props.parent) ?? r.getLink(OmProp.agendaItem);
    }
    return null;
  }

  /// The geheim gremium [subject] belongs to (the gremium itself, or a
  /// meeting, agenda item, document or vote in its drive), else null.
  Gremium? secretGremiumOf(String? subject) {
    final g = gremium(subject);
    if (g != null && g.secret) return g;
    var drive = driveOf(subject);
    if (drive == null) {
      // A vote or annotation links to what it is about.
      final about = _all[subject]?.getLink(OmProp.about);
      if (about != null && about != subject) drive = driveOf(about);
    }
    if (drive == null || !_secret.contains(drive)) return null;
    for (final g in gremia) {
      if (g.drive == drive) return g;
    }
    return null;
  }

  /// While a [Migration] writes thousands of resources, the screens hear of
  /// it once in a while.
  bool _quiet = false;
  Timer? _later;

  void _notify() {
    if (_disposed) return;
    _merged = null;
    _all.changed();
    if (_quiet) {
      _later ??= Timer(const Duration(seconds: 2), () {
        _later = null;
        if (_disposed) return;
        _adoptCallRecordings();
        notifyListeners();
      });
      return;
    }
    _adoptCallRecordings();
    notifyListeners();
  }

  /// Recordings of the shared call, kept on the meeting (see
  /// [AtomicNs.meetingRecordings]), become recordings of that meeting: a
  /// recording resource is made for each file that has none yet. Two
  /// devices may both make one; [recordings] shows one per file.
  void _adoptCallRecordings() {
    for (final m in _of(AtomicNs.meeting).toList()) {
      for (final entry in _callRecordings(m)) {
        final url = entry['mediaUrl'] as String;
        if (_adopting.contains(url)) continue;
        final has = _all.values.any((r) =>
            r.isA(OmClass.recording) &&
            r.getLink(Props.parent) == m.subject &&
            r.getString(OmProp.mediaUrl) == url);
        if (has) continue;
        _adopting.add(url);
        final started = entry['startedAt'], ended = entry['endedAt'];
        unawaited(_create(m.subject, OmClass.recording, {
          Props.name: 'Opname',
          OmProp.mediaType: 'video',
          OmProp.mediaUrl: url,
          if (entry['transcriptUrl'] case final String t when t.isNotEmpty)
            OmProp.transcriptUrl: t,
          if (started is num && ended is num && ended > started)
            OmProp.durationSeconds: ((ended - started) / 1000).round(),
        }).whenComplete(() => _adopting.remove(url)));
      }
    }
  }

  final _adopting = <String>{};

  static List<Map<String, Object?>> _callRecordings(Resource meeting) {
    Object? data;
    try {
      data = switch (meeting.get(AtomicNs.meetingRecordings)) {
        JsonValue(:final json) => jsonDecode(json),
        StringValue(:final value) => jsonDecode(value),
        _ => null,
      };
    } on FormatException {
      return const [];
    }
    return [
      if (data is List)
        for (final e in data)
          if (e is Map && e['mediaUrl'] is String) e.cast<String, Object?>(),
    ];
  }

  @override
  void dispose() {
    _disposed = true;
    _remarksTimer?.cancel();
    _later?.cancel();
    meldingen?.dispose();
    ownCalendar?.dispose();
    publication?.dispose();
    super.dispose();
  }

  // Reading.

  Iterable<Resource> _of(String cls) => _all.values.where((r) => r.isA(cls));

  List<T> _sorted<T extends View>(Iterable<T> views) =>
      views.toList()..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

  /// Every resource of the drives, for an index such as `oriIndex`.
  Iterable<Resource> get all => _all.values;

  /// The resource [subject], or for an agenda item that was merged into
  /// another ([mergeItem]) the item it is part of now.
  Resource? resource(String? subject) =>
      subject == null ? null : _all[subject] ?? _all[current(subject)];

  /// See [current]; rebuilt after a change.
  Map<String, String>? _merged;

  final _members = <String, Member>{};
  Member? member(String? subject) {
    if (subject == null) return null;
    final r = _all[subject];
    if (r == null) return null;
    final cached = _members[subject];
    if (cached != null && identical(cached.r, r)) return cached;
    return _members[subject] = Member(r);
  }

  Member get me => member(drives.me)!;

  List<Gremium> get gremia => _sorted(_of(OmClass.gremium).map(Gremium.new));

  Gremium? gremium(String? subject) {
    final r = resource(subject);
    // The class matters: a geheim agenda item is no geheim gremium.
    return r == null || !r.isA(OmClass.gremium) ? null : Gremium(r);
  }

  /// The gremia I am a member of.
  List<Gremium> get myGremia =>
      gremia.where((g) => g.members.contains(drives.me)).toList();

  /// The published meetings. The clerk's concepts are in [concepts], so a
  /// screen or export never shows one by accident.
  List<Meeting> get meetings => [
        for (final m in _meetings)
          if (!isConcept(m.subject)) m
      ];

  /// The meetings the clerk is preparing: not visible to the council yet.
  List<Meeting> get concepts => [
        for (final m in _meetings)
          if (isConcept(m.subject)) m
      ];

  List<Meeting> get _meetings => _of(AtomicNs.meeting).map(Meeting.new).toList()
    ..sort((a, b) => a.startsAt.compareTo(b.startsAt));

  /// Whether [subject] is, or is part of, a meeting not published yet.
  bool isConcept(String? subject) =>
      _concepts != null && driveOf(subject) == _concepts;

  /// Meetings of the gremia I am in, and those I was added to.
  List<Meeting> get myMeetings {
    final mine = myGremia.map((g) => g.subject).toSet();
    return meetings
        .where((m) =>
            mine.contains(m.gremium) || m.participants.contains(drives.me))
        .toList();
  }

  /// The meeting that is on or comes first after [now], of mine or of [all].
  /// Without an end time a meeting counts as on for three hours.
  Meeting? nextMeeting(DateTime now, {bool all = false}) => (all
          ? meetings
          : myMeetings)
      .where((m) =>
          m.kind == CalendarKind.vergadering &&
          m.state == MeetingState.planned &&
          (m.endsAt ?? m.startsAt.add(const Duration(hours: 3))).isAfter(now))
      .firstOrNull;

  Meeting? meeting(String? subject) {
    final r = resource(subject);
    return r == null || !r.isA(AtomicNs.meeting) ? null : Meeting(r);
  }

  /// The agenda of [meeting] in order. Sub-items (ODS `subagendapunten`, an
  /// Agendapunt under an Agendapunt) follow their main item.
  List<AgendaItem> agenda(String meeting) {
    List<AgendaItem> under(String parent, int depth) {
      if (depth > 3) return const [];
      final items = _sorted(_all
          .at(parent)
          .where((r) =>
              r.isA(OmClass.agendaItem) && r.getLink(Props.parent) == parent)
          .map(AgendaItem.new));
      return [
        for (final i in items) ...[i, ...under(i.subject, depth + 1)]
      ];
    }

    return under(meeting, 0);
  }

  /// The meeting [item] is on, also for a sub-item.
  Meeting? meetingOf(AgendaItem item) {
    var parent = item.parent;
    for (var i = 0; i < 4 && parent != null; i++) {
      final m = meeting(parent);
      if (m != null) return m;
      parent = resource(parent)?.getLink(Props.parent);
    }
    return null;
  }

  AgendaItem? item(String? subject) {
    final r = resource(subject);
    return r == null || !r.isA(OmClass.agendaItem) ? null : AgendaItem(r);
  }

  /// The documents of [item]: the ones under it, and the besloten or geheim
  /// ones in the confidential drive that link to it.
  /// [item] can also be a meeting: the documents that are not on its agenda.
  ///
  /// What the clerk holds back on a published agenda is only there [withHeld],
  /// so no list or export shows it by accident. Those of another agenda that
  /// are also on this one ([linkDoc]) come last, unless [linked] is false.
  List<Doc> docs(String item, {bool withHeld = false, bool linked = true}) {
    final all = withHeld || isConcept(item);
    return [
      ..._sorted(_all
          .at(item)
          .where((r) => r.isA(OmClass.document) && _placeOf(r) == item)
          .map(Doc.new)
          .where((d) => all || !d.heldBack)),
      if (linked) ..._linkedDocs(item),
    ];
  }

  String? _placeOf(Resource doc) =>
      doc.getLink(OmProp.agendaItem) ?? doc.getLink(Props.parent);

  /// Every document of [meeting]: its own and those on its agenda.
  List<Doc> meetingDocs(String meeting,
          {bool withHeld = false, bool linked = true}) =>
      [
        ...docs(meeting, withHeld: withHeld, linked: linked),
        for (final i in agenda(meeting))
          ...docs(i.subject, withHeld: withHeld, linked: linked),
      ];

  /// The meeting [doc] belongs to, on its agenda or not.
  Meeting? meetingOfDoc(Doc doc) {
    final i = item(doc.agendaItem);
    return i == null ? meeting(doc.agendaItem) : meetingOf(i);
  }

  /// The secrecy that applies to [doc]: its own, or its item's when that is
  /// stricter (a document on a besloten item is besloten).
  Secrecy secrecyOfDoc(Doc doc) {
    if (secretGremiumOf(doc.subject) != null) return Secrecy.geheim;
    return stricter(doc.secrecy, _secrecyAt(doc.agendaItem));
  }

  /// The secrecy a document gets from [subject], an agenda item or a meeting.
  Secrecy _secrecyAt(String? subject) {
    final i = item(subject), m = meeting(subject);
    return i != null
        ? secrecyOfItem(i)
        : m != null
            ? secrecyOfMeeting(m)
            : Secrecy.openbaar;
  }

  /// The secrecy of [item]: the strictest of its own, that of the item it is
  /// under and that of its meeting.
  Secrecy secrecyOfItem(AgendaItem item) {
    var level = item.secrecy;
    var at = item;
    for (var i = 0; i < 4; i++) {
      final up = this.item(at.parent);
      if (up == null) break;
      level = stricter(level, up.secrecy);
      at = up;
    }
    final m = meeting(at.parent);
    return m == null ? level : stricter(level, secrecyOfMeeting(m));
  }

  /// The secrecy of [meeting]: geheim for one of a geheim gremium, at least
  /// besloten for one of a fractie, else what the clerk chose.
  Secrecy secrecyOfMeeting(Meeting meeting) {
    final g = gremium(meeting.gremium);
    if (g != null && g.secret) return Secrecy.geheim;
    return g?.kind == GremiumKind.fractie
        ? stricter(Secrecy.besloten, meeting.secrecy)
        : meeting.secrecy;
  }

  /// Whether the whole meeting of [subject] is geheim, so there is nothing
  /// to choose per item or document.
  bool inSecretMeeting(String subject) {
    final r = resource(subject);
    final m = r == null ? null : _meetingFor(r);
    return m != null && secrecyOfMeeting(m) == Secrecy.geheim;
  }

  /// Whether [meeting] may have a call: only an openbaar one. A call is open
  /// to whoever knows the meeting, as its rights are not checked yet, so a
  /// fractie (besloten) or a geheim gremium stays out.
  bool callable(Meeting meeting) {
    if (isConcept(meeting.subject)) return false;
    return secrecyOfMeeting(meeting) == Secrecy.openbaar;
  }

  /// Whether [r] may leave the council: openbaar itself and, for a document,
  /// on an openbaar item. ORI export and anything public use this.
  bool isPublic(Resource r) {
    if (secretGremiumOf(r.subject) != null) return false;
    if (isConcept(r.subject)) return false;
    if (r.isA(OmClass.document)) {
      return secrecyOfDoc(Doc(r)) == Secrecy.openbaar;
    }
    if (r.isA(OmClass.commitment)) {
      final at = item(r.getLink(Props.parent));
      return at != null && isPublic(at.r);
    }
    if (r.isA(OmClass.agendaItem)) {
      return secrecyOfItem(AgendaItem(r)) == Secrecy.openbaar;
    }
    if (r.isA(AtomicNs.meeting)) {
      return secrecyOfMeeting(Meeting(r)) == Secrecy.openbaar;
    }
    return true;
  }

  final _recordings = <String, Recording>{};

  /// The recordings of [meeting]: video or audio, with chapters and
  /// transcript.
  /// One per file: a recording of the call made on two devices shows once,
  /// the one with the clerk's markers first.
  List<Recording> recordings(String meeting) {
    final out = <String, Recording>{};
    for (final r in _all.at(meeting)) {
      if (!r.isA(OmClass.recording) || r.getLink(Props.parent) != meeting) {
        continue;
      }
      final rec = _recording(r);
      final key = rec.mediaUrl.isNotEmpty ? rec.mediaUrl : r.subject;
      final had = out[key];
      int marks(Recording x) => x.chapters.length + x.speakers.length;
      if (had == null ||
          marks(rec) > marks(had) ||
          (marks(rec) == marks(had) && r.subject.compareTo(had.subject) < 0)) {
        out[key] = rec;
      }
    }
    return out.values.toList();
  }

  Recording _recording(Resource r) {
    final cached = _recordings[r.subject];
    if (cached != null && identical(cached.r, r)) return cached;
    return _recordings[r.subject] = Recording(r);
  }

  /// Where [item] is discussed in a recording of its meeting: the recording
  /// and the chapter. Null when no chapter points to it.
  (Recording, Chapter)? recordingOf(AgendaItem item) {
    final m = meetingOf(item);
    if (m == null) return null;
    final ori = item.text(OmProp.oriIdentifier);
    for (final rec in recordings(m.subject)) {
      for (final ch in rec.chapters) {
        if ((ch.item != null && current(ch.item!) == item.subject) ||
            (ori.isNotEmpty && ch.ori == ori)) {
          return (rec, ch);
        }
      }
    }
    return null;
  }

  /// What was said, matching [query] (the [SearchQuery] syntax): per
  /// transcript segment, newest meeting first.
  List<(Recording, Segment)> searchSpoken(String query,
      [SearchFilter filter = const SearchFilter(), int limit = 50]) {
    final q = SearchQuery.parse(query);
    if (q.isEmpty) return const [];
    if (filter.types.isNotEmpty &&
        !filter.types.contains(SearchType.gesproken)) {
      return const [];
    }
    if (filter.kinds.isNotEmpty) return const [];
    final out = <(Recording, Segment, DateTime)>[];
    for (final r in _of(OmClass.recording)) {
      final rec = _recording(r);
      final m = meeting(rec.parent);
      final at = m?.startsAt ?? DateTime(2000);
      if (!_inFilter(m, at, filter)) continue;
      for (final s in rec.segments) {
        if (q.matches(s.text)) out.add((rec, s, at));
      }
    }
    out.sort((a, b) {
      final byDate = b.$3.compareTo(a.$3);
      return byDate != 0 ? byDate : a.$2.start.compareTo(b.$2.start);
    });
    return [for (final h in out.take(limit)) (h.$1, h.$2)];
  }

  /// Where in the recordings someone spoke or an agenda item was discussed,
  /// newest meeting first. Words can be from the speaker, their party, the
  /// agenda item and the meeting together: "de Vries begroting".
  List<Moment> searchMoments(String query,
      [SearchFilter filter = const SearchFilter(), int limit = 50]) {
    final q = SearchQuery.parse(query);
    if (q.isEmpty || filter.kinds.isNotEmpty) return const [];
    if (filter.types.isNotEmpty &&
        !filter.types.contains(SearchType.gesproken)) {
      return const [];
    }
    final out = <(Moment, DateTime)>[];
    for (final r in _of(OmClass.recording)) {
      final rec = _recording(r);
      final m = meeting(rec.parent);
      final at = m?.startsAt ?? DateTime(2000);
      if (!_inFilter(m, at, filter)) continue;
      final where = m?.name ?? '';
      for (final ch in rec.chapters) {
        // Not on the name of the meeting alone: that is every chapter.
        if (q.matches('${ch.title}\n$where') && !q.matches(where)) {
          out.add((Moment(rec, ch.start, chapter: ch), at));
        }
      }
      for (final s in rec.speakers) {
        final ch = rec.chapterAt(s.start);
        final around = '${ch?.title ?? ''}\n$where';
        final who = '${s.name}\n${member(s.member)?.party ?? ''}';
        if (q.matches('$who\n$around') && !q.matches(around)) {
          out.add((Moment(rec, s.start, chapter: ch, speaker: s), at));
        }
      }
    }
    out.sort((a, b) {
      final byDate = b.$2.compareTo(a.$2);
      return byDate != 0 ? byDate : a.$1.start.compareTo(b.$1.start);
    });
    return [for (final h in out.take(limit)) h.$1];
  }

  bool _inFilter(Meeting? m, DateTime at, SearchFilter f) =>
      (f.gremium == null || m?.gremium == f.gremium) &&
      (f.from == null || !at.isBefore(f.from!)) &&
      (f.to == null || at.isBefore(f.to!.add(const Duration(days: 1))));

  Doc? doc(String? subject) {
    final r = resource(subject);
    return r == null || !r.isA(OmClass.document) ? null : Doc(r);
  }

  /// The votes on [doc], oldest first.
  List<Vote> votes(String doc) => _all
      .about(doc)
      .where((r) => r.isA(OmClass.vote) && r.getLink(OmProp.about) == doc)
      .map(Vote.new)
      .toList()
    ..sort((a, b) =>
        (a.openedAt ?? DateTime(2000)).compareTo(b.openedAt ?? DateTime(2000)));

  List<Ballot> ballots(String vote) => _all
      .at(vote)
      .where((r) => r.isA(OmClass.ballot) && r.getLink(Props.parent) == vote)
      .map(Ballot.new)
      .toList();

  Ballot? myBallot(String vote) {
    for (final b in ballots(vote)) {
      if (b.voter == drives.me) return b;
    }
    return null;
  }

  Map<Choice, int> tally(String vote) {
    final t = {for (final c in Choice.values) c: 0};
    for (final b in ballots(vote)) {
      final c = b.choice;
      if (c != null) t[c] = t[c]! + 1;
    }
    return t;
  }

  // Comments (reacties) on anything.

  /// The comments on [about], oldest first.
  List<Remark> remarks(String about) => [
        for (final r in _remarks)
          if (current(r.about) == about) r
      ];

  /// How many comments [about] has.
  int remarkCount(String about) =>
      _remarks.where((r) => current(r.about) == about).length;

  /// The comments on any of [abouts].
  int remarkCountIn(Iterable<String> abouts) {
    final set = abouts.toSet();
    return _remarks.where((r) => set.contains(current(r.about))).length;
  }

  Remark? remark(String? id) {
    if (id == null) return null;
    for (final r in _remarks) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// Comments by others addressed to me, newest first: they mention me or
  /// answer one of mine.
  List<Remark> get forMe {
    final mineIds = {
      for (final r in _remarks)
        if (r.mine) r.id
    };
    final me = {drives.me, this.me.agent};
    return [
      for (final r in _remarks.reversed)
        if (!r.mine &&
            (r.mentions.any(me.contains) || mineIds.contains(r.replyTo)))
          r
    ];
  }

  /// The member whose agent is [agent] (or whose card is [agent]).
  Member? memberByAgent(String? agent) {
    if (agent == null) return null;
    final direct = member(agent);
    if (direct != null) return direct;
    for (final r in _of(OmClass.member)) {
      final m = Member(r);
      if (m.agent == agent) return member(m.subject);
    }
    return null;
  }

  /// Whether [m] can read a comment in [channel] on [about].
  bool canRead(Member m, Channel channel, {String? about}) => switch (channel) {
        Channel.raad => true,
        Channel.fractie => m.party == me.party,
        Channel.prive => m.subject == drives.me,
        Channel.commissie =>
          secretGremiumOf(about)?.members.contains(m.subject) ?? false,
        Channel.groep => false,
      };

  /// [canRead] for [to], which may be a group.
  bool canReadIn(Member m, Audience to, {String? about}) => to.group == null
      ? canRead(m, to.channel, about: about)
      : _all[to.group]?.getLinks(OmProp.members).contains(m.subject) ?? false;

  /// The channels a comment on [about] can go to. On what a geheim gremium
  /// discusses only the gremium itself and Privé: a comment in the caucus or
  /// council drive would tell non-members what is on its agenda. On a concept
  /// or anything geheim only Privé, for the same reason, and on what is
  /// besloten not the council drive, which others read too.
  List<Channel> channelsFor(String about) {
    if (isConcept(about)) return const [Channel.prive];
    if (secretGremiumOf(about) != null) {
      return const [Channel.commissie, Channel.prive];
    }
    return switch (_secrecyOf(about)) {
      Secrecy.openbaar => const [Channel.fractie, Channel.prive, Channel.raad],
      Secrecy.besloten => const [Channel.fractie, Channel.prive],
      Secrecy.geheim => const [Channel.prive],
    };
  }

  /// How secret [about] is.
  Secrecy _secrecyOf(String about) {
    final r = resource(about);
    return r == null
        ? Secrecy.openbaar
        : r.isA(OmClass.document)
            ? secrecyOfDoc(Doc(r))
            : r.isA(OmClass.agendaItem)
                ? secrecyOfItem(AgendaItem(r))
                : r.isA(AtomicNs.meeting)
                    ? secrecyOfMeeting(Meeting(r))
                    : Secrecy.openbaar;
  }

  /// Where a new comment on [about] goes unless the member picks another.
  Channel defaultChannel(String about) => channelsFor(about).first;

  Audience _audienceOf(String drive) => _groups.contains(drive)
      ? Audience.group(drive)
      : Audience(drive == drives.council
          ? Channel.raad
          : drive == _notes
              ? Channel.prive
              : _secret.contains(drive)
                  ? Channel.commissie
                  : Channel.fractie);

  Future<String> _driveFor(Audience to, String about) async =>
      switch (to.channel) {
        Channel.fractie => drives.caucus,
        Channel.raad => drives.council,
        Channel.prive => await _notesDrive(),
        Channel.commissie => secretGremiumOf(about)?.drive ??
            (throw StateError('$about hoort niet bij een geheime commissie')),
        Channel.groep => to.group!,
      };

  void _scheduleRemarks() {
    _remarksTimer?.cancel();
    _remarksTimer = Timer(const Duration(milliseconds: 250), () async {
      if (_disposed) return;
      await _readRemarks();
      _notify();
    });
  }

  Future<void> _readRemarks() async {
    final out = <Remark>[];
    final comments = store.comments;
    if (comments != null) {
      try {
        for (final c in await comments.readComments()) {
          // Only comments in drives I hold. Rights already keep the others
          // away on a real node; on one shared device (the demo) this does.
          if (c.drive.isNotEmpty && !_isMyDrive(c.drive)) continue;
          final who = memberByAgent(c.author);
          out.add(Remark(
            id: c.id,
            about: c.about,
            author: c.author,
            member: who,
            mine: c.mine || who?.subject == drives.me,
            text: c.text,
            at: c.createdAt,
            to: _audienceOf(c.drive),
            replyTo: c.replyTo,
            editedAt: c.editedAt,
            mentions: c.mentions,
            spot: PdfSpot.parse(c.anchor),
          ));
        }
      } catch (e) {
        debugPrint('[council] comments: $e');
      }
    }
    for (final r in _of(OmClass.comment)) {
      final old = LegacyComment(r);
      final about = old.about;
      if (about == null) continue;
      out.add(Remark(
        id: r.subject,
        about: about,
        author: old.author ?? '',
        member: member(old.author),
        mine: old.author == drives.me,
        text: old.body,
        at: old.postedAt,
        to: Audience.fractie,
        mentions: Comment.mentionsIn(old.body),
        legacy: true,
      ));
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    _remarks = out;
  }

  /// My old `Opmerking` resources become Atomic comments in the caucus drive,
  /// with their text and order; others migrate theirs on their own device.
  Future<void> _migrateLegacy() async {
    final comments = store.comments;
    if (comments == null) return;
    final mine = [
      for (final r in _of(OmClass.comment))
        if (r.getLink(OmProp.author) == drives.me) LegacyComment(r)
    ]..sort((a, b) => a.postedAt.compareTo(b.postedAt));
    if (mine.isEmpty) return;
    for (final old in mine) {
      final about = old.about;
      if (about == null || old.body.trim().isEmpty) continue;
      try {
        await comments.postComment(about, old.body, drive: drives.caucus);
        await old.r.destroy();
        _all.remove(old.subject);
      } catch (e) {
        debugPrint('[council] migrating ${old.subject}: $e');
        return;
      }
    }
    await _readRemarks();
    _notify();
  }

  /// My notes on PDFs, once text strokes on my annotation canvases, become
  /// comments placed at the same spot: personal ones privé, shared ones in
  /// the channel the canvas was shared in. Others migrate theirs on their own
  /// device; until then their notes still show from their canvas.
  Future<void> _migrateNotes() async {
    if (store.comments == null || store.lists == null) return;
    var moved = false;
    for (final r in _of(CanvasNs.canvas).toList()) {
      if (r.getLink(OmProp.author) != drives.me) continue;
      final about = r.getLink(OmProp.about);
      if (about == null) continue;
      final a = Annotations(r, to: _audienceOf(r.getLink(Props.parent) ?? ''));
      final strokes =
          (r.getJson(CanvasNs.strokeData) as List?) ?? const <Object?>[];
      final notes = <int>[];
      for (final (i, json) in strokes.indexed) {
        final note = CanvasStroke.fromJson(json);
        if (note == null || !note.isNote || (note.text ?? '').trim().isEmpty) {
          continue;
        }
        try {
          await store.comments!.postComment(about, note.text!,
              drive: await _driveFor(a.to, about),
              anchor: PdfSpot(a.page, note.path.first.dx, note.path.first.dy)
                  .anchor);
          notes.add(i);
        } catch (e) {
          debugPrint('[council] note to comment on ${r.subject}: $e');
        }
      }
      if (notes.isEmpty) continue;
      try {
        await r.editList(CanvasNs.strokeData, delete: notes);
        moved = true;
      } catch (e) {
        debugPrint('[council] removing moved notes from ${r.subject}: $e');
      }
    }
    if (!moved) return;
    await _readRemarks();
    _notify();
  }

  /// Comment [text] (with mention markup) on [about] for [to]. A reply
  /// ([replyTo]) goes to the channel of the comment it answers. A [spot]
  /// places it on the PDF: a note.
  Future<void> postRemark(String about, String text,
      {Audience to = Audience.fractie, String? replyTo, PdfSpot? spot}) async {
    if (text.trim().isEmpty) return;
    final comments = store.comments;
    if (comments == null) throw StateError('Deze opslag kent geen reacties');
    final parent = remark(replyTo);
    var at = parent?.to ?? to;
    if (!audiencesFor(about).contains(at)) {
      // Never to more people than were picked: a group falls back to me.
      at = at.group == null ? Audience(defaultChannel(about)) : Audience.prive;
    }
    final drive = await _driveFor(at, about);
    await comments.postComment(about, text,
        drive: drive,
        replyTo: parent == null || parent.legacy ? null : replyTo,
        anchor: parent == null ? spot?.anchor : null);
    await _readRemarks();
    _notify();
  }

  Future<void> editRemark(String id, String text) async {
    final r = remark(id);
    if (r == null || !r.mine || text.trim().isEmpty) return;
    if (r.legacy) {
      final res = _all[id];
      if (res == null) return;
      res.set(OmProp.body, text.trim());
      await _save(res);
    } else {
      await store.comments?.editComment(id, text);
    }
    await _readRemarks();
    _notify();
  }

  Future<void> deleteRemark(String id) async {
    final r = remark(id);
    if (r == null || !r.mine) return;
    if (r.legacy) {
      final res = _all.remove(id);
      await res?.destroy();
    } else {
      await store.comments?.deleteComment(id);
    }
    await _readRemarks();
    _notify();
  }

  /// Comments whose text matches [query], newest first, narrowed by
  /// [filter] (period and gremium of the meeting they are about).
  List<Remark> searchRemarks(String query,
      [SearchFilter filter = const SearchFilter()]) {
    final q = SearchQuery.parse(query);
    if (q.isEmpty && !filter.isActive) return const [];
    if (filter.types.isNotEmpty &&
        !filter.types.contains(SearchType.opmerking)) {
      return const [];
    }
    if (filter.kinds.isNotEmpty) return const [];
    final out = <Remark>[];
    for (final r in _remarks.reversed) {
      if (filter.gremium != null &&
          meetingAbout(r.about)?.gremium != filter.gremium) {
        continue;
      }
      if (filter.from != null && r.at.isBefore(filter.from!)) continue;
      if (filter.to != null &&
          !r.at.isBefore(filter.to!.add(const Duration(days: 1)))) {
        continue;
      }
      if (!q.matches(r.plain)) continue;
      out.add(r);
      if (out.length >= 100) break;
    }
    return out;
  }

  /// The meeting [subject] belongs to: itself, its agenda item's, its
  /// document's (a vote's document's).
  Meeting? meetingAbout(String? subject) {
    final r = resource(subject);
    if (r == null) return null;
    if (r.isA(OmClass.vote)) {
      final at = r.getLink(OmProp.agendaItem);
      return _meetingAt(at == null ? null : current(at)) ??
          meetingAbout(r.getLink(Props.parent));
    }
    return _meetingFor(r);
  }

  /// Meetings, agenda items, documents and what else [SearchType] has, found
  /// by the full-text index of the Atomic store: best first, or the newest
  /// first with [newest]. It forgives a typo and works offline. For [query]
  /// see [SearchQuery]. [filter] narrows by period, gremium, document kind and
  /// type; without a query it lists all that passes, newest first.
  ///
  /// The clerk's concepts are left out. The text of an uploaded file counts as
  /// its document's; it is in the same drive, so who may not read the document
  /// has no text to find either.
  Future<List<Resource>> search(String query,
      {SearchFilter filter = const SearchFilter(), bool newest = false}) async {
    final q = SearchQuery.parse(query);
    if (q.anyOf.isEmpty) {
      return filter.isActive ? _byDate(_matching(q, filter)) : const [];
    }
    final found = <Resource>{
      ...await _indexed(query),
      for (final words in q.anyOf)
        if (words.length > 1) ...await _inNameAndFile(words),
      // What the index does not have: text in the app's own properties, and a
      // short word inside a longer one ("zorg" in "jeugdzorg") in a name.
      ..._matching(q, filter, own: true),
    }.where((r) =>
        _passes(r, filter) &&
        // What to leave out can be in the file, and the rest in the name.
        (!r.isA(OmClass.document) || !_leftOut(q, Doc(r))));
    final hits = newest ? _byDate(found) : found;
    // A dossier gathers the rest: it goes first.
    return [
      ...hits.where((r) => r.isA(OmClass.dossier)),
      ...hits.where((r) => !r.isA(OmClass.dossier)),
    ];
  }

  /// What the full-text index has for [query], best first.
  Future<Set<Resource>> _indexed(String query) async => {
        for (final hit in await store.search(query, drive: '', limit: 1000))
          if (_foundBy(hit.subject) case final r?) r,
      };

  /// Documents with some of [words] in the name and the others in the file:
  /// two resources, that the index matches one by one.
  Future<Iterable<Resource>> _inNameAndFile(List<String> words) async {
    Set<Resource>? all;
    for (final w in words) {
      final having = await _indexed(w.contains(' ') ? '"$w"' : w);
      all = all?.intersection(having) ?? having;
    }
    return all!.where((r) => r.isA(OmClass.document));
  }

  /// What a hit of the index stands for: for a file its document, unless that
  /// has a newer file by now.
  Resource? _foundBy(String subject) {
    final r = _all[subject];
    if (r == null || SearchType.of(r) != null) return r;
    final parent = _all[r.getLink(Props.parent)];
    return parent != null &&
            parent.isA(OmClass.document) &&
            Doc(parent).file == subject
        ? parent
        : null;
  }

  bool _leftOut(SearchQuery q, Doc doc) =>
      q.none.isNotEmpty &&
      !SearchQuery(const [], q.none).matches(
          '${doc.name}\n${doc.description}', _textOf(doc)?.lower ?? '');

  /// What passes [filter] and has [q] in its name or description, or in the
  /// app's [own] properties. For a few words on what is at hand; [search] is
  /// for all text.
  Iterable<Resource> _matching(SearchQuery q, SearchFilter filter,
          {bool own = false}) =>
      _all.values.where((r) =>
          _passes(r, filter) &&
          q.matches([
            r.getString(Props.name) ?? '',
            r.getString(Props.description) ?? '',
            if (own) r.getString(OmProp.followUpNote) ?? '',
            if (own) r.getString(OmProp.searchTerms) ?? '',
          ].join('\n')));

  bool _passes(Resource r, SearchFilter filter) {
    final type = SearchType.of(r);
    if (type == null || isConcept(r.subject)) return false;
    if (filter.types.isNotEmpty && !filter.types.contains(type)) return false;
    if (filter.kinds.isNotEmpty &&
        (type != SearchType.stuk || !filter.kinds.contains(Doc(r).kind))) {
      return false;
    }
    if (filter.gremium != null &&
        filter.gremium !=
            (_meetingFor(r)?.gremium ?? r.getLink(OmProp.gremium))) {
      return false;
    }
    if (filter.from == null && filter.to == null) return true;
    final when = _whenOf(r);
    return when != null &&
        (filter.from == null || !when.isBefore(filter.from!)) &&
        (filter.to == null ||
            when.isBefore(filter.to!.add(const Duration(days: 1))));
  }

  List<Resource> _byDate(Iterable<Resource> found) {
    final undated = DateTime(2000);
    final dated = [for (final r in found) (r, _whenOf(r) ?? undated)]
      ..sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final (r, _) in dated) r];
  }

  /// The day [r] belongs to: its meeting's, or for what has no meeting the
  /// day it was submitted or is planned for.
  DateTime? _whenOf(Resource r) => r.isA(OmClass.question)
      ? Question(r).submittedAt
      : r.isA(OmClass.planned)
          ? PlanTopic(r).month
          : _meetingFor(r)?.startsAt;

  /// The meeting a search hit belongs to, for its date and gremium.
  Meeting? _meetingFor(Resource r) {
    if (r.isA(AtomicNs.meeting)) return Meeting(r);
    if (r.isA(OmClass.agendaItem)) return meetingOf(AgendaItem(r));
    if (r.isA(OmClass.document)) return meetingOfDoc(Doc(r));
    if (r.isA(OmClass.commitment)) {
      return meetingOf(AgendaItem(r));
    }
    return null;
  }

  // Documents written together.

  /// The caucus's documents: the ones in its drive, and the ones it filed
  /// with the council. Unfiled first, then by name.
  List<Draft> get drafts {
    final list = _of(Classes.documentV2)
        .where((r) =>
            driveOf(r.subject) == drives.caucus ||
            (r.isA(OmClass.document) && r.getLink(OmProp.author) == drives.me))
        .map(Draft.new)
        .toList();
    list.sort((a, b) => a.filed != b.filed
        ? (a.filed ? 1 : -1)
        : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  Draft? draft(String? subject) {
    final r = resource(subject);
    return r == null || !r.isA(Classes.documentV2) ? null : Draft(r);
  }

  /// The caucus documents linked to [item] and not yet filed.
  List<Draft> draftsOf(String item) => drafts
      .where((d) =>
          !d.filed && d.agendaItem != null && current(d.agendaItem!) == item)
      .toList();

  /// A new document in the caucus drive from [template], called [title],
  /// linked to [item] when given. Returns its subject.
  Future<String> newDraft(DraftTemplate template, String title,
      {String? item}) async {
    final w =
        writing ?? (throw StateError('Samen schrijven kan alleen in de app'));
    final name = title.trim().isEmpty ? template.label : title.trim();
    final at = this.item(item);
    final meeting = at == null ? null : meetingOf(at);
    final text = template.fill(
      title: name,
      municipality: resource(drives.council)?.getString(Props.name) ?? '',
      party: me.party,
      meetingDate: meeting == null
          ? ''
          : DateFormat('d MMMM y', 'nl').format(meeting.startsAt),
      proposal: at?.name ?? '',
    );
    final subject = await w.createDocument(drives.caucus, name, text);
    return _finishDraft(subject, template.kind, item);
  }

  Future<String> _finishDraft(
      String subject, DocKind kind, String? item) async {
    final r = await store.getResource(subject, fresh: true);
    if (kind != DocKind.bijlage) r.set(OmProp.docKind, kind.name);
    r.set(OmProp.author, LinkValue(drives.me));
    if (item != null) r.set(OmProp.agendaItem, LinkValue(item));
    await _save(r);
    return subject;
  }

  /// The folder of templates the clerk keeps, on the council drive.
  String? get templatesFolder =>
      resource(drives.council)?.getLink(OmProp.templatesFolder);

  /// The clerk's templates, by name. Empty: the app's own ([draftTemplates]).
  List<Draft> get councilTemplates {
    final folder = templatesFolder;
    if (folder == null) return const [];
    return _of(Classes.documentV2)
        .where((r) => r.getLink(Props.parent) == folder)
        .map(Draft.new)
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  /// A new document in the caucus drive whose text is a copy of the clerk's
  /// [template], linked to [item] when given.
  Future<String> newDraftFrom(Draft template, String title,
      {String? item}) async {
    final w =
        writing ?? (throw StateError('Samen schrijven kan alleen in de app'));
    final name = title.trim().isEmpty ? template.name : title.trim();
    final subject =
        await w.createDocumentFrom(drives.caucus, name, template.subject);
    return _finishDraft(subject, template.kind, item);
  }

  /// For the clerk: a new template in the council's templates folder (made
  /// on first use), starting from one of the app's own. Returns its subject.
  Future<String> addCouncilTemplate(DraftTemplate base) async {
    final w =
        writing ?? (throw StateError('Samen schrijven kan alleen in de app'));
    var folder = templatesFolder;
    if (folder == null) {
      final f = await _create(drives.council, Classes.folder, {
        Props.name: 'Sjablonen',
      });
      folder = f.subject;
      final council =
          _all[drives.council] ?? await store.getResource(drives.council);
      council.set(OmProp.templatesFolder, LinkValue(folder));
      await _save(council);
    }
    final text = base.fill(
      title: '...',
      municipality: resource(drives.council)?.getString(Props.name) ?? '',
    );
    final subject = await w.createDocument(folder, base.label, text);
    final r = await store.getResource(subject, fresh: true);
    if (base.kind != DocKind.bijlage) r.set(OmProp.docKind, base.kind.name);
    await _save(r);
    return subject;
  }

  /// Deletes a caucus document that is not filed, or one of the clerk's
  /// templates. A filed one is a Stuk of the council: not deleted here.
  Future<void> deleteDraft(String draft) async {
    final r = _all[draft] ?? await store.getResource(draft);
    if (r.isA(OmClass.document)) {
      throw StateError('Een ingediend stuk kan hier niet weg');
    }
    _all.remove(draft);
    await r.destroy();
    _notify();
  }

  /// Links [draft] to [item], or unlinks it when null.
  Future<void> linkDraft(String draft, String? item) async {
    final r = _all[draft] ?? await store.getResource(draft);
    if (item == null) {
      r.remove(OmProp.agendaItem);
    } else {
      r.set(OmProp.agendaItem, LinkValue(item));
    }
    await _save(r);
  }

  /// Files [draft] with the council: it moves under its agenda item in the
  /// council drive and becomes one of the item's documents (a Stuk), so the
  /// whole council reads it, and votes and comments can go on it.
  Future<void> fileDraft(String draft) async {
    final r = _all[draft] ?? await store.getResource(draft);
    final item = current(r.getLink(OmProp.agendaItem) ??
        (throw StateError('Koppel het document eerst aan een agendapunt')));
    r.set(OmProp.agendaItem, LinkValue(item));
    r.set(Props.isA, [...r.classes, OmClass.document]);
    if (r.getString(OmProp.docKind) == null) {
      r.set(OmProp.docKind, DocKind.bijlage.name);
    }
    r.set(Props.sortOrder, docs(item).length);
    // On a besloten or geheim item it goes to the drive for that, not under
    // the item.
    await _save(r);
    await _place(Doc(r));
  }

  // Writing: each is one signed commit.

  /// The folder called [name] in the council drive, made on first use.
  Future<String> _folder(String name) async {
    for (final r in _of(Classes.folder)) {
      if (r.getLink(Props.parent) == drives.council &&
          r.getString(Props.name) == name) {
        return r.subject;
      }
    }
    return (await _create(drives.council, Classes.folder, {Props.name: name}))
        .subject;
  }

  Future<Resource> _create(
      String parent, String cls, Map<String, Object> props) async {
    final r = store.newResource(parent: parent, isA: [cls], props: props);
    await _save(r);
    return r;
  }

  Future<void> _save(Resource r) async {
    await _saveLogged(r);
    _all[r.subject] = r;
    _notify();
  }

  /// My caucus (fractie): the party on my member card.
  Future<void> setMyParty(String party) async {
    final r = _all[drives.me];
    if (r == null) return;
    r.set(OmProp.party, party);
    await _save(r);
  }

  // Vergaderingen beheren.

  /// Where new meetings go: the folder the existing meetings are in (the
  /// "Vergaderingen" folder of the council drive), else the drive itself.
  String get _meetingsFolder {
    for (final r in _of(Classes.folder)) {
      if (r.getLink(Props.parent) == drives.council &&
          r.getString(Props.name) == 'Vergaderingen') {
        return r.subject;
      }
    }
    for (final m in meetings) {
      if (driveOf(m.subject) == drives.council) return m.parent!;
    }
    return drives.council;
  }

  /// Where a meeting of [gremium] lives, so that only its audience reads it:
  /// the own drive of a geheim gremium or fractie, the besloten drive, a
  /// geheim drive for its [participants], else the meetings folder of the
  /// council drive.
  Future<String> _homeOf(String gremium,
      {Secrecy secrecy = Secrecy.openbaar, List<String>? participants}) async {
    final g = this.gremium(gremium);
    if (g != null &&
        g.drive != null &&
        (g.secret || g.kind == GremiumKind.fractie)) {
      return g.drive!;
    }
    return switch (secrecy) {
      Secrecy.openbaar => _meetingsFolder,
      Secrecy.besloten => await _beslotenDrive(),
      Secrecy.geheim => await _geheimDrive(
          [for (final m in participantsIn(gremium, participants)) m.agent]),
    };
  }

  Future<String> _homeOfMeeting(Meeting m) => _homeOf(m.gremium ?? '',
      secrecy: m.secrecy,
      participants: m.participants.isEmpty ? null : m.participants);

  /// Moves [meeting] with its agenda to [home]. Documents that are stricter
  /// than their new surroundings go to their own drive first, so they are
  /// never readable for more people; the others come along.
  Future<void> _rehome(Resource meeting, String home) async {
    final to = _levelOf(driveOf(home) ?? home);
    final all = meetingDocs(meeting.subject, withHeld: true, linked: false);
    for (final d in all) {
      await _place(d, within: to);
    }
    await _moveTree(meeting, home);
    for (final d in all) {
      await _place(d);
    }
  }

  /// How closed [drive] is by itself. In a drive read by a few people (the
  /// concepts, a fractie's, a geheim one) nothing needs to be set apart.
  Secrecy _levelOf(String? drive) => drive == null || drive == drives.council
      ? Secrecy.openbaar
      : drive == _confidential
          ? Secrecy.besloten
          : Secrecy.geheim;

  /// A new meeting of [gremium], with [concept] only for the clerks until
  /// [publish]. Returns its subject.
  Future<String> createMeeting({
    required String gremium,
    required String name,
    required DateTime start,
    DateTime? end,
    String location = '',
    List<String>? participants,
    Secrecy secrecy = Secrecy.openbaar,
    CalendarKind kind = CalendarKind.vergadering,
    String text = '',
    bool signUp = false,
    bool concept = false,
  }) async {
    final home = concept
        ? await _conceptDrive()
        : await _homeOf(gremium, secrecy: secrecy, participants: participants);
    final r = await _create(home, AtomicNs.meeting, {
      Props.name: name.trim().isEmpty ? 'Vergadering' : name.trim(),
      OmProp.gremium: LinkValue(gremium),
      OmProp.startsAt: start,
      if (end != null) OmProp.endsAt: end,
      if (location.trim().isNotEmpty) OmProp.location: location.trim(),
      if (_ownList(gremium, participants) case final own?)
        OmProp.participants: own,
      if (secrecy != Secrecy.openbaar) OmProp.secrecy: secrecy.name,
      if (secrecy == Secrecy.geheim) OmProp.secrecySince: DateTime.now(),
      if (kind != CalendarKind.vergadering) OmProp.calendarKind: kind.name,
      if (text.trim().isNotEmpty) Props.description: text.trim(),
      if (signUp) OmProp.signUp: true,
    });
    return r.subject;
  }

  /// Changes [meeting] in one step, so it never has readers in between.
  /// Without [participants] they stay as they are; an empty list is the
  /// members of the gremium.
  Future<void> updateMeeting(
    String meeting, {
    required String gremium,
    required String name,
    required DateTime start,
    DateTime? end,
    String location = '',
    List<String>? participants,
    Secrecy? secrecy,
    CalendarKind? kind,
    String? text,
    bool? signUp,
  }) async {
    final r = _all[meeting];
    if (r == null) return;
    r.set(Props.name, name.trim().isEmpty ? 'Vergadering' : name.trim());
    // Another gremium brings its own members.
    if (Meeting(r).gremium != gremium) r.remove(OmProp.participants);
    if (participants != null) {
      final own = _ownList(gremium, participants);
      own == null
          ? r.remove(OmProp.participants)
          : r.set(OmProp.participants, own);
    }
    if (secrecy != null) _setSecrecy(r, secrecy);
    r.set(OmProp.gremium, LinkValue(gremium));
    r.set(OmProp.startsAt, start);
    if (end != null) {
      r.set(OmProp.endsAt, end);
    } else {
      r.remove(OmProp.endsAt);
    }
    if (location.trim().isEmpty) {
      r.remove(OmProp.location);
    } else {
      r.set(OmProp.location, location.trim());
    }
    if (kind != null) {
      kind == CalendarKind.vergadering
          ? r.remove(OmProp.calendarKind)
          : r.set(OmProp.calendarKind, kind.name);
    }
    if (text != null) {
      text.trim().isEmpty
          ? r.remove(Props.description)
          : r.set(Props.description, text.trim());
    }
    if (signUp != null) {
      signUp ? r.set(OmProp.signUp, true) : r.remove(OmProp.signUp);
    }
    await _saveMeeting(r);
    await _closeSecrecy(r);
  }

  /// Sets who may read [meeting] with its whole agenda: everyone, only the
  /// council, or only its participants.
  Future<void> setMeetingSecrecy(String meeting, Secrecy secrecy) async {
    final r = _all[meeting];
    if (r == null || Meeting(r).secrecy == secrecy) return;
    _setSecrecy(r, secrecy);
    await _saveMeeting(r);
    await _closeSecrecy(r);
  }

  /// Saves [r], a meeting, and moves it with its agenda when it now has
  /// other readers. A concept stays with the clerks.
  Future<void> _saveMeeting(Resource r) async {
    if (!isConcept(r.subject)) {
      final home = await _homeOfMeeting(Meeting(r));
      if ((driveOf(home) ?? home) != driveOf(r.subject)) {
        await _rehome(r, home);
        return;
      }
    }
    await _save(r);
  }

  // Concept and publishing. A meeting the clerk prepares is in the concept
  // drive, which only the clerks read, so on a server nobody else can see
  // that it exists. Publishing moves it to where its audience reads.

  Future<String> _conceptDrive() async {
    if (_concepts != null) return _concepts!;
    final council = await store.getResource(drives.council);
    if (council.getLink(OmProp.conceptDrive) != null) {
      throw StateError('Alleen de griffie kan bij de concepten');
    }
    final d = await store.createDrive(
        '${council.getString(Props.name) ?? 'Gemeente'} (concept)');
    final clerks = {...clerkAgents, me.agent}.toList()..sort();
    d.set(Props.read, clerks);
    d.set(Props.write, clerks);
    await d.save();
    _all[d.subject] = d;
    _concepts = d.subject;
    council.set(OmProp.conceptDrive, LinkValue(d.subject));
    await _save(council);
    return d.subject;
  }

  /// What is still missing on the agenda of [meeting], for the clerk to check
  /// before publishing. None of it stops them: an item can do without
  /// documents.
  List<Gap> gaps(String meeting) {
    final m = this.meeting(meeting);
    if (m == null) return const [];
    final items = agenda(meeting);
    return [
      if (m.location.isEmpty) const Gap(GapKind.location),
      if (items.isEmpty && m.kind == CalendarKind.vergadering)
        const Gap(GapKind.agenda),
      for (final i in items) ...[
        if (i.kind != ItemKind.kop && docs(i.subject).isEmpty)
          Gap(GapKind.documents, item: i),
        for (final d in docs(i.subject))
          if (!hasContent(d)) Gap(GapKind.file, item: i, doc: d),
      ],
      for (final d in docs(meeting))
        if (!hasContent(d)) Gap(GapKind.file, doc: d),
    ];
  }

  /// Whether there is something to read in [doc]: a file, a link, a text or
  /// a document written in the app. Without it the clerk is still waiting for
  /// the document.
  bool hasContent(Doc doc) =>
      doc.file != null ||
      doc.url.isNotEmpty ||
      doc.description.isNotEmpty ||
      doc.r.isA(Classes.documentV2);

  /// Publishes the concept [meeting]: it moves with its agenda and documents
  /// to the drive its audience reads. Besloten and geheim documents go to
  /// their own drives first, so they are never readable for everyone.
  Future<void> publish(String meeting) async {
    final r = _all[meeting];
    if (r == null || !isConcept(meeting)) return;
    r.set(OmProp.publishedAt, DateTime.now());
    await _rehome(r, await _homeOfMeeting(Meeting(r)));
    await _filePlanned([
      meeting,
      for (final i in agenda(meeting)) i.subject,
      for (final d in meetingDocs(meeting, linked: false)) d.subject,
    ]);
  }

  /// Why [meeting] cannot be taken back, or null when it can. What was voted
  /// on or held stays on the record.
  String? unpublishBlocked(String meeting) {
    final m = this.meeting(meeting);
    if (m == null || isConcept(meeting)) return 'Dit is al een concept.';
    if (m.state == MeetingState.ended) {
      return 'Deze vergadering is al gehouden.';
    }
    final places = [meeting, for (final i in agenda(meeting)) i.subject];
    if (places.any((p) => docs(p).any((d) => votesAt(p, d).isNotEmpty))) {
      return 'Er is al gestemd over een stuk op deze agenda.';
    }
    for (final d in meetingDocs(meeting, linked: false)) {
      if (linkedFrom(d.subject).isNotEmpty) {
        return '${d.name} staat ook op een andere agenda.';
      }
    }
    return null;
  }

  /// Takes a published [meeting] back to the concepts, with its agenda and
  /// all its documents.
  Future<void> unpublish(String meeting) async {
    final r = _all[meeting];
    if (r == null) return;
    final blocked = unpublishBlocked(meeting);
    if (blocked != null) throw StateError(blocked);
    final home = await _conceptDrive();
    r.remove(OmProp.publishedAt);
    await _rehome(r, home);
  }

  /// Why [doc] cannot be held back, or null when it can.
  String? holdBlocked(String doc) {
    final d = this.doc(doc);
    if (d == null) return 'Dit stuk bestaat niet meer.';
    if (votes(doc).isNotEmpty) return 'Er is al gestemd over dit stuk.';
    if (linkedFrom(doc).isNotEmpty) {
      return 'Dit stuk staat ook op een andere agenda.';
    }
    if (meetingOfDoc(d)?.state == MeetingState.ended) {
      return 'De vergadering is al gehouden.';
    }
    return null;
  }

  /// Holds [doc] back, so only the clerks read it, or with [held] false
  /// publishes it to the readers of its place on the agenda. On a concept
  /// meeting it says what stays behind when the meeting is published.
  Future<void> setHeldBack(String doc, bool held) async {
    final r = _all[doc];
    if (r == null || Doc(r).heldBack == held) return;
    final blocked = held ? holdBlocked(doc) : null;
    if (blocked != null) throw StateError(blocked);
    held ? r.set(OmProp.heldBack, true) : r.remove(OmProp.heldBack);
    // Saved with the move, so it never lists before it can be read.
    if (!await _place(Doc(r))) await _save(r);
    if (!held && !isConcept(doc)) await _filePlanned([doc]);
  }

  /// Puts [doc] on [target], an agenda item or a meeting: a document that
  /// came in before its item was on the agenda, or that has to go elsewhere.
  Future<void> moveDocTo(String doc, String target) async {
    final r = _all[doc];
    if (r == null || Doc(r).agendaItem == target) return;
    if (item(target) == null && meeting(target) == null) {
      throw StateError('Dit agendapunt bestaat niet meer');
    }
    r.set(
        Props.sortOrder,
        docs(target, withHeld: true)
            .fold<int>(0, (n, d) => math.max(n, d.sortOrder + 1)));
    r.set(OmProp.agendaItem, LinkValue(target));
    if (!await _place(Doc(r))) await _save(r);
    await unlinkDoc(doc, target);
  }

  /// Moves [r] under [parent], with everything below it. A move changes only
  /// [r]'s own `drive` stamp; the server gives read on that stamp and a
  /// device syncs by it, so what is below gets the new one too. Without that
  /// the file of a document made geheim would stay readable where it was, and
  /// a published agenda would arrive without its items.
  Future<void> _moveTree(Resource r, String parent) async {
    final from = driveOf(r.subject), to = driveOf(parent) ?? parent;
    r.moveTo(parent);
    await _save(r);
    if (from == to) return;
    Future<void> stamp(String under) async {
      for (final s in await _childrenOf(under)) {
        final child = _all[s] ?? await store.getResourceOrNull(s);
        if (child == null) continue;
        child.set(AtomicNs.drive, LinkValue(to));
        await child.save();
        _all[s] = child;
        await stamp(s);
      }
    }

    await stamp(r.subject);
    _notify();
  }

  /// Cancels [meeting], or with [cancelled] false plans it again.
  Future<void> setMeetingCancelled(String meeting, bool cancelled) async {
    final r = _all[meeting];
    if (r == null) return;
    if (cancelled) {
      r.set(OmProp.meetingStatus, 'geannuleerd');
    } else {
      r.remove(OmProp.meetingStatus);
    }
    await _save(r);
  }

  /// Deletes [subject] and everything under it (agenda items, documents,
  /// votes), deepest first, and the caucus' comments and annotations on
  /// those documents.
  ///
  /// A document that is also on another agenda stays, and moves there.
  Future<void> deleteTree(String subject) async {
    final top = _all[subject];
    final kind = top == null ? null : _logKind(top);
    final name = top == null ? '' : _logName(top);
    await _keepLinkedDocs(subject);
    final under = <String>[];
    void collect(String parent) {
      for (final r in _all.values.toList()) {
        if (r.getLink(Props.parent) == parent ||
            (r.isA(OmClass.document) &&
                r.getLink(OmProp.agendaItem) == parent &&
                r.getLink(Props.parent) != parent)) {
          if (under.contains(r.subject)) continue;
          collect(r.subject);
          under.add(r.subject);
        }
      }
    }

    collect(subject);
    final docs = under.where((s) => _all[s]?.isA(OmClass.document) ?? false);
    final about = {...docs, subject};
    final linked = {...under, subject};
    for (final r in _all.values.toList()) {
      // A dossier keeps no link to something that is gone.
      if (r.isA(OmClass.dossierEntry) &&
          !linked.contains(r.subject) &&
          linked.contains(r.getLink(OmProp.about))) {
        under.insert(0, r.subject);
      }
      if ((r.isA(OmClass.comment) || r.isA(CanvasNs.canvas)) &&
          about.contains(r.getLink(OmProp.about))) {
        under.insert(0, r.subject);
      }
    }
    final gone = {...under, subject};
    for (final r in _remarks.toList()) {
      if (r.mine && !r.legacy && gone.contains(r.about)) {
        await store.comments?.deleteComment(r.id);
      }
    }
    for (final s in [...under, subject]) {
      final r = _all.remove(s);
      if (r != null) await r.destroy();
    }
    if (kind != null) {
      await _log('$kind verwijderd', about: subject, name: name);
    }
    await _readRemarks();
    _notify();
  }

  /// A new agenda item at the end of [meeting]'s agenda.
  Future<String> addItem(String meeting,
      {required String name,
      ItemKind kind = ItemKind.bespreekpunt,
      String description = ''}) async {
    final items = agenda(meeting).where((i) => i.parent == meeting).toList();
    final order = items.isEmpty ? 0 : items.last.sortOrder + 1;
    final r = await _create(meeting, OmClass.agendaItem, {
      Props.name: name.trim().isEmpty ? 'Agendapunt' : name.trim(),
      OmProp.itemKind: kind.name,
      OmProp.itemNumber: '${items.length + 1}',
      Props.sortOrder: order,
      if (description.trim().isNotEmpty) Props.description: description.trim(),
    });
    await _renumber(meeting);
    return r.subject;
  }

  Future<void> updateItem(String item,
      {required String name,
      required ItemKind kind,
      String description = '',
      String decision = ''}) async {
    final r = _all[item];
    if (r == null) return;
    r.set(Props.name, name.trim().isEmpty ? 'Agendapunt' : name.trim());
    r.set(OmProp.itemKind, kind.name);
    for (final (prop, v) in [
      (Props.description, description),
      (OmProp.decision, decision)
    ]) {
      if (v.trim().isEmpty) {
        r.remove(prop);
      } else {
        r.set(prop, v.trim());
      }
    }
    await _save(r);
  }

  /// Moves [item] [by] places among its siblings (-1 up, 1 down); its
  /// sub-items go along.
  Future<void> moveItem(String item, int by) async {
    final r = _all[item];
    final parent = r?.getLink(Props.parent);
    if (r == null || parent == null) return;
    final siblings = _sorted(_of(OmClass.agendaItem)
        .where((x) => x.getLink(Props.parent) == parent)
        .map(AgendaItem.new));
    final at = siblings.indexWhere((i) => i.subject == item);
    final to = at + by;
    if (at < 0 || to < 0 || to >= siblings.length) return;
    siblings.insert(to, siblings.removeAt(at));
    await _order(siblings);
    final m = meetingOf(AgendaItem(r));
    if (m != null) await _renumber(m.subject);
    _notify();
  }

  /// Writes the decisions the clerk noted per agenda item, only where they
  /// changed. An empty one removes it.
  Future<void> setDecisions(Map<String, String> decisions) async {
    for (final e in decisions.entries) {
      final r = _all[e.key];
      final text = e.value.trim();
      if (r == null || AgendaItem(r).decision == text) continue;
      if (text.isEmpty) {
        r.remove(OmProp.decision);
      } else {
        r.set(OmProp.decision, text);
      }
      await _save(r);
    }
  }

  /// Closes [meeting]: it was held, until [at]. With [ended] false it is
  /// open again.
  Future<void> setMeetingEnded(String meeting, bool ended,
      {DateTime? at}) async {
    final r = _all[meeting];
    if (r == null) return;
    if (ended) {
      r.set(AtomicNs.meetingEndedAt, at ?? DateTime.now());
    } else {
      r.remove(AtomicNs.meetingEndedAt);
    }
    await _save(r);
  }

  Future<void> deleteItem(String item) async {
    final m = _all[item] == null ? null : meetingOf(AgendaItem(_all[item]!));
    await deleteTree(item);
    if (m != null) await _renumber(m.subject);
  }

  /// Numbers the main items 1, 2, 3 and sub-items 4a, 4b, keeping the
  /// numbers ORI and the clerk see in step with the order.
  Future<void> _renumber(String meeting) async {
    var n = 0;
    final subs = <String, int>{};
    for (final i in agenda(meeting)) {
      final String number;
      if (i.parent == meeting) {
        number = '${++n}';
      } else {
        final k = subs[i.parent!] = (subs[i.parent!] ?? 0) + 1;
        number = '$n${String.fromCharCode(96 + k)}';
      }
      if (i.number != number) {
        i.r.set(OmProp.itemNumber, number);
        await i.r.save();
      }
    }
    _notify();
  }

  /// A new document on [item] (or on a meeting, without an agenda item), with
  /// a link to its file or the file itself. With [heldBack] only the clerks
  /// read it, from the start.
  /// Without a name it is called after the file.
  Future<String> addDoc(String item,
      {required String name,
      DocKind kind = DocKind.bijlage,
      String url = '',
      Secrecy secrecy = Secrecy.openbaar,
      bool heldBack = false,
      PickedFile? file}) async {
    final count = docs(item, withHeld: true).length;
    final title = name.trim().isNotEmpty
        ? name.trim()
        : file != null && file.title.trim().isNotEmpty
            ? file.title.trim()
            : 'Stuk';
    // On a besloten item it is made in the besloten drive straight away:
    // under the item everyone could read it.
    final level = stricter(secrecy, _secrecyAt(item));
    final held = heldBack && !isConcept(item);
    final apart = held || level.index > _levelOf(driveOf(item)).index;
    final home = !apart
        ? item
        : held
            ? await _conceptDrive()
            : level == Secrecy.besloten
                ? await _beslotenDrive()
                : await _geheimDrive(defaultReaders(item));
    final r = await _create(home, OmClass.document, {
      Props.name: title,
      if (apart) OmProp.agendaItem: LinkValue(item),
      if (secrecy != Secrecy.openbaar) OmProp.secrecy: secrecy.name,
      if (secrecy == Secrecy.geheim) OmProp.secrecySince: DateTime.now(),
      if (heldBack) OmProp.heldBack: true,
      OmProp.docKind: kind.name,
      if (url.trim().isNotEmpty) OmProp.documentUrl: url.trim(),
      Props.sortOrder: count,
    });
    if (file != null) await attachFile(r.subject, file);
    return r.subject;
  }

  /// New documents on [item], one per file in the order picked, each called
  /// after its file.
  Future<void> addDocs(String item, List<PickedFile> files,
      {DocKind kind = DocKind.bijlage}) async {
    for (final f in files) {
      await addDoc(item, name: '', kind: kind, file: f);
    }
  }

  /// Changes [doc]: its title, kind and link, and with [file] its file. The
  /// previous file stays as it was, under the document.
  Future<void> updateDoc(String doc,
      {required String name,
      required DocKind kind,
      String url = '',
      PickedFile? file}) async {
    final r = _all[doc];
    if (r == null) return;
    if (name.trim().isNotEmpty) r.set(Props.name, name.trim());
    r.set(OmProp.docKind, kind.name);
    if (url.trim().isEmpty) {
      r.remove(OmProp.documentUrl);
    } else {
      r.set(OmProp.documentUrl, url.trim());
    }
    await _save(r);
    if (file != null) await attachFile(doc, file);
  }

  /// Moves [doc] [by] places among the documents of its item.
  Future<void> moveDoc(String doc, int by) async {
    final d = this.doc(doc);
    final item = d?.agendaItem;
    if (d == null || item == null) return;
    final list = docs(item, withHeld: true, linked: false);
    final at = list.indexOf(d), to = at + by;
    if (at < 0 || to < 0 || to >= list.length) return;
    list.insert(to, list.removeAt(at));
    await _order(list);
    _notify();
  }

  /// Gives [views] the sort order they are listed in.
  Future<void> _order(List<View> views) async {
    for (final (n, v) in views.indexed) {
      if (v.sortOrder == n) continue;
      v.r.set(Props.sortOrder, n);
      await v.r.save();
    }
  }

  /// Uploads [file] as an Atomic `File` under [doc] (its bytes a BLAKE3
  /// blob, readable in the data browser, synced to the other devices) and
  /// makes it the document's file.
  Future<String> attachFile(String doc, PickedFile file) async {
    final files = store.files ??
        (throw StateError('Deze opslag kan geen bestanden bewaren'));
    final subject =
        await files.uploadFile(doc, file.name, file.mimetype, file.bytes);
    final f = await store.getResourceOrNull(subject);
    if (f != null) _all[subject] = f;
    final r = _all[doc] ?? await store.getResource(doc);
    if (r.getLink(OmProp.file) case final before?
        when f != null && before != subject) {
      f.set(OmProp.previousFile, LinkValue(before));
      f.set(OmProp.replacedAt, DateTime.now());
      await _save(f);
    }
    r.set(OmProp.file, LinkValue(subject));
    await _save(r);
    unawaited(_readText(subject, file));
    return subject;
  }

  /// The uploaded file of [doc]: its name and type. Null when it has none,
  /// or its File has not arrived on this device yet.
  FileInfo? fileOf(Doc doc) {
    final r = resource(doc.file);
    return r == null ? null : FileInfo(r);
  }

  /// The bytes of an uploaded [file], or null while they have not arrived
  /// on this device.
  Future<Uint8List?> fileBytes(String file) async =>
      store.files?.readFile(file);

  // Annotaties.

  /// The annotation canvases on [doc]: mine (personal, in my notes drive)
  /// and my caucus' (shared, in the caucus drive), one per page and author.
  List<Annotations> annotations(String doc) => [
        for (final r in _of(CanvasNs.canvas))
          if (r.getLink(OmProp.about) == doc)
            Annotations(r, to: _audienceOf(r.getLink(Props.parent) ?? ''))
      ];

  /// Who strokes on [doc] can be for: never the whole council, and only me
  /// when it is geheim, as my fractie may not all read it.
  List<Audience> strokeAudiences(String doc) => [
        for (final to in audiencesFor(doc))
          if (to.channel != Channel.raad) to
      ];

  void _checkShared(String doc, Audience to) {
    if (to != Audience.prive && !strokeAudiences(doc).contains(to)) {
      throw StateError('Deze aantekeningen kunnen hier alleen privé');
    }
  }

  /// The canvas of [doc]'s [page] that I write to, for [to], on the version
  /// there now.
  Annotations? myAnnotations(String doc, int page, {required Audience to}) {
    for (final a in annotationsOn(doc)) {
      if (a.page == page && a.to == to && a.author == drives.me) {
        return a;
      }
    }
    return null;
  }

  /// Replaces my strokes on [doc]'s [page], for [to]. Each author has their own canvas per page, so two members
  /// drawing at once never overwrite each other.
  Future<void> setStrokes(String doc, int page, List<CanvasStroke> strokes,
      {required Audience to}) async {
    _checkShared(doc, to);
    final data = [for (final s in strokes) s.toJson()];
    final now = DateTime.now();
    final existing = myAnnotations(doc, page, to: to);
    if (existing != null) {
      existing.r.setJson(CanvasNs.strokeData, data);
      existing.r.set(CanvasNs.dateEdited, now.millisecondsSinceEpoch);
      await _save(existing.r);
      return;
    }
    if (strokes.isEmpty) return;
    final d = this.doc(doc);
    final r = store.newResource(parent: await _driveFor(to, doc), isA: [
      CanvasNs.canvas
    ], props: {
      Props.name: 'Annotaties ${d?.name ?? 'stuk'}, blz. $page',
      OmProp.about: LinkValue(doc),
      OmProp.page: page,
      if (d?.file case final file?) OmProp.file: LinkValue(file),
      OmProp.author: LinkValue(drives.me),
      CanvasNs.dateEdited: now.millisecondsSinceEpoch,
    });
    r.setJson(CanvasNs.strokeData, data);
    await r.save();
    _all[r.subject] = r;
    _notify();
  }

  /// Edits my strokes on [doc]'s [page], for [to], as one
  /// undo step: [replace] strokes by index, then [delete] by index, then
  /// [add] at the end. List edits in the canvas resource, so a stroke from
  /// my other device in the meantime stays. Returns the canvas edited, for
  /// [undoStrokes] and [redoStrokes]; null when nothing was edited.
  Future<String?> editStrokes(String doc, int page,
      {required Audience to,
      Map<int, CanvasStroke> replace = const {},
      List<int> delete = const [],
      List<CanvasStroke> add = const []}) async {
    if (replace.isEmpty && delete.isEmpty && add.isEmpty) return null;
    if (add.isNotEmpty || replace.isNotEmpty) _checkShared(doc, to);
    var r = myAnnotations(doc, page, to: to)?.r;
    if (r == null) {
      if (add.isEmpty) return null;
      final d = this.doc(doc);
      // Created empty, so that the first stroke is an undoable edit too.
      r = store.newResource(parent: await _driveFor(to, doc), isA: [
        CanvasNs.canvas
      ], props: {
        Props.name: 'Annotaties ${d?.name ?? 'stuk'}, blz. $page',
        OmProp.about: LinkValue(doc),
        OmProp.page: page,
        if (d?.file case final file?) OmProp.file: LinkValue(file),
        OmProp.author: LinkValue(drives.me),
        CanvasNs.dateEdited: DateTime.now().millisecondsSinceEpoch,
      });
      r.setJson(CanvasNs.strokeData, const []);
      await r.save();
      _all[r.subject] = r;
    }
    await r.editList(CanvasNs.strokeData,
        replace: {for (final e in replace.entries) e.key: e.value.toJson()},
        delete: delete,
        push: [for (final s in add) s.toJson()]);
    _all[r.subject] = r;
    _notify();
    return r.subject;
  }

  /// Takes back my last [editStrokes] on [canvas]. False when there is
  /// nothing to undo there (also after a restart).
  Future<bool> undoStrokes(String canvas) => _step(canvas, undo: true);

  /// Does again what [undoStrokes] took back on [canvas].
  Future<bool> redoStrokes(String canvas) => _step(canvas, undo: false);

  Future<bool> _step(String canvas, {required bool undo}) async {
    final r = _all[canvas];
    if (r == null) return false;
    final done = undo ? await r.undo() : await r.redo();
    if (done) _notify();
    return done;
  }

  Future<String> _notesDrive() async {
    if (_notes != null) return _notes!;
    final d = await store.createDrive('Mijn annotaties');
    // Only the clerk may change a card, but my claim under it is mine: there
    // my other devices find the drive.
    final at = _myClaim ?? await store.getResource(drives.me);
    at.set(OmProp.notesDrive, LinkValue(d.subject));
    await at.save();
    _all[at.subject] = at;
    _follows(d.subject);
    return _notes = d.subject;
  }

  /// The claim I joined with, which I may write. Null in the demo and for
  /// who set the council up.
  Resource? get _myClaim {
    final agent = _all[drives.me]?.getLink(OmProp.agent);
    if (agent == null) return null;
    for (final r in _of(OmClass.claim)) {
      if (r.getLink(Props.parent) == drives.me &&
          r.getLinks(Props.write).contains(agent)) {
        return r;
      }
    }
    return null;
  }

  /// Loads my notes drive when [claim] names one and I hold none yet.
  Future<void> _findNotes(Resource? claim) async {
    final drive = claim?.getLink(OmProp.notesDrive);
    if (drive == null || _notes != null) return;
    _notes = drive;
    final r = await store.getResourceOrNull(drive);
    if (r != null) _all[drive] = r;
    await _walk(drive, 0);
  }

  /// A broadcast of [meeting] that started: a recording that is live now.
  /// [liveUrl] (HLS) plays it while it runs and the whole of it after;
  /// [mediaUrl] is the MP4 and [transcriptUrl] its subtitles, both there
  /// some time after it ends. Returns the recording's subject.
  Future<String> startBroadcast(String meeting,
      {required String liveUrl,
      required String mediaUrl,
      String transcriptUrl = '',
      required String egressId,
      DateTime? startedAt}) async {
    final r = await _create(meeting, OmClass.recording, {
      Props.name: 'Uitzending',
      OmProp.mediaType: 'video',
      OmProp.streamUrl: liveUrl,
      OmProp.mediaUrl: mediaUrl,
      if (transcriptUrl.isNotEmpty) OmProp.transcriptUrl: transcriptUrl,
      OmProp.broadcast: 'live',
      OmProp.egressId: egressId,
      OmProp.recordedFrom:
          (startedAt ?? DateTime.now()).toUtc().millisecondsSinceEpoch,
    });
    return r.subject;
  }

  /// The broadcast [recording] ended at [at] (now when not given): it stays
  /// as a recording with its length.
  Future<void> endBroadcast(String recording, {DateTime? at}) async {
    final r = _all[recording];
    if (r == null) return;
    final rec = Recording(r);
    final seconds = rec.secondsAt(at ?? DateTime.now()).round();
    r.set(OmProp.broadcast, 'ended');
    if (seconds > 0) r.set(OmProp.durationSeconds, seconds);
    _recordings.remove(recording);
    await _save(r);
  }

  /// The broadcast of [meeting] that runs now, if any.
  Recording? liveBroadcast(String meeting) {
    for (final r in recordings(meeting)) {
      if (r.isLive) return r;
    }
    return null;
  }

  /// The clerk cuts [recording]: it begins at [start] and ends at [end]
  /// (null: the end of the file), without [cuts]. The file stays whole.
  Future<void> setClip(String recording,
      {double start = 0, double? end, List<Cut> cuts = const []}) async {
    final r = _all[recording];
    if (r == null) return;
    start > 0 ? r.set(OmProp.clipStart, start) : r.remove(OmProp.clipStart);
    end != null ? r.set(OmProp.clipEnd, end) : r.remove(OmProp.clipEnd);
    final merged = Cut.merge(cuts);
    merged.isEmpty
        ? r.remove(OmProp.cuts)
        : r.set(OmProp.cuts,
            JsonValue.encode([for (final c in merged) c.toJson()]));
    _recordings.remove(recording);
    await _save(r);
  }

  /// The clerk's markers on [recording]: the agenda items as chapters.
  Future<void> setChapters(String recording, List<Chapter> chapters) =>
      _setMarks(recording, OmProp.chapters,
          [for (final c in chapters) c.toJson()]..sort(_byStart));

  /// The clerk's markers on [recording]: who has the floor from when.
  Future<void> setSpeakers(String recording, List<Speaker> speakers) =>
      _setMarks(recording, OmProp.speakers,
          [for (final s in speakers) s.toJson()]..sort(_byStart));

  static int _byStart(Map<String, Object?> a, Map<String, Object?> b) =>
      (a['start'] as num).compareTo(b['start'] as num);

  Future<void> _setMarks(
      String recording, String prop, List<Map<String, Object?>> marks) async {
    final r = _all[recording];
    if (r == null) return;
    r.set(prop, JsonValue.encode(marks));
    _recordings.remove(recording);
    await _save(r);
  }

  /// My ballot in [vote]; casting again changes it while the vote is open.
  Future<void> castBallot(String vote, Choice choice, {String? voter}) async {
    final who = voter ?? drives.me;
    final v = _all[vote];
    if (v == null || !Vote(v).isOpen) return;
    for (final b in ballots(vote)) {
      if (b.voter == who) {
        b.r.set(OmProp.choice, choice.name);
        await _save(b.r);
        return;
      }
    }
    // Added with the vote's append right; I am its only writer, so nobody
    // else can change my ballot.
    await _create(vote, OmClass.ballot, {
      Props.name: 'Stem',
      OmProp.voter: LinkValue(who),
      OmProp.choice: choice.name,
      Props.write: [me.agent],
    });
  }

  // Clerk (griffie) actions. On a server only the clerk has write rights on
  // the council drive, so only the clerk opens and closes votes; the demo
  // on one device lets anyone.

  /// Opens a vote on [doc]. Its voters get `append` on it, so each can add
  /// their own ballot.
  Future<Vote> openVote(String doc) async {
    if (isConcept(doc)) {
      throw StateError(_all[doc] != null && Doc(_all[doc]!).heldBack
          ? 'Publiceer eerst het stuk'
          : 'Publiceer eerst de vergadering');
    }
    final at = votingPlace(doc, DateTime.now());
    final voters = [
      for (final m in _votersIn(_meetingAt(at)))
        if (member(m) != null && agentOf(member(m)!) != null)
          agentOf(member(m)!)!,
    ]..sort();
    final r = await _create(doc, OmClass.vote, {
      Props.name: 'Stemming over ${this.doc(doc)?.name ?? 'stuk'}',
      OmProp.about: LinkValue(doc),
      OmProp.openedAt: DateTime.now(),
      if (at != null && at != this.doc(doc)?.agendaItem)
        OmProp.agendaItem: LinkValue(at),
      if (voters.isNotEmpty) Props.append: voters,
    });
    return Vote(r);
  }

  Future<void> closeVote(String vote) async {
    final v = _all[vote];
    if (v == null || !Vote(v).isOpen) return;
    v.set(OmProp.closedAt, DateTime.now());
    _setResult(v);
    await _save(v);
  }

  /// Stops an open vote without a result, for instance after a mistake. The
  /// ballots stay, so the record shows what happened.
  Future<void> cancelVote(String vote) async {
    final v = _all[vote];
    if (v == null || !Vote(v).isOpen) return;
    v.set(OmProp.cancelledAt, DateTime.now());
    v.set(OmProp.voteResult, 'Geannuleerd');
    await _save(v);
  }

  /// Cancels [vote] and opens a new one on the same document.
  Future<Vote?> restartVote(String vote) async {
    final about = resource(vote)?.getLink(OmProp.about);
    if (about == null) return null;
    await cancelVote(vote);
    return openVote(about);
  }

  /// A vote held without the app (by hand, or on the room's voting system),
  /// entered afterwards by the clerk: one ballot per member in [choices],
  /// closed at once with its result.
  Future<Vote> recordVote(String doc, Map<String, Choice> choices,
      {DateTime? at}) async {
    final when = at ?? DateTime.now();
    final r = await _create(doc, OmClass.vote, {
      Props.name: 'Stemming over ${this.doc(doc)?.name ?? 'stuk'}',
      OmProp.about: LinkValue(doc),
      OmProp.openedAt: when,
      if (votingPlace(doc, when) case final place?
          when place != this.doc(doc)?.agendaItem)
        OmProp.agendaItem: LinkValue(place),
      OmProp.manual: true,
    });
    for (final e in choices.entries) {
      await _create(r.subject, OmClass.ballot, {
        Props.name: 'Stem',
        OmProp.voter: LinkValue(e.key),
        OmProp.choice: e.value.name,
      });
    }
    r.set(OmProp.closedAt, when);
    _setResult(r);
    await _save(r);
    return Vote(r);
  }

  /// Every member, by name.
  List<Member> get members => [
        for (final r in _of(OmClass.member)) member(r.subject)!
      ]..sort((a, b) => a.name.compareTo(b.name));

  /// The council members per party, for entering a vote per fractie.
  Map<String, List<Member>> get membersByParty {
    final out = <String, List<Member>>{};
    final inGremia = {for (final g in gremia) ...g.members};
    for (final r in _of(OmClass.member)) {
      final m = Member(r);
      if (m.party.isEmpty || !inGremia.contains(m.subject)) continue;
      (out[m.party] ??= []).add(m);
    }
    return out;
  }

  /// The outcome from the ballots: more for than against is aangenomen,
  /// fewer verworpen, equal staken; unanimous when nobody voted the other way.
  static (VoteOutcome, String) outcome(Map<Choice, int> t) {
    final voor = t[Choice.voor] ?? 0, tegen = t[Choice.tegen] ?? 0;
    final o = voor > tegen
        ? VoteOutcome.aangenomen
        : voor < tegen
            ? VoteOutcome.verworpen
            : VoteOutcome.staken;
    final unanimous = o != VoteOutcome.staken && (voor == 0 || tegen == 0);
    final label = switch (o) {
      VoteOutcome.aangenomen => 'Aangenomen',
      VoteOutcome.verworpen => 'Verworpen',
      VoteOutcome.staken => 'Stemmen staken',
    };
    return (
      o,
      '$label${unanimous ? ' (unaniem)' : ''}, $voor voor, $tegen tegen'
    );
  }

  void _setResult(Resource v) {
    final (o, text) = outcome(tally(v.subject));
    v.set(OmProp.voteOutcome, o.name);
    v.set(OmProp.voteResult, text);
  }

  // Geheime gremia. A geheim gremium (a "commissie stiekem") gets its own
  // drive, read by its members only, with the gremium itself in it: its name,
  // members, meetings, agendas, documents, votes and comments. A member's card
  // lists the drive (an opaque id) so their app loads it; for anyone else the
  // node never hands it out, so it does not appear in any list, calendar or
  // search. The clerk who makes it keeps access to manage it.

  /// A new geheim gremium with [members] (member cards). Returns its subject.
  Future<String> createSecretGremium(String name,
      {required List<String> members, int color = 0x3A3A3A}) async {
    final drive = await store.createDrive(name.trim());
    final g = store.newResource(parent: drive.subject, isA: [
      OmClass.gremium
    ], props: {
      Props.name: name.trim(),
      OmProp.gremiumKind: GremiumKind.commissie.name,
      OmProp.secrecy: Secrecy.geheim.name,
      OmProp.gremiumDrive: LinkValue(drive.subject),
      OmProp.members: members,
      OmProp.color: color.toRadixString(16).padLeft(6, '0').toUpperCase(),
      Props.sortOrder: gremia.length,
    });
    await g.save();
    _all[g.subject] = g;
    await _grant(drive.subject, const [], members);
    await _logNew(g, 'Geheim gremium');
    return g.subject;
  }

  /// Sets who is in [gremium]. For a geheim gremium this also sets who can
  /// read its drive, and which member cards point to it.
  Future<void> setGremiumMembers(String gremium, List<String> members) async {
    final r = _all[gremium];
    if (r == null) return;
    final before = Gremium(r).members;
    r.set(OmProp.members, members);
    await _save(r);
    final g = Gremium(r);
    if (g.secret && g.drive != null) await _grant(g.drive!, before, members);
  }

  /// Read on [drive] for [members] (and me, who manages it), and the drive on
  /// their cards; off the cards of those in [before] who are no longer in.
  Future<void> _grant(
      String drive, List<String> before, List<String> members) async {
    final d = await store.getResource(drive);
    final read = {
      for (final m in members) member(m)?.agent ?? m,
      me.agent,
    }.toList()
      ..sort();
    d.set(Props.read, read);
    await d.save();
    for (final m in {...before, ...members, drives.me}) {
      final card = _all[m];
      if (card == null) continue;
      final has = {...card.getLinks(OmProp.secretDrives)};
      final want = members.contains(m) || m == drives.me;
      if (has.contains(drive) == want) continue;
      want ? has.add(drive) : has.remove(drive);
      card.set(OmProp.secretDrives, has.toList());
      await _save(card);
      if (m == drives.me) await _followSecret(card);
    }
    _notify();
  }

  // Secrecy. Openbaar documents live under their agenda item in the council
  // drive. Besloten and geheim ones move to a separate drive whose folders
  // carry their own read lists: Atomic rights add up along the parent chain,
  // so a folder inside the council drive could never be narrower than the
  // drive itself.

  /// Sets the secrecy of an agenda item; its documents follow.
  Future<void> setItemSecrecy(String item, Secrecy secrecy,
      {List<String>? readers}) async {
    final r = _all[item];
    if (r == null) return;
    _setSecrecy(r, secrecy);
    await _save(r);
    await _closeSecrecy(r);
    final under = [
      AgendaItem(r),
      if (meetingOf(AgendaItem(r)) case final m?)
        for (final i in agenda(m.subject))
          if (i.parent == item) i
    ];
    for (final i in under) {
      for (final d in docs(i.subject, withHeld: true, linked: false)) {
        await _place(d, readers: readers);
        if (secrecy == Secrecy.geheim) await _logReaders(d.subject);
      }
    }
  }

  /// Sets the secrecy of a document and puts it where only its readers can
  /// read it. [readers] (agents) is for geheim; by default the members of the
  /// meeting's gremium.
  Future<void> setDocSecrecy(String doc, Secrecy secrecy,
      {List<String>? readers}) async {
    final r = _all[doc];
    if (r == null) return;
    _setSecrecy(r, secrecy);
    await _save(r);
    await _closeSecrecy(r);
    await _place(Doc(r), readers: readers);
    if (secrecy == Secrecy.geheim) await _logReaders(doc);
  }

  /// The agents that may read a geheim document on [item] by default.
  List<String> defaultReaders(String? item) {
    final i = this.item(item);
    final m = i == null ? meeting(item) : meetingOf(i);
    final g = gremium(m?.gremium);
    return [
      for (final m in g?.members ?? const <String>[]) member(m)?.agent ?? m,
    ];
  }

  /// Puts [d] where the readers of its secrecy, and nobody else, can read it:
  /// under its item when the drive that is in is closed enough. So on a
  /// concept it stays under its item, whatever its secrecy: only the clerks
  /// read there, and in a besloten drive the council would already see it.
  /// With [within], the level of the drive the meeting is about to move to,
  /// only what cannot come along is set apart. What is held back goes to the
  /// concept drive. Returns whether it moved, which also saves it.
  Future<bool> _place(Doc d, {List<String>? readers, Secrecy? within}) async {
    final item = d.agendaItem;
    if (item == null) return false;
    final level = secrecyOfDoc(d);
    final r = d.r;
    final base = within ?? _levelOf(driveOf(item));
    final held = d.heldBack && (within != null || !isConcept(item));
    if (!held && level.index <= base.index) {
      if (within != null || r.getLink(Props.parent) == item) return false;
      r.remove(OmProp.agendaItem);
      await _moveTree(r, item);
      return true;
    }
    final drive = held
        ? await _conceptDrive()
        : level == Secrecy.besloten
            ? await _beslotenDrive()
            : await _geheimDrive(readers ?? defaultReaders(item));
    if (r.getLink(Props.parent) == drive) return false;
    r.set(OmProp.agendaItem, LinkValue(item));
    await _moveTree(r, drive);
    return true;
  }

  /// The drive for besloten documents, read by the clerks, the council
  /// members and the college ([plan] keeps that list up to date).
  Future<String> _beslotenDrive() async {
    if (_confidential != null) return _confidential!;
    final council = await store.getResource(drives.council);
    final d = await store.createDrive(
        '${council.getString(Props.name) ?? 'Gemeente'} (besloten)');
    council.set(OmProp.confidentialDrive, LinkValue(d.subject));
    await council.save();
    _confidential = d.subject;
    _all[d.subject] = d;
    await applyRights();
    unawaited(meldingen?.followNewDrives());
    return d.subject;
  }

  /// The drive for geheim documents read by exactly [readers] (agents) and
  /// the clerks: one drive per set of readers, as a folder inside a drive
  /// can never be narrower than the drive. Each reader's card lists it, so
  /// their app loads it.
  Future<String> _geheimDrive(List<String> readers) async {
    final want = {...readers, ...clerkAgents, me.agent};
    final council = await store.getResource(drives.council);
    for (final drive in council.getLinks(OmProp.geheimDrives)) {
      final r = _all[drive] ?? await store.getResourceOrNull(drive);
      if (r == null) continue;
      final has = r.getLinks(Props.read).toSet();
      if (has.length == want.length && has.containsAll(want)) return drive;
    }
    final d = await store
        .createDrive('${council.getString(Props.name) ?? 'Gemeente'} (geheim)');
    d.set(Props.read, want.toList()..sort());
    d.set(Props.write, ({...clerkAgents, me.agent}.toList()..sort()));
    await d.save();
    _all[d.subject] = d;
    council.set(OmProp.geheimDrives,
        [...council.getLinks(OmProp.geheimDrives), d.subject]);
    await council.save();
    _all[drives.council] = council;
    final cards = [
      for (final m in _of(OmClass.member))
        if (want.contains(Member(m).agent)) m.subject,
    ];
    await _listOnCards(d.subject, const [], cards);
    unawaited(meldingen?.followNewDrives());
    return d.subject;
  }

  // Rights. See rights.dart: a role is being in the right drives' lists.

  /// [m]'s roles: the ones the clerk set, else from the role on the card.
  /// Empty for somebody without access.
  Set<MemberAccess> rolesOf(Member m) =>
      accessFromRole(m.role, stored: m.text(OmProp.access));

  /// Whether I am a clerk, possibly next to another role.
  bool get isClerk => rolesOf(me).contains(MemberAccess.griffie);

  /// The agents of the clerks.
  Set<String> get clerkAgents => {
        for (final r in _of(OmClass.member))
          if (rolesOf(Member(r)).contains(MemberAccess.griffie) &&
              agentOf(Member(r)) != null)
            agentOf(Member(r))!,
      };

  /// Sets [member]'s roles, none to block them; the clerk then applies the rights.
  Future<void> setRoles(String member, Set<MemberAccess> roles) async {
    final r = _all[member];
    if (r == null) return;
    _keepClerk(member, roles);
    final wasClerk = rolesOf(Member(r)).contains(MemberAccess.griffie);
    r.set(OmProp.access, storedAccess(roles));
    await _save(r);
    // A clerk reads every geheim drive as clerk, and somebody without access
    // none. In its list either would read on.
    if (wasClerk && !roles.contains(MemberAccess.griffie) || roles.isEmpty) {
      await _leaveGeheim(Member(r).agent);
    }
    await applyRights();
  }

  Future<void> _leaveGeheim(String agent) async {
    final council = _all[drives.council];
    for (final d in council?.getLinks(OmProp.geheimDrives) ?? <String>[]) {
      final drive = _all[d];
      final read = drive?.getLinks(Props.read) ?? const <String>[];
      if (drive == null || !read.contains(agent)) continue;
      drive.set(Props.read, [
        for (final a in read)
          if (a != agent) a
      ]);
      await _save(drive);
    }
  }

  /// What every drive and open vote should carry, from the member cards.
  RightsInput rightsInput() {
    final council = _all[drives.council];
    final mine = me.party;
    return RightsInput(
      council: drives.council,
      members: {
        for (final r in _of(OmClass.member)) Member(r): rolesOf(Member(r)),
      },
      besloten: _confidential,
      concept: _concepts,
      geheim: {
        for (final d in council?.getLinks(OmProp.geheimDrives) ?? <String>[])
          if (_all[d] != null)
            d: _all[d]!.getLinks(Props.read).toSet()..removeAll(clerkAgents),
      },
      secretGremia: [
        for (final g in gremia)
          if (g.secret) g
      ],
      fracties: {
        for (final g in gremia)
          if (g.kind == GremiumKind.fractie && g.drive != null)
            g.drive!: g.name,
        if (mine.isNotEmpty) drives.caucus: mine,
      },
      openVotes: {
        for (final r in _of(OmClass.vote))
          if (Vote(r).isOpen) r.subject: votersOf(r.subject),
      },
    );
  }

  /// The member cards that vote in [vote]: the members of the gremium of its
  /// meeting; for the raad (or without one) every council member.
  List<String> votersOf(String vote) => _votersIn(meetingAbout(vote));

  List<String> _votersIn(Meeting? meeting) {
    final g = gremium(meeting?.gremium);
    if (g != null && g.kind != GremiumKind.raad && g.members.isNotEmpty) {
      return g.members;
    }
    return [
      for (final r in _of(OmClass.member))
        if (rolesOf(Member(r)).contains(MemberAccess.raadslid)) r.subject,
    ];
  }

  /// Writes the lists of [plan] where they differ, and moves documents out of
  /// a geheim folder of the old layout. Only the clerk can: for anyone else
  /// the server refuses the commits, so this does nothing then. Returns how
  /// many resources changed.
  Future<int> applyRights() {
    // One run at a time: a claim arriving during a run starts the next.
    final run = _applying.then((_) => _applyRights());
    _applying = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<void> _applying = Future.value();

  /// Photos and the logo that were read before, by File, so a list does not
  /// flicker.
  final pictures = <String, Uint8List>{};

  /// The log entry being written, if any (see [ClerkLog]).
  Future<void>? _logging;

  Future<int> _applyRights() async {
    final clerk = isClerk;
    if (clerk) {
      await _leaveOldGeheimFolders();
      await _linkClaims();
    }
    final input = rightsInput();
    var changed = 0;
    for (final g in plan(input)) {
      final r = _all[g.subject] ?? await store.getResourceOrNull(g.subject);
      if (r == null) continue;
      // The clerk keeps every list but a fractie's; a fractie's own members
      // keep theirs (the clerk does not read a fractie drive).
      final fractie = input.fracties.containsKey(g.subject);
      // A new fractie nobody joined yet: handed over now, its drive would be
      // nobody's.
      if (fractie && (g.write?.isEmpty ?? true)) continue;
      // A drive without lists is a local one, mine.
      final writers = r.getLinks(Props.write);
      if (fractie ? !(writers.isEmpty || writers.contains(me.agent)) : !clerk) {
        continue;
      }
      var dirty = false;
      for (final (prop, want) in [
        (Props.read, g.read),
        (Props.write, g.write),
        (Props.append, g.append),
      ]) {
        if (want == null) continue;
        final has = r.getLinks(prop).toSet();
        if (has.length == want.length && has.containsAll(want)) continue;
        r.set(prop, want.toList()..sort());
        dirty = true;
      }
      if (!dirty) continue;
      try {
        await r.save();
      } on StoreException catch (e) {
        // A server refuses a list I may not set; the others still go.
        debugPrint('[rights] ${g.subject}: $e');
        continue;
      }
      _all[g.subject] = r;
      changed++;
    }
    if (changed > 0) _notify();
    return changed;
  }

  // Joining. See join.dart.

  /// A claim under [card] for a join link: new, or one nobody opened yet.
  Future<String> claimFor(String card) async {
    for (final r in _of(OmClass.claim)) {
      if (r.getLink(Props.parent) == card && _claimant(r) == null) {
        return r.subject;
      }
    }
    final r = await _create(card, OmClass.claim, {
      Props.name: 'Koppeling',
      Props.write: ({...clerkAgents, me.agent}.toList()..sort()),
    });
    return r.subject;
  }

  /// The agent that opened the invite for [claim]: a writer who is not a
  /// clerk (nor me).
  String? _claimant(Resource claim) {
    final clerks = {...clerkAgents, me.agent};
    for (final a in claim.getLinks(Props.write)) {
      if (!clerks.contains(a)) return a;
    }
    return null;
  }

  /// The fractie drive of [card]'s party: its fractie gremium's drive, or
  /// mine when it is my party.
  String? caucusFor(String card) {
    final party = member(card)?.party ?? '';
    if (party.isEmpty) return null;
    for (final g in gremia) {
      if (g.kind == GremiumKind.fractie && g.name == party && g.drive != null) {
        return g.drive;
      }
    }
    return party == me.party ? drives.caucus : null;
  }

  /// Whether someone opened a join link for [card] and is linked to it.
  bool joined(String card) =>
      member(card) != null && agentOf(member(card)!) != null;

  /// Puts on each card the agent that opened its newest claim.
  Future<void> _linkClaims() async {
    for (final r in _of(OmClass.claim).toList()) {
      final card = _all[r.getLink(Props.parent) ?? ''];
      final agent = _claimant(r);
      if (card == null || agent == null || !card.isA(OmClass.member)) continue;
      if (card.getLink(OmProp.agent) == agent) continue;
      card.set(OmProp.agent, LinkValue(agent));
      await _save(card);
    }
  }

  /// The first layout kept geheim documents in folders inside the
  /// confidential drive. Now that drive is read by every council member, so
  /// they move to their own drives before its read list widens.
  Future<void> _leaveOldGeheimFolders() async {
    if (_confidential == null) return;
    for (final r in _of(Classes.folder).toList()) {
      if (r.getLink(Props.parent) != _confidential) continue;
      final readers = r.getLinks(Props.read).toList();
      for (final d in _of(OmClass.document).toList()) {
        if (d.getLink(Props.parent) != r.subject) continue;
        final doc = Doc(d);
        if (secrecyOfDoc(doc) == Secrecy.geheim) {
          await _place(doc, readers: readers);
        } else {
          await _moveTree(d, _confidential!);
        }
      }
    }
  }

  /// Puts [drive] on the cards of [members] and off those in [before] who
  /// are no longer in, so each member's app loads the drives it can read.
  Future<void> _listOnCards(
      String drive, List<String> before, List<String> members) async {
    for (final m in {...before, ...members}) {
      final card = _all[m];
      if (card == null) continue;
      final has = {...card.getLinks(OmProp.secretDrives)};
      final want = members.contains(m);
      if (has.contains(drive) == want) continue;
      want ? has.add(drive) : has.remove(drive);
      card.set(OmProp.secretDrives, has.toList());
      await _save(card);
      if (m == drives.me) await _followSecret(card);
    }
  }

  // Attenderen.

  /// Members who can be told something: the ones signed in with an agent.
  List<Member> get reachable => [
        for (final m in members)
          if (m.r.getLink(OmProp.agent) != null) m
      ];

  /// Tells the members [cards] about [about] (a meeting, agenda item or
  /// document): an Announcement under it, so only who may read it can get
  /// it. The server sends it to each one once, in the app and by mail.
  Future<void> sendAttendering({
    required String about,
    required String title,
    required Iterable<String> cards,
    String? body,
    bool actionRequired = false,
  }) async {
    final agents = {
      for (final c in cards)
        if (member(c)?.r.getLink(OmProp.agent) case final a?) a
    }..remove(me.r.getLink(OmProp.agent));
    if (agents.isEmpty) return;
    await announce(store,
        parent: about,
        title: title,
        recipients: agents.toList(),
        about: about,
        body: body,
        actionRequired: actionRequired);
  }
}

/// What a search is narrowed to, besides its words.
/// A place in a recording: where someone takes the floor, or where an agenda
/// item starts when there is no [speaker].
class Moment {
  const Moment(this.recording, this.start, {this.chapter, this.speaker});
  final Recording recording;
  final double start;
  final Chapter? chapter;
  final Speaker? speaker;
}

class SearchFilter {
  const SearchFilter({
    this.from,
    this.to,
    this.gremium,
    this.kinds = const {},
    this.types = const {},
  });
  final DateTime? from;
  final DateTime? to;
  final String? gremium;
  final Set<DocKind> kinds;
  final Set<SearchType> types;

  bool get isActive =>
      from != null ||
      to != null ||
      gremium != null ||
      kinds.isNotEmpty ||
      types.isNotEmpty;
}

enum SearchType {
  vergadering,
  agendapunt,
  stuk,
  dossier,
  toezegging,
  vraag,
  planning,
  opmerking,

  /// What was said in a recording (the transcript).
  gesproken;

  static SearchType? of(Resource r) => r.isA(AtomicNs.meeting)
      ? vergadering
      : r.isA(OmClass.agendaItem)
          ? agendapunt
          : r.isA(OmClass.document)
              ? stuk
              : r.isA(OmClass.dossier)
                  ? dossier
                  : r.isA(OmClass.commitment)
                      ? toezegging
                      : r.isA(OmClass.question)
                          ? vraag
                          : r.isA(OmClass.planned)
                              ? planning
                              : null;
}

/// Makes and edits documents written together: the Atomic node's own store
/// (`AtomicStore.createDocument` and `embedCall` of `atomic_sync_flutter`).
abstract interface class CoWriting {
  /// A document called [name] under [parent], its body written from the
  /// Markdown [text]. Returns its subject.
  Future<String> createDocument(String parent, String name, String text);

  /// A document called [name] under [parent] whose body is a copy of the
  /// document [source] (a template). Returns its subject.
  Future<String> createDocumentFrom(String parent, String name, String source);

  /// One store call of the document editor's page.
  Future<String> embedCall(String method, String argsJson);
}

/// Something the clerk may still have to do on an agenda.
enum GapKind { location, agenda, documents, file }

class Gap {
  const Gap(this.kind, {this.item, this.doc});
  final GapKind kind;
  final AgendaItem? item;
  final Doc? doc;
}
