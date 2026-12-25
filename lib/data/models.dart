import 'dart:typed_data';

import 'package:atomic_sync/atomic_sync.dart';

import 'annotations.dart';
import 'ns.dart';

/// Typed read-only views on the Atomic resources OpenMeeting shows. Each wraps
/// one [Resource]; writes go through the `Council`.
abstract class View {
  View(this.r);
  final Resource r;
  String get subject => r.subject;
  String get name => r.getString(Props.name) ?? '';
  String get description => r.getString(Props.description) ?? '';
  String? get parent => r.getLink(Props.parent);
  int get sortOrder => _int(r.get(Props.sortOrder)) ?? 0;

  DateTime? time(String prop) => switch (r.get(prop)) {
        TimestampValue t => t.dateTime.toLocal(),
        IntegerValue i => DateTime.fromMillisecondsSinceEpoch(i.value),
        _ => null,
      };

  String text(String prop) => r.getString(prop) ?? '';
  String? link(String prop) => r.getLink(prop);
  List<String> links(String prop) => r.getLinks(prop);

  /// On an agenda item or a meeting: documents of another agenda.
  List<String> get linkedDocs => links(OmProp.linkedDocuments);

  static int? _int(Value? v) => switch (v) {
        IntegerValue i => i.value,
        FloatValue f => f.value.round(),
        _ => null,
      };

  static double? _num(Value? v) => switch (v) {
        IntegerValue i => i.value.toDouble(),
        FloatValue f => f.value,
        _ => null,
      };

  @override
  bool operator ==(Object other) =>
      other is View &&
      other.runtimeType == runtimeType &&
      other.subject == subject;
  @override
  int get hashCode => subject.hashCode;
}

enum GremiumKind { raad, commissie, fractie, college }

class Gremium extends View {
  Gremium(super.r);
  GremiumKind get kind =>
      GremiumKind.values.firstWhere((k) => k.name == text(OmProp.gremiumKind),
          orElse: () => GremiumKind.commissie);
  List<String> get members => links(OmProp.members);

  /// Openbaar (default) or geheim. A geheim gremium lives in its own [drive]
  /// with its meetings: who is not a member cannot read that it exists.
  Secrecy get secrecy => secrecyOf(this);
  bool get secret => secrecy == Secrecy.geheim;
  String? get drive => link(OmProp.gremiumDrive);

  /// The agenda a new meeting starts with. Empty: none.
  List<StandardItem> get standardAgenda =>
      StandardItem.listFromJson(r.getJson(OmProp.standardAgenda));

  /// The gremium's colour as 0xRRGGBB, for its chip and stripe.
  int get color => int.tryParse(text(OmProp.color), radix: 16) ?? 0x6B6B6B;
}

/// An item of a gremium's standard agenda, with its sub-items.
class StandardItem {
  const StandardItem(this.name,
      {this.kind = ItemKind.bespreekpunt,
      this.description = '',
      this.items = const []});
  final String name;
  final ItemKind kind;
  final String description;
  final List<StandardItem> items;

  static List<StandardItem> listFromJson(Object? json) => [
        if (json is List)
          for (final e in json)
            if (e is Map && e['name'] is String)
              StandardItem(e['name'] as String,
                  kind: ItemKind.values.firstWhere((k) => k.name == e['kind'],
                      orElse: () => ItemKind.bespreekpunt),
                  description: '${e['description'] ?? ''}',
                  items: listFromJson(e['items'])),
      ];

  Map<String, Object?> toJson() => {
        'name': name,
        'kind': kind.name,
        if (description.isNotEmpty) 'description': description,
        if (items.isNotEmpty) 'items': [for (final i in items) i.toJson()],
      };
}

/// How often a new meeting repeats.
enum Repeat {
  none('Niet'),
  weekly('Elke week'),
  biweekly('Elke twee weken'),
  monthly('Elke maand');

  const Repeat(this.label);
  final String label;

