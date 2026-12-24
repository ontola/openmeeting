part of 'council.dart';

/// One document on more than one agenda, without a copy: it belongs to the
/// agenda it was added to, and the others list it.
extension LinkedDocs on Council {
  Iterable<Doc> _linkedDocs(String item) sync* {
    final r = resource(item);
    if (r == null) return;
    for (final s in r.getLinks(OmProp.linkedDocuments)) {
      final d = doc(s);
      // One that is not published yet only shows on its own agenda.
      if (d == null || _placeOf(d.r) == item || d.heldBack || isConcept(s)) {
        continue;
      }
      yield d;
    }
  }

  /// The other agenda items and meetings [doc] is on, as far as I can read
  /// them.
  List<String> linkedFrom(String doc) => [
        for (final r in _all.values)
          if ((r.isA(OmClass.agendaItem) || r.isA(AtomicNs.meeting)) &&
              r.getLinks(OmProp.linkedDocuments).contains(doc) &&
              _placeOf(_all[doc] ?? r) != r.subject)
            r.subject,
      ];

  /// The meeting of [place], an agenda item or the meeting itself.
  Meeting? _meetingAt(String? place) {
    final i = item(place);
    return i == null ? meeting(place) : meetingOf(i);
  }

  /// Every place of [doc] with its meeting, the first meeting first.
  List<(String, Meeting)> placesOf(Doc doc) => [
        for (final p in [
          if (doc.agendaItem != null) doc.agendaItem!,
          ...linkedFrom(doc.subject)
        ])
          if (_meetingAt(p) case final m?) (p, m),
      ]..sort((a, b) => a.$2.startsAt.compareTo(b.$2.startsAt));

  /// Why [doc] cannot also be on [target], an agenda item or a meeting, or
  /// null when it can.
  String? linkBlocked(String doc, String target) {
    final d = this.doc(doc);
    final to = _meetingAt(target);
    final from = d == null ? null : meetingOfDoc(d);
    if (d == null || to == null || from == null) {
      return 'Dit stuk of agendapunt bestaat niet meer.';
    }
    if (d.heldBack || isConcept(doc)) return 'Publiceer eerst het stuk.';
    if (placesOf(d).any((p) => p.$2.subject == to.subject)) {
      return 'Dit stuk staat al op deze agenda.';
    }
    final g = gremium(from.gremium);
    final closed = g != null && (g.secret || g.kind == GremiumKind.fractie);
    if (closed && to.gremium != from.gremium) {
      return 'Dit stuk is van een besloten groep.';
    }
    // Its readers were chosen for that one meeting.
    if (!(g?.secret ?? false) && secrecyOfDoc(d) == Secrecy.geheim) {
      return 'Een geheim stuk kan niet op een andere agenda.';
    }
    return null;
  }

  /// The documents that can also be on [target], the latest meeting first.
  List<Doc> linkableDocs(String target) => [
        for (final m in _meetings.reversed)
          for (final d in meetingDocs(m.subject, linked: false))
            if (linkBlocked(d.subject, target) == null) d,
      ];

  /// Puts [doc] on the agenda of [target] too. Who may read it stays the same.
  Future<void> linkDoc(String doc, String target) async {
    final blocked = linkBlocked(doc, target);
    if (blocked != null) throw StateError(blocked);
    final r = _all[target]!;
    r.set(OmProp.linkedDocuments,
        {...r.getLinks(OmProp.linkedDocuments), doc}.toList());
    await _save(r);
  }

  /// Takes [doc] off [target]; it stays on its own agenda.
  Future<void> unlinkDoc(String doc, String target) async {
    final r = _all[target];
    final links = r?.getLinks(OmProp.linkedDocuments) ?? const <String>[];
    if (r == null || !links.contains(doc)) return;
    final left = links.where((s) => s != doc).toList();
    left.isEmpty
        ? r.remove(OmProp.linkedDocuments)
        : r.set(OmProp.linkedDocuments, left);
    await _save(r);
  }

  /// The votes on [doc] that were held at [place], one of its agenda items.
  List<Vote> votesAt(String place, Doc doc) => [
        for (final v in votes(doc.subject))
          if ((v.agendaItem == null
                  ? doc.agendaItem
                  : current(v.agendaItem!)) ==
              place)
            v
      ];

  /// Where a vote on [doc] at [when] belongs: the meeting of that day, else
  /// the first one that is still to end, else the last.
  String? votingPlace(String doc, DateTime when) {
    final d = this.doc(doc);
    if (d == null) return null;
    final places = [
      for (final p in placesOf(d))
        if (!isConcept(p.$1)) p
    ];
    bool today(Meeting m) =>
        DateFormat('yMd').format(m.startsAt.toLocal()) ==
        DateFormat('yMd').format(when.toLocal());
    return (places.where((p) => today(p.$2)).firstOrNull ??
                places
                    .where((p) => p.$2.state != MeetingState.ended)
                    .firstOrNull ??
                places.lastOrNull)
            ?.$1 ??
        d.agendaItem;
  }

  /// Before [subject] is deleted: a document below it that is also elsewhere
  /// goes there, and no agenda keeps a link to a document that is deleted.
  Future<void> _keepLinkedDocs(String subject) async {
    final r = _all[subject];
    if (r == null) return;
    if (r.isA(OmClass.document)) {
      for (final p in linkedFrom(subject)) {
        await unlinkDoc(subject, p);
      }
      return;
    }
    final going = {subject};
    for (var n = -1; n != going.length;) {
      n = going.length;
      for (final i in _of(OmClass.agendaItem)) {
        if (going.contains(i.getLink(Props.parent))) going.add(i.subject);
      }
    }
    for (final g in going) {
      for (final d in docs(g, withHeld: true, linked: false)) {
        final left =
            linkedFrom(d.subject).where((p) => !going.contains(p)).toList();
        // Rather where it can be read already than on a concept.
        final to =
            left.where((p) => !isConcept(p)).firstOrNull ?? left.firstOrNull;
        if (to == null) continue;
        // Its votes stay those of the meeting that goes.
        for (final v in votes(d.subject).where((v) => v.agendaItem == null)) {
          v.r.set(OmProp.agendaItem, LinkValue(g));
          await _save(v.r);
        }
        await moveDocTo(d.subject, to);
      }
    }
  }
}
