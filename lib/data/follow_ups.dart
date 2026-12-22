part of 'council.dart';

/// What the council waits for: toezeggingen and carried motions, with their
/// status and term. The clerk keeps them up to date.
extension FollowUps on Council {
  /// Every toezegging and carried motion I can read: first what is not
  /// settled, by term (without a term last), then what is, latest first.
  List<FollowUp> get followUps {
    final all = [
      for (final r in _all.values)
        if (r.isA(OmClass.commitment) || isFollowedMotion(r)) FollowUp(r)
    ];
    final last = DateTime(9999);
    return all
      ..sort((a, b) {
        if (a.settled != b.settled) return a.settled ? 1 : -1;
        final byDate = a.settled
            ? (b.settledAt ?? DateTime(0)).compareTo(a.settledAt ?? DateTime(0))
            : (a.due ?? last).compareTo(b.due ?? last);
        return byDate != 0 ? byDate : a.name.compareTo(b.name);
      });
  }

  /// Whether [r] is a motion to follow: its latest vote carried it, or the
  /// clerk set a status (a motion carried without a vote in the app).
  bool isFollowedMotion(Resource r) {
    if (!r.isA(OmClass.document) || Doc(r).kind != DocKind.motie) return false;
    if (r.getString(OmProp.followUpStatus) != null) return true;
    final closed = votes(r.subject).where((v) => v.closedAt != null);
    if (closed.isEmpty) return false;
    final v = closed.last;
    // An imported vote has only its result in words.
    return v.outcome == VoteOutcome.aangenomen ||
        (v.outcome == null && v.result.toLowerCase().startsWith('aangenomen'));
  }

  /// The toezeggingen made at [item], in the order they were recorded.
  List<FollowUp> commitments(String item) => _sorted(_of(OmClass.commitment)
      .where((r) => r.getLink(Props.parent) == item)
      .map(FollowUp.new));

  FollowUp? followUp(String? subject) {
    final r = resource(subject);
    return r != null && (r.isA(OmClass.commitment) || isFollowedMotion(r))
        ? FollowUp(r)
        : null;
  }

  /// A toezegging made at [item]. Returns its subject.
  Future<String> addCommitment(String item,
      {required String name, String? responsible, DateTime? due}) async {
    final title = name.trim();
    if (title.isEmpty) throw ArgumentError('Schrijf op wat is toegezegd');
    final r = await _create(item, OmClass.commitment, {
      Props.name: title,
      OmProp.followUpStatus: FollowUpStatus.open.name,
      if (responsible != null) OmProp.responsible: LinkValue(responsible),
      if (due != null) OmProp.dueDate: due,
      Props.sortOrder: commitments(item).length,
    });
    return r.subject;
  }

  /// Sets how a toezegging or motion stands. Settling it records the day;
  /// opening it again clears that. [name] is for a toezegging only: a
  /// motion's title is the document's.
  Future<void> updateFollowUp(String subject,
      {String? name,
      required FollowUpStatus status,
      String? responsible,
      DateTime? due,
      String note = ''}) async {
    final r = _all[subject];
    if (r == null) return;
    final was = FollowUp(r);
    void put(String prop, Object? value) =>
        value == null ? r.remove(prop) : r.set(prop, value);
    if (name != null && name.trim().isNotEmpty && !was.isMotion) {
      r.set(Props.name, name.trim());
    }
    put(
        OmProp.settledAt,
        status != FollowUpStatus.afgedaan
            ? null
            : was.settledAt ?? DateTime.now());
    r.set(OmProp.followUpStatus, status.name);
    put(OmProp.responsible,
        responsible == null ? null : LinkValue(responsible));
    put(OmProp.dueDate, due);
    put(OmProp.followUpNote, note.trim().isEmpty ? null : note.trim());
    await _save(r);
  }

  /// Who submitted [doc], a motion or amendment.
  List<Member> submittersOf(Doc doc) => [
        for (final s in doc.links(OmProp.submitters))
          if (member(s) case final m?) m
      ];

  Future<void> setSubmitters(String doc, List<String> members) async {
    final r = _all[doc];
    if (r == null) return;
    members.isEmpty
        ? r.remove(OmProp.submitters)
        : r.set(OmProp.submitters, members);
    await _save(r);
  }
}