  /// The first [count] dates from [start], at the same time of day. Monthly
  /// keeps the weekday: the second Tuesday stays the second Tuesday, the
  /// fifth becomes the last.
  List<DateTime> dates(DateTime start, int count) {
    DateTime day(int y, int m, int d) =>
        DateTime(y, m, d, start.hour, start.minute);
    if (this == none) return [start];
    if (this != monthly) {
      final step = this == weekly ? 7 : 14;
      return [
        for (var i = 0; i < count; i++)
          day(start.year, start.month, start.day + i * step)
      ];
    }
    final nth = (start.day - 1) ~/ 7;
    return [
      for (var i = 0; i < count; i++)
        () {
          final first = DateTime(start.year, start.month + i);
          final offset = (start.weekday - first.weekday) % 7;
          final last = DateTime(first.year, first.month + 1, 0).day;
          var d = 1 + offset + nth * 7;
          if (d > last) d -= 7;
          return day(first.year, first.month, d);
        }()
    ];
  }
}

/// A person: a council member, alderman or clerk. [agent] is the Atomic
/// agent that signs as this person.
class Member extends View {
  Member(super.r);
  String get agent => link(OmProp.agent) ?? subject;
  String get party => text(OmProp.party);
  String get role => text(OmProp.role);
  String get initials {
    final parts = name.split(' ').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return (parts.first[0] + (parts.length > 1 ? parts.last[0] : ''))
        .toUpperCase();
  }
}

enum MeetingState { planned, ended, cancelled }

/// A meeting (vergadering): an Atomic Meeting with the RIS properties.
class Meeting extends View {
  Meeting(super.r);
  String? get gremium => link(OmProp.gremium);
  DateTime get startsAt => time(OmProp.startsAt) ?? DateTime(2000);
  DateTime? get endsAt => time(OmProp.endsAt);
  String get location => text(OmProp.location);

  /// A meeting with an agenda, or something else on the calendar.
  CalendarKind get kind =>
      CalendarKind.values.firstWhere((k) => k.name == text(OmProp.calendarKind),
          orElse: () => CalendarKind.vergadering);

  /// Whether members can sign up for it.
  bool get signUp =>
      switch (r.get(OmProp.signUp)) { BooleanValue b => b.value, _ => false };

  /// Openbaar (default), besloten (the council) or geheim (only its
  /// participants), as the clerk chose. Use `Council.secrecyOfMeeting` for
  /// what applies.
  Secrecy get secrecy => secrecyOf(this);

  /// Who the clerk picked. Empty: the members of the gremium. Use
  /// `Council.participants` for who takes part.
  List<String> get participants => links(OmProp.participants);
  MeetingState get state => text(OmProp.meetingStatus) == 'geannuleerd'
      ? MeetingState.cancelled
      : time(AtomicNs.meetingEndedAt) != null
          ? MeetingState.ended
          : MeetingState.planned;
}

/// What is on the calendar: a meeting with its agenda, the announcement of a
/// gathering, or another event.
enum CalendarKind { vergadering, aankondiging, evenement }

enum ItemKind { kop, hamerstuk, bespreekpunt }

/// Who may read an agenda item or document. Openbaar is the default;
/// besloten is for the members of the council, geheim for named people.
enum Secrecy { openbaar, besloten, geheim }

Secrecy secrecyOf(View v) =>
    Secrecy.values.firstWhere((s) => s.name == v.text(OmProp.secrecy),
        orElse: () => Secrecy.openbaar);

/// The stricter of two levels.
Secrecy stricter(Secrecy a, Secrecy b) => a.index >= b.index ? a : b;

class AgendaItem extends View {
  AgendaItem(super.r);
  String get number => text(OmProp.itemNumber);
  ItemKind get kind =>
      ItemKind.values.firstWhere((k) => k.name == text(OmProp.itemKind),
          orElse: () => ItemKind.bespreekpunt);
  String get decision => text(OmProp.decision);

  /// The agenda items that were merged into this one and are gone.
  List<String> get mergedFrom => links(OmProp.mergedFrom);
  Secrecy get secrecy => secrecyOf(this);
}

