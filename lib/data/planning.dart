part of 'council.dart';

/// What a line of the long-term agenda is.
enum PlanLineKind {
  onderwerp('Gepland onderwerp'),
  agendapunt('Agendapunt'),
  vergadering('Vergadering'),
  motie('Motie'),
  amendement('Amendement'),
  toezegging('Toezegging'),
  vraag('Schriftelijke vragen');

  const PlanLineKind(this.label);
  final String label;
}

/// How a line of the long-term agenda stands.
enum PlanStatus {
  gepland('Gepland'),
  geagendeerd('Op een agenda'),
  open('Open'),
  loopt('Loopt'),
  telaat('Te laat');

  const PlanStatus(this.label);
  final String label;
}

/// One line of the long-term agenda. Everything but a [PlanTopic] comes from
/// what is already in the app, so nothing is kept twice.
class PlanLine {
  PlanLine(this.kind, this.view, this.when,
      {this.meeting, this.responsible, this.dossiers = const []});
  final PlanLineKind kind;
  final View view;

  /// The day of its meeting or term; for a [PlanTopic] only the month counts.
  final DateTime when;
  final Meeting? meeting;
  final String? responsible;
  final List<Dossier> dossiers;

  PlanStatus status(DateTime now) => switch (view) {
        PlanTopic _ => PlanStatus.gepland,
        FollowUp f when f.overdue(now) => PlanStatus.telaat,
        FollowUp f when f.status == FollowUpStatus.loopt => PlanStatus.loopt,
        FollowUp _ => PlanStatus.open,
        _ => PlanStatus.geagendeerd,
      };

  String? get gremium => switch (view) {
        PlanTopic t => t.gremium,
        _ => meeting?.gremium,
      };
}

/// The long-term agenda (langetermijnagenda): what the council will do and
/// is waiting for, over the coming months and years.
extension Planning on Council {
  PlanTopic? planTopic(String? subject) {
    final r = resource(subject);
    return r == null || !r.isA(OmClass.planned) ? null : PlanTopic(r);
  }

  /// The coming meetings with their agenda, the planned subjects, and what
  /// should be settled by a day, earliest first. From the day of [now], plus
  /// what is older and still open.
  List<PlanLine> longTermAgenda(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final month = DateTime(now.year, now.month);
    final lines = <PlanLine>[];
    for (final m in meetings) {
      if (m.startsAt.isBefore(today) ||
          m.state != MeetingState.planned ||
          !_forCouncil(m)) {
        continue;
      }
      void add(PlanLineKind kind, View v, String about) =>
          lines.add(PlanLine(kind, v, m.startsAt,
              meeting: m, dossiers: dossiersOf(about)));
      final items =
          agenda(m.subject).where((i) => i.kind != ItemKind.kop).toList();
      if (items.isEmpty) add(PlanLineKind.vergadering, m, m.subject);
      for (final i in items) {
        add(PlanLineKind.agendapunt, i, i.subject);
        for (final d in docs(i.subject)) {
          if (d.kind == DocKind.motie) add(PlanLineKind.motie, d, i.subject);
          if (d.kind == DocKind.amendement) {
            add(PlanLineKind.amendement, d, i.subject);
          }
        }
      }
    }
    for (final r in _of(OmClass.planned)) {
      final t = PlanTopic(r);
      // On an agenda everyone sees, the agenda item takes its place.
      if (item(t.agendaItem) != null && !isConcept(t.agendaItem)) continue;
      lines.add(PlanLine(PlanLineKind.onderwerp, t, t.month ?? month,
          responsible: t.responsible, dossiers: dossiersOf(t.subject)));
    }
    for (final f in followUps) {
      final m = _meetingFor(f.r);
      if (f.settled ||
          f.due == null ||
          !_forCouncil(m) ||
          isConcept(f.subject)) {
        continue;
      }
      lines.add(PlanLine(
          f.isMotion
              ? PlanLineKind.motie
              : f.isQuestion
                  ? PlanLineKind.vraag
                  : PlanLineKind.toezegging,
          f,
          f.due!,
          meeting: m,
          responsible: f.responsible,
          dossiers: dossiersOf(
              f.isMotion || f.isQuestion ? f.subject : f.parent ?? f.subject)));
    }
    return lines
      ..sort((a, b) {
        final byDate = a.when.compareTo(b.when);
        return byDate != 0 ? byDate : a.kind.index.compareTo(b.kind.index);
      });
  }

  /// Plans a subject for a month. Returns its subject.
  Future<String> addPlanTopic(
      {required String name,
      required DateTime month,
      PlanKind kind = PlanKind.bespreking,
      String description = '',
      String? gremium,
      String? responsible}) async {
    final title = name.trim();
    if (title.isEmpty) throw ArgumentError('Geef het onderwerp een naam');
    final r =
        await _create(await _folder('Langetermijnagenda'), OmClass.planned, {
      Props.name: title,
      OmProp.plannedFor: DateTime(month.year, month.month),
      OmProp.planKind: kind.name,
      if (description.trim().isNotEmpty) Props.description: description.trim(),
      if (gremium != null) OmProp.gremium: LinkValue(gremium),
      if (responsible != null) OmProp.responsible: LinkValue(responsible),
    });
    return r.subject;
  }

  Future<void> updatePlanTopic(String subject,
      {required String name,
      required DateTime month,
      required PlanKind kind,
      String description = '',
      String? gremium,
      String? responsible}) async {
    final r = _all[subject];
    if (r == null) return;
    if (name.trim().isNotEmpty) r.set(Props.name, name.trim());
    r.set(OmProp.plannedFor, DateTime(month.year, month.month));
    r.set(OmProp.planKind, kind.name);
    for (final (prop, value) in [
      (
        Props.description,
        description.trim().isEmpty ? null : description.trim()
      ),
      (OmProp.gremium, gremium == null ? null : LinkValue(gremium)),
      (OmProp.responsible, responsible == null ? null : LinkValue(responsible)),
    ]) {
      value == null ? r.remove(prop) : r.set(prop, value);
    }
    await _save(r);
  }

  /// Puts a planned subject on the agenda of [meeting]. On the long-term
  /// agenda the item takes its place once the meeting is published.
  Future<String> scheduleTopic(String topic, String meeting) async {
    final t = planTopic(topic) ??
        (throw StateError('Dit onderwerp bestaat niet meer'));
    final item = await addItem(meeting,
        name: t.name, kind: ItemKind.bespreekpunt, description: t.description);
    t.r.set(OmProp.agendaItem, LinkValue(item));
    await _save(t.r);
    return item;
  }
}
