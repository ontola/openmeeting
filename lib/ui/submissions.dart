import 'package:flutter/material.dart';

import '../data/council.dart';
import '../data/listing.dart';
import '../data/models.dart';
import 'agenda_item_screen.dart';
import 'common.dart';
import 'dossiers.dart';
import 'follow_ups.dart';
import 'manage.dart';
import 'remarks.dart' show RemarksButton;
import 'role.dart';
import 'theme.dart';

/// What council members submitted: motions, amendments and written questions,
/// also what was rejected.

enum _Kind {
  motie('Moties'),
  amendement('Amendementen'),
  initiatief('Initiatiefvoorstellen'),
  vraag('Schriftelijke vragen');

  const _Kind(this.label);
  final String label;
}

_Kind _kindOf(Submission s) => switch (s.view) {
      Doc(kind: DocKind.amendement) => _Kind.amendement,
      Doc(kind: DocKind.initiatiefvoorstel) => _Kind.initiatief,
      Doc() => _Kind.motie,
      _ => _Kind.vraag,
    };

class SubmissionsScreen extends StatefulWidget {
  const SubmissionsScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const SubmissionsScreen());

  @override
  State<SubmissionsScreen> createState() => _SubmissionsScreenState();
}

class _SubmissionsScreenState extends State<SubmissionsScreen> {
  _Kind? _kind;
  String? _who;
  bool _byName = false;
  DateTimeRange? _period;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final all = c.submissions;
    final people = {for (final s in all) ...c.submittersOf(s.view)}.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final shown = [
      for (final s in all)
        if ((_kind == null || _kindOf(s) == _kind) &&
            inPeriod(s.when, _period) &&
            (_who == null ||
                c.submittersOf(s.view).any((m) => m.subject == _who)))
          s
    ];
    // Per month, or under each of its submitters.
    final groups = <String, List<Submission>>{};
    if (_byName) {
      for (final m in people) {
        if (_who != null && m.subject != _who) continue;
        final by = [
          for (final s in shown)
            if (c.submittersOf(s.view).contains(m)) s
        ];
        if (by.isNotEmpty) groups[memberNames([m])] = by;
      }
      final none = [
        for (final s in shown)
          if (c.submittersOf(s.view).isEmpty) s
      ];
      if (none.isNotEmpty) groups['Indiener niet ingevuld'] = none;
    } else {
      for (final s in shown) {
        (groups[s.when == null ? 'Zonder datum' : fmtMonth(s.when!)] ??= [])
            .add(s);
      }
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Ingediend'), actions: [
        ExportButton(
          name: 'ingediend',
          rows: () => [
            const ['Soort', 'Titel', 'Datum', 'Indieners', 'Uitslag of status'],
            for (final s in shown)
              if (c.exportable(s.view.r))
                [
                  _kindOf(s).label,
                  LinkCell.of(
                      s.view.name, switch (s.view) { Doc d => d.url, _ => '' }),
                  s.when ?? '',
                  memberNames(c.submittersOf(s.view)),
                  _result(c, s),
                ],
          ],
        ),
      ]),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          Readable(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(spacing: 8, runSpacing: 8, children: [
                  MenuChip<_Kind?>(
                    icon: Icons.filter_list,
                    label: _kind?.label ?? 'Elke soort',
                    active: _kind != null,
                    options: [
                      (null, 'Elke soort'),
                      for (final k in _Kind.values) (k, k.label),
                    ],
                    onPick: (k) => setState(() => _kind = k),
                  ),
                  MenuChip<String?>(
                    icon: Icons.person_outline,
                    label: c.member(_who)?.name ?? 'Elke indiener',
                    active: _who != null,
                    options: [
                      (null, 'Elke indiener'),
                      for (final m in people) (m.subject, m.name),
                    ],
                    onPick: (w) => setState(() => _who = w),
                  ),
                  PeriodChip(
                    period: _period,
                    onPick: (p) => setState(() => _period = p),
                  ),
                  MenuChip<bool>(
                    icon: Icons.sort,
                    label: _byName ? 'Op indiener' : 'Op datum',
                    active: false,
                    options: const [(false, 'Op datum'), (true, 'Op indiener')],
                    onPick: (n) => setState(() => _byName = n),
                  ),
                ]),
                if (context.clerk) ...[
                  const SizedBox(height: 16),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: AddTile(
                        icon: Icons.contact_support_outlined,
                        label: 'Schriftelijke vragen vastleggen',
                        onTap: () => _editQuestion(context)),
                  ),
                ],
                if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                        child: Text('Niets met deze keuze.',
                            style: TextStyle(color: context.om.muted))),
                  ),
                for (final MapEntry(:key, :value) in groups.entries) ...[
                  SectionTitle(key),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(children: [
                      for (final (n, s) in value.indexed) ...[
                        if (n > 0) const Divider(),
                        _SubmissionTile(submission: s),
                      ],
                    ]),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// How it ended, or stands: the vote's result, or that of the answer.
String _result(Council c, Submission s) => switch (s.view) {
      Question q => followUpLabel(q),
      _ => c
              .votes(s.view.subject)
              .where((v) => v.closedAt != null && !v.isCancelled)
              .lastOrNull
              ?.result ??
          'Nog geen stemming',
    };

class _SubmissionTile extends StatelessWidget {
  const _SubmissionTile({required this.submission});
  final Submission submission;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final v = submission.view;
    final who = c.submittersOf(v);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      v is Doc ? DocRow(doc: v) : FollowUpTile(followUp: v as Question),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Text(
            [
              if (submission.when != null) fmtDate(submission.when!),
              if (who.isNotEmpty) memberNames(who),
            ].join(' · '),
            style: TextStyle(color: context.om.muted)),
      ),
    ]);
  }
}