/// ODS `Informatieobjecttype`, plus [initiatiefvoorstel] and [bijlage], which
/// ODS gives no type of their own.
enum DocKind {
  voorstel,
  besluitvormingsstuk,
  // ignore: constant_identifier_names
  ingekomen_stuk,
  mededeling,
  motie,
  amendement,
  initiatiefvoorstel,
  bijlage,
}

/// The largest file the app takes, in bytes.
const maxFileSize = 64 * 1024 * 1024;

/// A file picked to upload: its file name, type and bytes.
class PickedFile {
  PickedFile(this.name, this.bytes, {String? mimetype})
      : mimetype = mimetype ?? mimetypeOf(name);
  final String name;
  final Uint8List bytes;
  final String mimetype;

  bool get isPdf => mimetype == 'application/pdf';
  bool get isImage => mimetype.startsWith('image/');

  /// The file name without its extension, as a document title.
  String get title => name.replaceFirst(RegExp(r'\.[A-Za-z0-9]{1,5}$'), '');
}

/// The media type of a file, by its extension. `application/octet-stream`
/// when it is not one a council usually gets.
String mimetypeOf(String filename) {
  final ext =
      filename.contains('.') ? filename.split('.').last.toLowerCase() : '';
  return switch (ext) {
    'pdf' => 'application/pdf',
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'gif' => 'image/gif',
    'webp' => 'image/webp',
    'heic' => 'image/heic',
    'txt' => 'text/plain',
    'csv' => 'text/csv',
    'md' => 'text/markdown',
    'html' || 'htm' => 'text/html',
    'doc' => 'application/msword',
    'docx' =>
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls' => 'application/vnd.ms-excel',
    'xlsx' =>
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'ppt' => 'application/vnd.ms-powerpoint',
    'pptx' =>
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'odt' => 'application/vnd.oasis.opendocument.text',
    'ods' => 'application/vnd.oasis.opendocument.spreadsheet',
    'odp' => 'application/vnd.oasis.opendocument.presentation',
    'zip' => 'application/zip',
    'mp3' => 'audio/mpeg',
    'mp4' => 'video/mp4',
    _ => 'application/octet-stream',
  };
}

/// An uploaded Atomic `File`: its name, type and size.
class FileInfo extends View {
  FileInfo(super.r);
  String get filename => text(Props.filename);
  String get mimetype => text(Props.mimetype);
  int get size => View._int(r.get(Props.filesize)) ?? 0;
  bool get isPdf => mimetype == 'application/pdf';
  bool get isImage => mimetype.startsWith('image/');
}

class Doc extends View {
  Doc(super.r);
  String get url => text(OmProp.documentUrl);

  /// The uploaded file (usually a PDF), an Atomic `File` under this
  /// document.
  String? get file => link(OmProp.file);
  DocKind get kind =>
      DocKind.values.firstWhere((k) => k.name == text(OmProp.docKind),
          orElse: () => DocKind.bijlage);
  int get pages => View._int(r.get(OmProp.pages)) ?? 0;
  Secrecy get secrecy => secrecyOf(this);

  /// The clerk keeps it back: only they read it, also on a published agenda.
  bool get heldBack =>
      switch (r.get(OmProp.heldBack)) { BooleanValue b => b.value, _ => false };

  /// What it is a document of: the parent, or for one in a drive of its own
  /// (besloten, geheim, held back) what it is linked to. An agenda item, or
  /// the meeting itself when it is not on the agenda.
  String? get agendaItem => link(OmProp.agendaItem) ?? parent;
}

/// One agenda item on a recording's timeline.
class Chapter {
  const Chapter(
      {required this.start,
      this.end,
      required this.title,
      this.item,
      this.ori});
  final double start;
  final double? end;
  final String title;

  /// The agenda item (Atomic subject), when known.
  final String? item;

  /// The ORI id of the agenda item, as openbesluitvorming.nl gives it.
  final String? ori;

