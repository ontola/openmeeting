part of 'council.dart';

/// One line of a dossier's timeline: the [entry] and, for a link, the
/// [target] it points to.
class DossierLine {
  DossierLine(this.entry, this.target, this.when);
  final DossierEntry entry;

  /// The meeting, agenda item or document; null for an event.
  final Resource? target;

  /// The day of the target's meeting, or of the event.
  final DateTime? when;
}

/// Themadossiers: the clerk gathers what the council did on one subject.
///
/// A dossier holds links, never copies, so a change to an agenda item shows
/// in every dossier it is in. The dossiers are in the council drive, which
/// every member reads; an entry for a besloten document is only its opaque
/// id, and who cannot read the document does not see the entry.
extension Dossiers on Council {
  /// The dossiers, by name; the sub-themes of [parent] when given.
  List<Dossier> dossiers({String? parent}) => _of(OmClass.dossier)
      .where((r) {
        final up = r.getLink(Props.parent);
        return parent == null ? dossier(up) == null : up == parent;
      })
      .map(Dossier.new)
      .toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  Dossier? dossier(String? subject) {
    final r = resource(subject);
    return r == null || !r.isA(OmClass.dossier) ? null : Dossier(r);
  }

  Iterable<DossierEntry> _entries(String dossier) => _of(OmClass.dossierEntry)
      .where((r) => r.getLink(Props.parent) == dossier)
      .map(DossierEntry.new);

  /// The parts of [dossier] I can read, newest first, narrowed to those
  /// matching [query] ([SearchQuery] syntax): in the names and texts, an
  /// agenda item's documents and decision, and what was said about it.
  List<DossierLine> timeline(String dossier, [String query = '']) {
    final q = SearchQuery.parse(query);
    final lines = <DossierLine>[];
    for (final e in _entries(dossier)) {
      final target = resource(e.about);
      if (e.about != null && target == null) continue;
      if (!q.isEmpty &&
          !q.matches(_dossierText(e, target), _dossierFiles(target))) {
        continue;
      }
      lines.add(
          DossierLine(e, target, target == null ? e.date : _whenOf(target)));
    }
    final undated = DateTime(0);
    return lines
      ..sort((a, b) => (b.when ?? undated).compareTo(a.when ?? undated));
  }

  String _dossierText(DossierEntry e, Resource? target) {
    String of(Resource r) => [
          r.getString(Props.name) ?? '',
          r.getString(Props.description) ?? '',
          r.getString(OmProp.decision) ?? '',
          r.getString(OmProp.followUpNote) ?? '',
        ].join('\n');
    final item = this.item(target?.subject);
    final spoken = item == null ? null : recordingOf(item);
    return [
      of(e.r),
      if (target != null) of(target),
      if (item != null)
        for (final d in docs(item.subject)) of(d.r),
      if (spoken case (final rec, final ch)?)
        for (final s in rec.segments)
          if (s.start >= ch.start && (ch.end == null || s.start < ch.end!))
            s.text,
    ].join('\n');
  }

  /// The text of the files of [target]: a document, or an agenda item's.
  String _dossierFiles(Resource? target) {
    if (target == null) return '';
    return [
      if (target.isA(OmClass.document)) _textOf(Doc(target))?.lower ?? '',
      if (target.isA(OmClass.agendaItem))
        for (final d in docs(target.subject)) _textOf(d)?.lower ?? '',
    ].join('\n');
  }

  /// The dossiers [about] is in, by name.
  List<Dossier> dossiersOf(String about) => {
        for (final r in _of(OmClass.dossierEntry))
          if (r.getLink(OmProp.about) == about)
            if (dossier(r.getLink(Props.parent)) case final d?) d
      }.toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  /// Whether [subject] may be put in a dossier: a meeting, agenda item or
  /// document of the whole council. Not what is geheim or a fractie's own.
  bool canBeInDossier(String subject) {
    final r = resource(subject);
    if (r == null) return false;
    final secrecy = switch (SearchType.of(r)) {
      SearchType.vergadering => secrecyOfMeeting(Meeting(r)),
      SearchType.vraag || SearchType.planning => Secrecy.openbaar,
      SearchType.agendapunt => secrecyOfItem(AgendaItem(r)),
      SearchType.stuk => secrecyOfDoc(Doc(r)),
      _ => Secrecy.geheim,
    };
    if (secrecy == Secrecy.geheim) return false;
    final drive = driveOf(subject);
    if (drive != drives.council && drive != _confidential) return false;
    final g = gremium(_meetingFor(r)?.gremium);
    return g == null || (!g.secret && g.kind != GremiumKind.fractie);
  }