/// Written questions: who asked, the text, the answer and its term, and the
/// letters as documents.
class QuestionScreen extends StatelessWidget {
  const QuestionScreen({super.key, required this.question});
  final String question;

  static Route<void> route(String question) =>
      MaterialPageRoute(builder: (_) => QuestionScreen(question: question));

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final q = c.question(question);
    if (q == null) {
      return const Scaffold(
          body: Center(child: Text('Deze vragen bestaan niet meer.')));
    }
    final clerk = context.clerk;
    final docs = c.docs(q.subject);
    final who = c.submittersOf(q);
    return Scaffold(
      appBar: AppBar(title: const Text('Schriftelijke vragen'), actions: [
        RemarksButton(about: q.subject, title: q.name),
        if (clerk) ...[
          IconButton(
              tooltip: 'Vragen bewerken',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _editQuestion(context, q)),
          IconButton(
            tooltip: 'Vragen verwijderen',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              if (await confirmDelete(context, 'deze vragen',
                      'Het antwoord en de stukken erbij gaan ook weg.') &&
                  context.mounted) {
                final nav = Navigator.of(context);
                await act(context, () async {
                  await c.deleteTree(q.subject);
                  nav.pop();
                });
              }
            },
          ),
        ],
      ]),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          Readable(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(q.name, style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 6),
                Text(
                    [
                      if (q.submittedAt != null)
                        'Ingediend op ${fmtDate(q.submittedAt!)}',
                      if (who.isNotEmpty) memberNames(who),
                    ].join(' · '),
                    style: TextStyle(color: om.muted)),
                DossierLinks(about: q.subject),
                if (q.description.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(q.description,
                      style: const TextStyle(fontSize: 16, height: 1.45)),
                ],
                const SectionTitle('Beantwoording'),
                Card(
                    clipBehavior: Clip.antiAlias,
                    child: FollowUpTile(followUp: q, link: false)),
                if (docs.isNotEmpty || clerk) ...[
                  const SectionTitle('Stukken'),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(children: [
                      for (final d in docs) ...[
                        DocRow(doc: d),
                        if (d != docs.last || clerk) const Divider(),
                      ],
                      if (clerk)
                        AddTile(
                            icon: Icons.note_add_outlined,
                            label: 'Brief of antwoord toevoegen',
                            onTap: () =>
                                showDocEditor(context, item: q.subject)),
                    ]),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// New written questions, or [q] to change. How the answer stands is changed
/// with [showFollowUpEditor].
Future<void> _editQuestion(BuildContext context, [Question? q]) {
  final c = context.council;
  final name = TextEditingController(text: q?.name);
  final text = TextEditingController(text: q?.description);
  final now = DateTime.now();
  var at = q?.submittedAt ?? DateTime(now.year, now.month, now.day);
  var by =
      q == null ? <String>[] : [for (final m in c.submittersOf(q)) m.subject];
  String? who;
  DateTime? due;
  return showForm(
    context,
    title: 'Schriftelijke vragen',
    required: name,
    fields: (context, setState) => [
      TextField(
        controller: name,
        autofocus: q == null,
        decoration: const InputDecoration(labelText: 'Onderwerp'),
      ),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.event_outlined),
          label: Text('Ingediend op ${fmtDate(at)}'),
          onPressed: () async {
            final picked = await showDatePicker(
                context: context,
                initialDate: at,
                firstDate: DateTime(1990),
                lastDate: DateTime(now.year + 1));
            if (picked != null) setState(() => at = picked);
          },
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.people_outline),
          label: Text(by.isEmpty
              ? 'Indieners kiezen'
              : [for (final s in by) c.member(s)?.name ?? ''].join(', ')),
          onPressed: () async {
            final picked = await pickMembers(context, 'Indieners', by);
            if (picked != null) setState(() => by = picked);
          },
        ),
      ]),
      const SizedBox(height: 12),
      TextField(
        controller: text,
        minLines: 3,
        maxLines: 10,
        decoration: const InputDecoration(labelText: 'De vragen'),
      ),
      if (q == null) ...[
        const SizedBox(height: 12),
        whoField(context, who, (w) => setState(() => who = w),
            label: 'Wie beantwoordt ze'),
        const SizedBox(height: 12),
        dueField(context, due, (d) => setState(() => due = d)),
      ],
    ],
    save: () => q == null
        ? c.addQuestion(
            name: name.text,
            submittedAt: at,
            submitters: by,
            text: text.text,
            responsible: who,
            due: due)
        : c.updateQuestion(q.subject,
            name: name.text, submittedAt: at, submitters: by, text: text.text),
  );
}