  static Chapter? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final start = raw['start'];
    if (start is! num) return null;
    return Chapter(
      start: start.toDouble(),
      end: (raw['end'] as num?)?.toDouble(),
      title: '${raw['title'] ?? ''}',
      item: raw['item'] as String?,
      ori: raw['ori'] as String?,
    );
  }

  Map<String, Object?> toJson() => {
        'start': start,
        if (end != null) 'end': end,
        'title': title,
        if (item != null) 'item': item,
        if (ori != null) 'ori': ori,
      };
}

/// A stretch of the transcript: what was said from [start] to [end] seconds.
class Segment {
  const Segment({required this.start, required this.end, required this.text});
  final double start;
  final double end;
  final String text;

  static Segment? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final start = raw['start'], end = raw['end'], text = raw['text'];
    if (start is! num || text is! String) return null;
    return Segment(
        start: start.toDouble(),
        end: (end as num?)?.toDouble() ?? start.toDouble(),
        text: text);
  }

  Map<String, Object?> toJson() => {'start': start, 'end': end, 'text': text};
}

/// Who has the floor from [start] seconds on: until the next speaker, or
/// [end] when set. The clerk marks them, during or after the meeting.
class Speaker {
  const Speaker(
      {required this.start, this.end, required this.name, this.member});
  final double start;
  final double? end;
  final String name;

  /// The person (Atomic subject of a member card), when known.
  final String? member;

  static Speaker? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final start = raw['start'];
    if (start is! num) return null;
    return Speaker(
      start: start.toDouble(),
      end: (raw['end'] as num?)?.toDouble(),
      name: '${raw['name'] ?? ''}',
      member: raw['member'] as String?,
    );
  }

  Map<String, Object?> toJson() => {
        'start': start,
        if (end != null) 'end': end,
        'name': name,
        if (member != null) 'member': member,
      };

  Speaker at(double seconds) =>
      Speaker(start: seconds, end: end, name: name, member: member);
}

/// A stretch cut out of a recording, from [start] to [end] seconds.
class Cut {
  const Cut(this.start, this.end);
  final double start;
  final double end;

  static Cut? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final start = raw['start'], end = raw['end'];
    if (start is! num || end is! num || end <= start) return null;
    return Cut(start.toDouble(), end.toDouble());
  }

  Map<String, Object?> toJson() => {'start': start, 'end': end};

  /// In order, with overlapping or touching stretches joined.
  static List<Cut> merge(Iterable<Cut> cuts) {
    final sorted = cuts.toList()..sort((a, b) => a.start.compareTo(b.start));
    final out = <Cut>[];
    for (final c in sorted) {
      if (out.isNotEmpty && c.start <= out.last.end) {
        final last = out.removeLast();
        out.add(Cut(last.start, c.end > last.end ? c.end : last.end));
      } else {
        out.add(c);
      }
    }
    return out;
  }

  @override
  bool operator ==(Object other) =>
      other is Cut && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);
}

/// A video or audio registration of a meeting (ORI `Recording`).
class Recording extends View {
  Recording(super.r);
  bool get isAudio => text(OmProp.mediaType) == 'audio';
  String get streamUrl => text(OmProp.streamUrl);
  String get mediaUrl => text(OmProp.mediaUrl);
  String get playerUrl => text(OmProp.playerUrl);
  Duration get duration =>
      Duration(seconds: View._int(r.get(OmProp.durationSeconds)) ?? 0);
  bool get machineTranscript => text(OmProp.transcriptKind) != 'corrected';
  String get transcriptUrl => text(OmProp.transcriptUrl);

  /// A broadcast of ours that runs now: watch it live, or from the start.
  bool get isLive => text(OmProp.broadcast) == 'live';

  /// One of our broadcasts, running or ended.
  bool get wasBroadcast => text(OmProp.broadcast).isNotEmpty;

  /// Time 0 on our recording's timeline, when known.
  DateTime? get recordedFrom => switch (View._int(r.get(OmProp.recordedFrom))) {
        final int ms => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
        null => null,
      };

  /// Where [now] is on the timeline of a broadcast that runs: what a mark set
  /// now points at. Zero when the start is unknown.
  double secondsAt(DateTime now) {
    final from = recordedFrom;
    if (from == null) return 0;
    final s = now.difference(from).inMilliseconds / 1000;
    return s < 0 ? 0 : s;
  }