  /// Agenda items and loose documents that match the dossier's search terms
  /// (or its name) and are not in it yet, newest first. A document is left
  /// out when its agenda item is in the dossier or suggested itself.
  List<Resource> dossierSuggestions(String subject, {int limit = 5}) {
    final d = dossier(subject);
    if (d == null) return const [];
    final q = SearchQuery.parse(d.searchTerms.isEmpty ? d.name : d.searchTerms);
    if (q.anyOf.isEmpty) return const [];
    // Not in files: a word somewhere in a long document says little about its
    // subject.
    final hits = _byDate(_matching(
        q,
        const SearchFilter(types: {
          SearchType.agendapunt,
          SearchType.stuk,
          SearchType.vraag,
          SearchType.planning,
        })));
    final covered = {
      for (final e in _entries(subject)) e.about,
      for (final r in hits)
        if (r.isA(OmClass.agendaItem)) r.subject,
    };
    final linked = {for (final e in _entries(subject)) e.about};
    return hits
        .where((r) =>
            !linked.contains(r.subject) &&
            !(r.isA(OmClass.document) && covered.contains(Doc(r).agendaItem)) &&
            canBeInDossier(r.subject))
        .take(limit)
        .toList();
  }

  /// A new dossier, or a sub-theme of [parent]. Returns its subject.
  Future<String> addDossier(
      {required String name,
      String description = '',
      String searchTerms = '',
      String? parent}) async {
    final title = name.trim();
    if (title.isEmpty) throw ArgumentError('Geef het dossier een naam');
    final r =
        await _create(parent ?? await _folder('Dossiers'), OmClass.dossier, {
      Props.name: title,
      if (description.trim().isNotEmpty) Props.description: description.trim(),
      if (searchTerms.trim().isNotEmpty) OmProp.searchTerms: searchTerms.trim(),
    });
    return r.subject;
  }

  Future<void> updateDossier(String subject,
      {required String name,
      required String description,
      required String searchTerms}) async {
    final r = _all[subject];
    if (r == null) return;
    if (name.trim().isNotEmpty) r.set(Props.name, name.trim());
    for (final (prop, value) in [
      (Props.description, description.trim()),
      (OmProp.searchTerms, searchTerms.trim()),
    ]) {
      value.isEmpty ? r.remove(prop) : r.set(prop, value);
    }
    await _save(r);
  }

  /// Puts [about] in [dossier]; nothing happens when it is in there already.
  Future<void> addToDossier(String dossier, String about) async {
    if (!canBeInDossier(about)) {
      throw StateError('Dit kan niet in een dossier dat de hele raad leest');
    }
    if (_entries(dossier).any((e) => e.about == about)) return;
    await _create(
        dossier, OmClass.dossierEntry, {OmProp.about: LinkValue(about)});
  }

  /// Files [about], just made, in [dossier]: now, or for a concept when it is
  /// published. Null takes back what was planned for a concept.
  Future<void> fileInDossier(String about, String? dossier) async {
    final r = _all[about];
    if (r == null) return;
    if (!isConcept(about)) {
      if (dossier != null) await addToDossier(dossier, about);
      return;
    }
    if (r.getLink(OmProp.plannedDossier) == dossier) return;
    dossier == null
        ? r.remove(OmProp.plannedDossier)
        : r.set(OmProp.plannedDossier, LinkValue(dossier));
    await _save(r);
  }

  /// Whether [about] can go in a dossier, now or once it is published.
  bool canPlanDossier(String about) =>
      isConcept(about) || canBeInDossier(about);

  /// The dossier the concept [about] goes in when it is published.
  String? plannedDossier(String? about) =>
      dossier(resource(about)?.getLink(OmProp.plannedDossier))?.subject;

  /// Puts what was just published in the dossiers planned for it.
  Future<void> _filePlanned(Iterable<String> published) async {
    for (final s in published.toList()) {
      final r = _all[s];
      final to = plannedDossier(s);
      // What is geheim now keeps its plan: the council reads the dossier.
      if (r == null || to == null || !canBeInDossier(s)) continue;
      await addToDossier(to, s);
      r.remove(OmProp.plannedDossier);
      await _save(r);
    }
  }

  Future<void> removeFromDossier(String dossier, String about) async {
    for (final e in _entries(dossier).toList()) {
      if (e.about == about) await deleteTree(e.subject);
    }
  }

  /// An event in [dossier] that is not in the app itself, such as an evening
  /// with residents or a letter elsewhere on the web.
  Future<String> addDossierEvent(String dossier,
      {required String name,
      required DateTime date,
      String url = '',
      String description = ''}) async {
    final title = name.trim();
    if (title.isEmpty) throw ArgumentError('Geef de gebeurtenis een naam');
    final address = url.trim();
    if (address.isNotEmpty && !_isWebAddress(address)) {
      throw ArgumentError('Een webadres begint met https://');
    }
    final r = await _create(dossier, OmClass.dossierEntry, {
      Props.name: title,
      OmProp.eventDate: date,
      if (address.isNotEmpty) OmProp.documentUrl: address,
      if (description.trim().isNotEmpty) Props.description: description.trim(),
    });
    return r.subject;
  }

  static bool _isWebAddress(String s) {
    final uri = Uri.tryParse(s);
    return uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty;
  }
}
