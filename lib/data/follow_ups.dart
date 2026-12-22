part of 'council.dart';

/// What the council waits for: toezeggingen, carried motions and written
/// questions, with their status and term. The clerk keeps them up to date.
extension FollowUps on Council {
  /// Every toezegging and carried motion I can read: first what is not
  /// settled, by term (without a term last), then what is, latest first.
  List<FollowUp> get followUps {
    final all = [
      for (final r in _all.values)
        if (followUp(r.subject) case final f?) f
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
    if (r == null) return null;
    if (r.isA(OmClass.question)) return Question(r);
    return r.isA(OmClass.commitment) || isFollowedMotion(r)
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

  /// Who submitted [doc]: a motion, amendment or question.
  List<Member> submittersOf(View doc) => [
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

  Question? question(String? subject) {
    final r = resource(subject);
    return r == null || !r.isA(OmClass.question) ? null : Question(r);
  }

  /// Written questions. Returns their subject; the letter and the answer can
  /// go under it with [addDoc].
  Future<String> addQuestion(
      {required String name,
      required DateTime submittedAt,
      List<String> submitters = const [],
      String text = '',
      String? responsible,
      DateTime? due}) async {
    final title = name.trim();
    if (title.isEmpty) throw ArgumentError('Geef de vragen een titel');
    final r =
        await _create(await _folder('Schriftelijke vragen'), OmClass.question, {
      Props.name: title,
      OmProp.submittedAt: submittedAt,
      OmProp.followUpStatus: FollowUpStatus.open.name,
      if (submitters.isNotEmpty) OmProp.submitters: submitters,
      if (text.trim().isNotEmpty) Props.description: text.trim(),
      if (responsible != null) OmProp.responsible: LinkValue(responsible),
      if (due != null) OmProp.dueDate: due,
    });
    return r.subject;
  }

  Future<void> updateQuestion(String subject,
      {required String name,
      required DateTime submittedAt,
      required List<String> submitters,
      required String text}) async {
    final r = _all[subject];
    if (r == null) return;
    if (name.trim().isNotEmpty) r.set(Props.name, name.trim());
    r.set(OmProp.submittedAt, submittedAt);
    submitters.isEmpty
        ? r.remove(OmProp.submitters)
        : r.set(OmProp.submitters, submitters);
    text.trim().isEmpty
        ? r.remove(Props.description)
        : r.set(Props.description, text.trim());
    await _save(r);
  }

  /// Every motion, amendment, initiatiefvoorstel and set of written questions submitted to the
  /// whole council, newest first.
  List<Submission> get submissions => [
        for (final r in _all.values)
          if (r.isA(OmClass.question))
            Submission(Question(r), Question(r).submittedAt)
          else if (r.isA(OmClass.document) &&
              Doc(r).kind.submitted &&
              _forCouncil(_meetingFor(r)))
            Submission(Doc(r), _meetingFor(r)?.startsAt)
      ]..sort((a, b) {
          final byDate =
              (b.when ?? DateTime(0)).compareTo(a.when ?? DateTime(0));
          return byDate != 0 ? byDate : a.view.name.compareTo(b.view.name);
        });

  /// The documents of the whole council's meetings that are on an agenda, the
  /// latest meeting first.
  List<Doc> get allDocs {
    final at = {
      for (final r in _all.values)
        if (r.isA(OmClass.document) && !isConcept(r.subject))
          if (Doc(r) case final d)
            if (meetingOfDoc(d) case final m?)
              if (_forCouncil(m) && !isConcept(m.subject)) d: m
    };
    return at.keys.toList()
      ..sort((a, b) {
        final byDate = at[b]!.startsAt.compareTo(at[a]!.startsAt);
        if (byDate != 0) return byDate;
        final byMeeting = at[a]!.subject.compareTo(at[b]!.subject);
        return byMeeting != 0 ? byMeeting : a.name.compareTo(b.name);
      });
  }

  /// Whether [m] is of the whole council: not a fractie's, not geheim.
  bool _forCouncil(Meeting? m) {
    final g = gremium(m?.gremium);
    return g == null || (!g.secret && g.kind != GremiumKind.fractie);
  }

  /// Whether [r] may be in an exported list.
  bool exportable(Resource r) => isPublic(r) && _forCouncil(_meetingFor(r));
}

extension SubmittedKind on DocKind {
  /// Of a kind that council members submit, so it has submitters.
  bool get submitted => switch (this) {
        DocKind.motie ||
        DocKind.amendement ||
        DocKind.initiatiefvoorstel =>
          true,
        _ => false,
      };
}

/// A motion, amendment, initiatiefvoorstel ([Doc]) or written questions ([Question]).
class Submission {
  Submission(this.view, this.when);
  final View view;

  /// The day of its meeting, or that the questions were submitted.
  final DateTime? when;
}