  String get egressId => text(OmProp.egressId);

  /// After cutting: where it begins (0 when uncut) and ends (null: at the
  /// end of the file).
  double get clipStart => View._num(r.get(OmProp.clipStart)) ?? 0;
  double? get clipEnd => View._num(r.get(OmProp.clipEnd));

  /// The stretches cut out, in order, without overlap.
  late final List<Cut> cuts = Cut.merge(
      (r.getJson(OmProp.cuts) as List? ?? const [])
          .map(Cut.fromJson)
          .whereType<Cut>());

  /// Whether the clerk cut anything: begin, end or a stretch.
  bool get isCut => clipStart > 0 || clipEnd != null || cuts.isNotEmpty;

  /// Where playing on from [seconds] should be: past a cut stretch, at the
  /// begin when before it. Null when [seconds] is past the end.
  double? playable(double seconds) {
    var s = seconds < clipStart ? clipStart : seconds;
    for (final c in cuts) {
      if (c.start <= s && s < c.end) s = c.end;
    }
    final end = clipEnd;
    if (end != null && s >= end) return null;
    return s;
  }

  /// How long it plays after cutting, given the file's [whole] length.
  double playLength(double whole) {
    final end = clipEnd ?? whole;
    var out = end - clipStart;
    for (final c in cuts) {
      final from = c.start < clipStart ? clipStart : c.start;
      final to = c.end > end ? end : c.end;
      if (to > from) out -= to - from;
    }
    return out < 0 ? 0 : out;
  }

  late final List<Chapter> chapters = (r.getJson(OmProp.chapters) as List? ??
          const [])
      .map(Chapter.fromJson)
      .whereType<Chapter>()
      .toList()
    ..sort((a, b) => a.start.compareTo(b.start));

  late final List<Segment> _stored = (r.getJson(OmProp.segments) as List? ??
          const [])
      .map(Segment.fromJson)
      .whereType<Segment>()
      .toList()
    ..sort((a, b) => a.start.compareTo(b.start));

  late final List<Speaker> speakers = (r.getJson(OmProp.speakers) as List? ??
          const [])
      .map(Speaker.fromJson)
      .whereType<Speaker>()
      .toList()
    ..sort((a, b) => a.start.compareTo(b.start));

  List<Segment>? _fetched;

  /// The transcript: the stored segments, else the subtitles fetched from
  /// [transcriptUrl] (see [useSubtitles]).
  List<Segment> get segments =>
      _stored.isNotEmpty ? _stored : _fetched ?? const [];

  /// Whether the transcript still has to come from [transcriptUrl].
  bool get needsSubtitles =>
      _stored.isEmpty && _fetched == null && transcriptUrl.isNotEmpty;

  /// Takes the cues of the subtitles file as the transcript.
  void useSubtitles(List<Segment> cues) => _fetched = cues;

  /// The chapter at [seconds], if any.
  Chapter? chapterAt(double seconds) {
    Chapter? out;
    for (final c in chapters) {
      if (c.start <= seconds) out = c;
    }
    if (out?.end != null && seconds > out!.end!) return null;
    return out;
  }

  /// Who has the floor at [seconds], if marked.
  Speaker? speakerAt(double seconds) {
    Speaker? out;
    for (final s in speakers) {
      if (s.start <= seconds) out = s;
    }
    if (out?.end != null && seconds > out!.end!) return null;
    return out;
  }

  /// What is being said at [seconds], if anything.
  Segment? segmentAt(double seconds) {
    for (final s in segments) {
      if (s.start <= seconds && seconds < s.end) return s;
    }
    return null;
  }
}

/// ODS `StemKeuze` (without afwezig, which is the absence of a ballot).
enum Choice { voor, tegen, onthouden }

/// A vote (stemming) on a document; its children are the [Ballot]s, one per
/// member, each signed by that member.
class Vote extends View {
  Vote(super.r);
  String? get about => link(OmProp.about);

