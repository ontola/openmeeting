part of 'council.dart';

/// Why something is geheim, as the clerk wrote it down. In the concept drive,
/// which only the clerks read: the reason itself can give away what is geheim.
class SecrecyRecord extends View {
  SecrecyRecord(super.r);
  String? get about => link(OmProp.about);
  String get ground => text(OmProp.secrecyGround);
  String get reason => text(OmProp.secrecyReason);

  /// Who imposed it: college, burgemeester, raad or a commissie.
  String get by => text(OmProp.secrecyBy);
  DateTime? get since => time(OmProp.secrecySince);

  /// Until when, or what has to happen first. Neither lifts it: that takes a
  /// decision (Gemeentewet art. 89).
  DateTime? get until => time(OmProp.secrecyUntil);
  String get endsWhen => text(OmProp.secrecyEndsWhen);
  DateTime? get liftedAt => time(OmProp.secrecyLiftedAt);
}

/// A line of the register: a meeting, agenda item or document that is geheim.
class SecrecyEntry {
  const SecrecyEntry(this.view, this.source, this.record, this.since);
  final View view;

  /// What was made geheim: [view] itself, or the agenda item or meeting it is
  /// part of. The ground is written down there.
  final View source;
  final SecrecyRecord? record;
  final DateTime? since;

  bool get inherited => view.subject != source.subject;
  bool get complete =>
      record != null &&
      record!.ground.isNotEmpty &&
      record!.reason.isNotEmpty &&
      record!.by.isNotEmpty &&
      since != null &&
      (record!.until != null || record!.endsWhen.isNotEmpty);
  bool overdue(DateTime now) => record?.until?.isBefore(now) ?? false;
}

extension SecrecyRegister on Council {
  Iterable<SecrecyRecord> get _records =>
      _of(OmClass.secrecyRecord).map(SecrecyRecord.new);

  SecrecyRecord? secrecyRecord(String subject) => _records
      .where((r) => r.about == subject && r.liftedAt == null)
      .firstOrNull;

  /// Everything that is geheim now and that I can read, by its meeting, the
  /// latest first. It follows from what is geheim, not from what was written
  /// down, so nothing is missing from it.
  List<SecrecyEntry> get secrecyRegister {
    final out = <SecrecyEntry>[];
    void add(View v, View? source) {
      if (source == null) return;
      final record = secrecyRecord(source.subject);
      out.add(SecrecyEntry(v, source, record,
          record?.since ?? source.time(OmProp.secrecySince)));
    }

    View? ofMeeting(Meeting? m) =>
        m != null && secrecyOfMeeting(m) == Secrecy.geheim ? m : null;
    View? ofItem(AgendaItem? i) {
      for (var at = i, n = 0; at != null && n < 5; at = item(at.parent), n++) {
        if (at.secrecy == Secrecy.geheim) return at;
      }
      return ofMeeting(i == null ? null : meetingOf(i));
    }

    for (final m in _meetings.reversed) {
      add(m, ofMeeting(m));
      void docsOf(String at, View? closed) {
        for (final d in docs(at, withHeld: true, linked: false)) {
          add(d, d.secrecy == Secrecy.geheim ? d : closed);
        }
      }

      docsOf(m.subject, ofMeeting(m));
      for (final i in agenda(m.subject)) {
        add(i, ofItem(i));
        docsOf(i.subject, ofItem(i));
      }
    }
    return out;
  }

  /// What was geheim and is not any more, the latest first.
  List<SecrecyRecord> get liftedSecrecy =>
      _records.where((r) => r.liftedAt != null).toList()
        ..sort((a, b) => b.liftedAt!.compareTo(a.liftedAt!));

  /// Writes down why [subject] is geheim.
  Future<void> describeSecrecy(
    String subject, {
    required String ground,
    required String reason,
    required String by,
    DateTime? since,
    DateTime? until,
    String endsWhen = '',
  }) async {
    final about = _all[subject];
    if (about == null) return;
    final r = secrecyRecord(subject)?.r ??
        store.newResource(parent: await _conceptDrive(), isA: [
          OmClass.secrecyRecord
        ], props: {
          Props.name: about.getString(Props.name) ?? 'Geheimhouding',
          OmProp.about: LinkValue(subject),
        });
    void put(String prop, String text) =>
        text.trim().isEmpty ? r.remove(prop) : r.set(prop, text.trim());
    put(OmProp.secrecyGround, ground);
    put(OmProp.secrecyReason, reason);
    put(OmProp.secrecyBy, by);
    put(OmProp.secrecyEndsWhen, endsWhen);
    since == null
        ? r.remove(OmProp.secrecySince)
        : r.set(OmProp.secrecySince, since);
    until == null
        ? r.remove(OmProp.secrecyUntil)
        : r.set(OmProp.secrecyUntil, until);
    await _save(r);
  }

  /// Sets the secrecy of [r] without saving it, with the day it became geheim.
  void _setSecrecy(Resource r, Secrecy to) {
    final was = r.getString(OmProp.secrecy);
    r.set(OmProp.secrecy, to.name);
    if (to != Secrecy.geheim) {
      r.remove(OmProp.secrecySince);
    } else if (was != to.name) {
      r.set(OmProp.secrecySince, DateTime.now());
    }
  }

  /// Closes the record of [r] when it is not geheim any more; it stays in the
  /// register as lifted.
  Future<void> _closeSecrecy(Resource r) async {
    if (r.getString(OmProp.secrecy) == Secrecy.geheim.name) return;
    final record = secrecyRecord(r.subject)?.r;
    if (record == null) return;
    record.set(OmProp.secrecyLiftedAt, DateTime.now());
    await _save(record);
  }
}