  /// The agenda item or meeting it was held in, when that is not the
  /// document's own.
  String? get agendaItem => link(OmProp.agendaItem);
  DateTime? get openedAt => time(OmProp.openedAt);
  DateTime? get closedAt => time(OmProp.closedAt);
  DateTime? get cancelledAt => time(OmProp.cancelledAt);
  bool get isCancelled => cancelledAt != null;
  bool get isOpen => openedAt != null && closedAt == null && !isCancelled;
  bool get isManual =>
      switch (r.get(OmProp.manual)) { BooleanValue b => b.value, _ => false };
  String get result => text(OmProp.voteResult);
  VoteOutcome? get outcome {
    final o = text(OmProp.voteOutcome);
    for (final v in VoteOutcome.values) {
      if (v.name == o) return v;
    }
    return null;
  }
}

/// The outcome of a closed vote. Staken: as many for as against (Gemeentewet
/// art. 32 decides what happens next; the app only records it).
enum VoteOutcome { aangenomen, verworpen, staken }

class Ballot extends View {
  Ballot(super.r);
  String? get voter => link(OmProp.voter);
  Choice? get choice {
    final c = text(OmProp.choice);
    for (final v in Choice.values) {
      if (v.name == c) return v;
    }
    return null;
  }
}

/// A comment on a document, in the caucus (fractie) drive: only the caucus
/// reads it.
/// An `Opmerking` resource, how comments were stored before they became
/// Atomic comments ([Remark]). Read, and migrated when they are mine.
class LegacyComment extends View {
  LegacyComment(super.r);
  String? get about => link(OmProp.about);
  String? get author => link(OmProp.author);
  String get body => text(OmProp.body);
  DateTime get postedAt => time(OmProp.postedAt) ?? DateTime(2000);
}

/// Who can read a [Remark]: the drive it lives in.
enum Channel {
  /// My caucus' drive: my fractie.
  fractie,

  /// My own drive: only me.
  prive,

  /// The council drive: every member.
  raad,

  /// The drive of a geheim gremium: its members. The only shared channel on
  /// what that gremium discusses.
  commissie,

  /// A drive of people picked by name: a [NoteGroup].
  groep;

  String get label => switch (this) {
        fractie => 'Fractie',
        prive => 'Privé',
        raad => 'Raad',
        commissie => 'Commissie',
        groep => 'Gekozen personen',
      };
}

/// Who reads what I write: a [channel], and for [Channel.groep] which one.
class Audience {
  const Audience(this.channel) : group = null;
  const Audience.group(String this.group) : channel = Channel.groep;

  static const prive = Audience(Channel.prive);
  static const fractie = Audience(Channel.fractie);

  final Channel channel;

  /// The drive of the [NoteGroup].
  final String? group;

  @override
  bool operator ==(Object other) =>
      other is Audience && other.channel == channel && other.group == group;

  @override
  int get hashCode => Object.hash(channel, group);

  @override
  String toString() => 'Audience(${channel.name}${group ?? ''})';
}

/// A comment (reactie) on anything: a meeting, agenda item, document or vote.
/// An Atomic comment (an entry of a `ChatLog` page about the thing), or an
/// old `Opmerking` resource ([legacy]).
class Remark {
  Remark({
    required this.id,
    required this.about,
    required this.author,
    required this.member,
    required this.mine,
    required this.text,
    required this.at,
    required this.to,
    this.replyTo,
    this.editedAt,
    this.mentions = const [],
    this.legacy = false,
    this.spot,
  });

  /// The Atomic comment id, or the subject of a legacy resource.
  final String id;
  final String about;

  /// The agent who wrote it.
  final String author;

  /// The member card of [author], when known.
  final Member? member;
  final bool mine;

  /// Markdown with mention markup ([Comment.mention]).
  final String text;
  final DateTime at;
  final Audience to;
  Channel get channel => to.channel;
  final String? replyTo;
  final DateTime? editedAt;

  /// Subjects mentioned: member cards or agents.
  final List<String> mentions;
  final bool legacy;

  /// Where on the PDF the comment is placed, when it is (a note).
  final PdfSpot? spot;

  /// [text] with mentions as `@Naam`.
  String get plain => Comment.plain(text);
}

/// One author's annotations on one page of a document: an Atomic Canvas.
class Annotations extends View {
  Annotations(super.r, {required this.to});

  /// Who sees them: only me, or whoever reads the drive they are in.
  final Audience to;
  bool get shared => to != Audience.prive;
  String? get about => link(OmProp.about);
  String? get author => link(OmProp.author);

  /// The version of the document's file it was drawn on.
  String? get file => link(OmProp.file);
  int get page => View._int(r.get(OmProp.page)) ?? 1;
  List<CanvasStroke> get strokes =>
      CanvasStroke.listFromJson(r.getJson(CanvasNs.strokeData));
}

/// A document the caucus writes together (an Atomic `DocumentV2`): a motion,
/// an amendment, written questions, or anything else. It starts on its own in
/// the caucus drive; it can be linked to an agenda item, and filed with the
/// council, which moves it under the item as a [Doc] (a Stuk).
class Draft extends View {
  Draft(super.r);

  /// Motie or amendement, from the template it started from; [DocKind.bijlage]
  /// for anything else.
  DocKind get kind =>
      DocKind.values.firstWhere((k) => k.name == text(OmProp.docKind),
          orElse: () => DocKind.bijlage);

  /// The agenda item it is about, if linked.
  String? get agendaItem => link(OmProp.agendaItem);

  /// Filed with the council: a Stuk under its agenda item.
  bool get filed => r.isA(OmClass.document);
}

/// A themadossier (see [OmClass.dossier]).
class Dossier extends View {
  Dossier(super.r);
  String get searchTerms => text(OmProp.searchTerms);
}

/// One part of a [Dossier]: a link to something of the council ([about]), or
/// an event with its own name, [date] and perhaps a [url].
class DossierEntry extends View {
  DossierEntry(super.r);
  String? get about => link(OmProp.about);
  DateTime? get date => time(OmProp.eventDate);
  String get url => text(OmProp.documentUrl);
}

/// How far something the council is waiting for has come.
enum FollowUpStatus { open, loopt, afgedaan }

/// What the council is waiting for: a toezegging, a motion that was carried,
/// or the answer to written questions. Each has a status, a term and someone who carries it out.
class FollowUp extends View {
  FollowUp(super.r);
  bool get isMotion => r.isA(OmClass.document);
  bool get isQuestion => r.isA(OmClass.question);
  FollowUpStatus get status => FollowUpStatus.values.firstWhere(
      (s) => s.name == text(OmProp.followUpStatus),
      orElse: () => FollowUpStatus.open);
  bool get settled => status == FollowUpStatus.afgedaan;
  DateTime? get due => time(OmProp.dueDate);
  String? get responsible => link(OmProp.responsible);
  String get note => text(OmProp.followUpNote);
  DateTime? get settledAt => time(OmProp.settledAt);

  /// Not settled after its last day ended.
  bool overdue(DateTime now) {
    final d = due;
    return !settled &&
        d != null &&
        d.isBefore(DateTime(now.year, now.month, now.day));
  }
}

/// Written questions to the college. How they stand and the answer are in
/// [FollowUp].
class Question extends FollowUp {
  Question(super.r);
  DateTime? get submittedAt => time(OmProp.submittedAt);
}

/// What the council does with a planned subject.
enum PlanKind { besluit, bespreking, informatie }

/// A subject on the long-term agenda, planned for a [month].
class PlanTopic extends View {
  PlanTopic(super.r);
  DateTime? get month => time(OmProp.plannedFor);
  PlanKind get kind =>
      PlanKind.values.firstWhere((k) => k.name == text(OmProp.planKind),
          orElse: () => PlanKind.bespreking);
  String? get gremium => link(OmProp.gremium);
  String? get responsible => link(OmProp.responsible);

  /// The agenda item it became, once it was put on an agenda.
  String? get agendaItem => link(OmProp.agendaItem);
}
