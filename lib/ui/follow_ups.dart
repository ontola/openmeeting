import 'package:file_picker/file_picker.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../data/council.dart';
import '../data/listing.dart';
import '../data/models.dart';
import '../data/rights.dart';
import 'agenda_item_screen.dart';
import 'clerk_log.dart';
import 'common.dart';
import 'document_screen.dart';
import 'manage.dart';
import 'planning.dart';
import 'role.dart';
import 'submissions.dart';
import 'documents_list.dart';
import 'export_screen.dart';
import 'secrecy_register.dart';
import 'theme.dart';
import 'who.dart';

/// What the council waits for: toezeggingen, carried motions and answers to
/// written questions, with who
/// carries them out, by when, and how they were settled.

String followUpLabel(FollowUp f, [FollowUpStatus? status]) =>
    switch (status ?? f.status) {
      FollowUpStatus.open => 'Open',
      FollowUpStatus.loopt => 'Loopt',
      FollowUpStatus.afgedaan => f.isQuestion ? 'Beantwoord' : 'Afgedaan',
    };

String _kindLabel(FollowUp f) => f.isMotion
    ? 'Motie'
    : f.isQuestion
        ? 'Schriftelijke vragen'
        : 'Toezegging';

/// The way in from Zoeken to the three lists over all meetings: what is to be
/// settled, what was submitted, and the long-term agenda.
class OverviewsCard extends StatelessWidget {
  const OverviewsCard({super.key});

  @override
  Widget build(BuildContext context) {
    Widget tile(IconData icon, String title, String subtitle,
            Route<void> Function() route) =>
        ListTile(
          leading: SizedBox(width: 40, child: Icon(icon)),
          title:
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(route()),
        );
    final all = context.council.followUps;
    final now = DateTime.now();
    final open = all.where((f) => !f.settled).length;
    final late = all.where((f) => f.overdue(now)).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionTitle('Overzichten', icon: Icons.checklist),
      Card(
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          tile(
              Icons.task_alt,
              'Afhandeling',
              [
                open == 0 ? 'Niets open' : '$open nog niet afgedaan',
                if (late > 0) '$late te laat',
              ].join(' · '),
              FollowUpsScreen.route),
          tile(
              Icons.edit_document,
              'Ingediend',
              'Moties, amendementen, initiatiefvoorstellen en vragen',
              SubmissionsScreen.route),
          tile(Icons.description_outlined, 'Stukken',
              'Alle stukken per soort en periode', DocumentsListScreen.route),
          tile(
              Icons.calendar_month_outlined,
              'Langetermijnagenda',
              'Wat er de komende maanden en jaren aankomt',
              LongTermScreen.route),
          tile(Icons.groups_outlined, 'Wie is wie',
              'Raadsleden, fracties en hun stemgedrag', WhoScreen.route),
          if (context.clerk)
            tile(
                Icons.visibility_off_outlined,
                'Geheimhouding',
                'Wat geheim is, waarom en tot wanneer',
                SecrecyRegisterScreen.route),
          if (context.clerk)
            tile(Icons.history, 'Logboek',
                'Wie wat heeft gewijzigd, en wanneer', ClerkLogScreen.route),
          if (context.clerk)
            tile(
                Icons.ios_share,
                'Gegevens exporteren',
                'Alles wat openbaar is als CSV, JSON of XML',
                ExportScreen.route),
        ]),
      ),
    ]);
  }
}

enum _Kind { motie, toezegging, vraag }

_Kind _kindOf(FollowUp f) => f.isMotion
    ? _Kind.motie
    : f.isQuestion
        ? _Kind.vraag
        : _Kind.toezegging;

enum _Show { open, late, settled, all }

/// Every toezegging and carried motion, by term or per meeting.
class FollowUpsScreen extends StatefulWidget {
  const FollowUpsScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const FollowUpsScreen());

  @override
  State<FollowUpsScreen> createState() => _FollowUpsScreenState();
}

class _FollowUpsScreenState extends State<FollowUpsScreen> {
  _Show _show = _Show.open;
  _Kind? _kind;
  String? _who;
  bool _perMeeting = false;
  DateTimeRange? _period;

  static const _shows = [
    (_Show.open, 'Niet afgedaan'),
    (_Show.late, 'Te laat'),
    (_Show.settled, 'Afgedaan'),
    (_Show.all, 'Elke status'),
  ];
  static const _kinds = <(_Kind?, String)>[
    (null, 'Elke soort'),
    (_Kind.motie, 'Moties'),
    (_Kind.toezegging, 'Toezeggingen'),
    (_Kind.vraag, 'Schriftelijke vragen'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final now = DateTime.now();
    final all = c.followUps;
    final shown = [
      for (final f in all)
        if (switch (_show) {
              _Show.open => !f.settled,
              _Show.late => f.overdue(now),
              _Show.settled => f.settled,
              _Show.all => true,
            } &&
            (_kind == null || _kindOf(f) == _kind) &&
            (_who == null || f.responsible == _who) &&
            (_period == null ||
                inPeriod(
                    f.isQuestion
                        ? Question(f.r).submittedAt
                        : c.meetingAbout(f.subject)?.startsAt,
                    _period)))
          f
    ];
    final people = {
      for (final f in all)
        if (c.member(f.responsible) case final m?) m
    }.toList()
      ..sort((a, b) => a.name.compareTo(b.name));

    final Map<Meeting?, List<FollowUp>> groups = {};
    if (_perMeeting) {
      for (final f in shown) {
        (groups[c.meetingAbout(f.subject)] ??= []).add(f);
      }
    } else if (shown.isNotEmpty) {
      groups[null] = shown;
    }
    final undated = DateTime(0);
    final order = groups.keys.toList()
      ..sort(
          (a, b) => (b?.startsAt ?? undated).compareTo(a?.startsAt ?? undated));

    return Scaffold(
      appBar: AppBar(title: const Text('Afhandeling'), actions: [
        ExportButton(
          name: 'afhandeling',
          rows: () => [
            const [
              'Soort', 'Onderwerp', 'Status', 'Wie', 'Termijn', //
              'Afgedaan op', 'Voortgang of afdoening', 'Vergadering'
            ],
            for (final f in shown)
              if (c.exportable(f.r))
                [
                  _kindLabel(f),
                  LinkCell.of(f.name, f.isMotion ? Doc(f.r).url : ''),
                  followUpLabel(f),
                  c.member(f.responsible)?.name ?? '',
                  f.due ?? '',
                  f.settledAt ?? '',
                  f.note,
                  if (c.meetingAbout(f.subject) case final m?)
                    '${m.name}, ${fmtDate(m.startsAt)}'
                  else
                    '',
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
                  MenuChip<_Show>(
                    icon: Icons.filter_list,
                    label: _shows.firstWhere((s) => s.$1 == _show).$2,
                    active: _show != _Show.all,
                    options: _shows,
                    onPick: (s) => setState(() => _show = s),
                  ),
                  MenuChip<_Kind?>(
                    icon: Icons.checklist,
                    label: _kinds.firstWhere((k) => k.$1 == _kind).$2,
                    active: _kind != null,
                    options: _kinds,
                    onPick: (k) => setState(() => _kind = k),
                  ),
                  MenuChip<String?>(
                    icon: Icons.person_outline,
                    label: c.member(_who)?.name ?? 'Iedereen',
                    active: _who != null,
                    options: [
                      (null, 'Iedereen'),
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
                    label: _perMeeting ? 'Per vergadering' : 'Op termijn',
                    active: false,
                    options: const [
                      (false, 'Op termijn'),
                      (true, 'Per vergadering'),
                    ],
                    onPick: (p) => setState(() => _perMeeting = p),
                  ),
                ]),
                const SizedBox(height: 16),
                if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                        child: Semantics(
                      liveRegion: true,
                      child: Text('Niets met deze keuze.',
                          style: TextStyle(color: context.om.muted)),
                    )),
                  ),
                for (final m in order) ...[
                  if (_perMeeting)
                    SectionTitle(m == null
                        ? 'Zonder vergadering'
                        : '${m.name}, ${fmtDate(m.startsAt)}'),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(children: [
                      for (final (n, f) in groups[m]!.indexed) ...[
                        if (n > 0) const Divider(),
                        FollowUpTile(followUp: f, meeting: !_perMeeting),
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

/// How something stands: its status, or that its term has passed.
class FollowUpTag extends StatelessWidget {
  const FollowUpTag(this.followUp, {super.key});
  final FollowUp followUp;

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    if (followUp.overdue(DateTime.now())) {
      return Tag('Te laat', icon: Icons.schedule, color: om.live);
    }
    return switch (followUp.status) {
      FollowUpStatus.open => const Tag('Open'),
      FollowUpStatus.loopt =>
        Tag('Loopt', icon: Icons.autorenew, color: om.ink),
      FollowUpStatus.afgedaan =>
        Tag(followUpLabel(followUp), icon: Icons.task_alt, color: om.done),
    };
  }
}

/// One toezegging or motion: opens the motion, or the agenda item where the
/// toezegging was made. The clerk gets a button to update it.
class FollowUpTile extends StatelessWidget {
  const FollowUpTile(
      {super.key,
      required this.followUp,
      this.meeting = false,
      this.link = true});
  final FollowUp followUp;

  /// Names the meeting it is from.
  final bool meeting;

  /// Opens where it is from; off on that screen itself.
  final bool link;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final f = followUp;
    final m = meeting ? c.meetingAbout(f.subject) : null;
    final who = c.member(f.responsible)?.name;
    final item = f.parent;
    return ListTile(
      title: Text(f.name, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FollowUpTag(f),
                Text([
                  _kindLabel(f),
                  if (who != null) who,
                  if (f.settled && f.settledAt != null)
                    'op ${fmtDate(f.settledAt!)}'
                  else if (!f.settled && f.due != null)
                    'uiterlijk ${fmtDate(f.due!)}',
                ].join(' · ')),
              ]),
          if (m != null) Text('${m.name}, ${fmtDate(m.startsAt)}'),
          if (f.note.isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 4), child: Text(f.note)),
        ]),
      ),
      trailing: context.clerk
          ? IconButton(
              tooltip: 'Afhandeling bijwerken: ${f.name}',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => showFollowUpEditor(context, f),
            )
          : link
              ? const Icon(Icons.chevron_right)
              : null,
      onTap: !link || (!f.isMotion && item == null)
          ? null
          : () => Navigator.of(context).push(f.isMotion
              ? DocumentScreen.route(f.subject)
              : f.isQuestion
                  ? QuestionScreen.route(f.subject)
                  : AgendaItemScreen.route(item!)),
    );
  }
}

/// The toezeggingen made at an agenda item, on its screen.
class CommitmentsSection extends StatelessWidget {
  const CommitmentsSection({super.key, required this.item});
  final String item;

  @override
  Widget build(BuildContext context) {
    final list = context.council.commitments(item);
    if (list.isEmpty && !context.clerk) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionTitle('Toezeggingen'),
      Card(
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          for (final f in list) ...[
            FollowUpTile(followUp: f, link: false),
            if (f != list.last || context.clerk) const Divider(),
          ],
          if (context.clerk)
            AddTile(
                icon: Icons.add_task,
                label: 'Toezegging vastleggen',
                onTap: () => _newCommitment(context, item)),
        ]),
      ),
    ]);
  }
}

/// On what a member submitted, such as a motion: who submitted it, and for a carried motion how
/// it is being carried out.
class MotionSection extends StatelessWidget {
  const MotionSection({super.key, required this.doc});
  final Doc doc;

  @override
  Widget build(BuildContext context) {
    if (!doc.kind.submitted) {
      return const SizedBox.shrink();
    }
    final c = context.council;
    final om = context.om;
    final clerk = context.clerk;
    final who = c.submittersOf(doc);
    final follow = c.followUp(doc.subject);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (who.isNotEmpty || clerk) ...[
        SectionTitle(who.length == 1 ? 'Indiener' : 'Indieners',
            trailing: clerk
                ? IconButton(
                    tooltip: 'Indieners kiezen',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => _pickSubmitters(context, doc),
                  )
                : null),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: who.isEmpty
              ? Text('Nog niet ingevuld.', style: TextStyle(color: om.muted))
              : Text(memberNames(who)),
        ),
      ],
      if (follow != null) ...[
        const SectionTitle('Afhandeling'),
        Card(
            clipBehavior: Clip.antiAlias,
            child: FollowUpTile(followUp: follow, link: false)),
      ] else if (clerk && doc.kind == DocKind.motie) ...[
        const SectionTitle('Afhandeling'),
        Card(
          clipBehavior: Clip.antiAlias,
          child: AddTile(
              icon: Icons.add_task,
              label: 'Aangenomen, afhandeling volgen',
              onTap: () => showFollowUpEditor(context, FollowUp(doc.r))),
        ),
      ],
    ]);
  }
}

/// The people who can carry something out: the college first.
List<Member> _people(Council c) {
  final all = c.members;
  bool college(Member m) => c.rolesOf(m).contains(MemberAccess.college);
  return [...all.where(college), ...all.whereNot(college)];
}

extension on List<Member> {
  Iterable<Member> whereNot(bool Function(Member) test) =>
      where((m) => !test(m));
}

/// Who carries something out.
Widget whoField(
    BuildContext context, String? value, void Function(String?) onChanged,
    {String label = 'Wie voert het uit'}) {
  final c = context.council;
  // Large text wraps in a higher row, instead of ending in dots.
  final large = context.largeText;
  return DropdownButtonFormField<String?>(
    initialValue: value,
    isExpanded: true,
    isDense: !large,
    itemHeight: large ? null : kMinInteractiveDimension,
    decoration: InputDecoration(labelText: label),
    items: [
      const DropdownMenuItem(child: Text('Nog niet bekend')),
      for (final m in _people(c))
        DropdownMenuItem(
            value: m.subject,
            child: Text(m.role.isEmpty ? m.name : '${m.name}, ${m.role}',
                overflow: large ? null : TextOverflow.ellipsis)),
    ],
    onChanged: onChanged,
  );
}

/// The last day for something, or none.
Widget dueField(BuildContext context, DateTime? due,
        void Function(DateTime?) onChanged) =>
    Row(children: [
      Flexible(
        child: OutlinedButton.icon(
          icon: const Icon(Icons.event_outlined),
          label: Text(
              due == null ? 'Termijn kiezen' : 'Uiterlijk ${fmtDate(due)}'),
          onPressed: () async {
            final now = DateTime.now();
            final picked = await showDatePicker(
                context: context,
                initialDate: due ?? now.add(const Duration(days: 90)),
                firstDate: DateTime(1990),
                lastDate: DateTime(now.year + 10));
            if (picked != null) onChanged(picked);
          },
        ),
      ),
      if (due != null)
        IconButton(
            tooltip: 'Zonder termijn',
            icon: const Icon(Icons.close),
            onPressed: () => onChanged(null)),
    ]);

Future<void> _newCommitment(BuildContext context, String item) {
  final c = context.council;
  final name = TextEditingController();
  String? who;
  DateTime? due;
  return showForm(
    context,
    title: 'Toezegging vastleggen',
    required: name,
    fields: (context, setState) => [
      TextField(
        controller: name,
        autofocus: true,
        minLines: 2,
        maxLines: 5,
        decoration: const InputDecoration(labelText: 'Wat is toegezegd?'),
      ),
      const SizedBox(height: 12),
      whoField(context, who, (w) => setState(() => who = w)),
      const SizedBox(height: 12),
      dueField(context, due, (d) => setState(() => due = d)),
    ],
    save: () =>
        c.addCommitment(item, name: name.text, responsible: who, due: due),
  );
}

/// Changes how [f] stands; for a toezegging also its text, and removing it.
Future<void> showFollowUpEditor(BuildContext context, FollowUp f) {
  final c = context.council;
  final name = TextEditingController(text: f.name);
  final note = TextEditingController(text: f.note);
  var status = f.status;
  var who = c.member(f.responsible)?.subject;
  var due = f.due;
  return showForm(
    context,
    title: f.isMotion
        ? 'Afhandeling van de motie'
        : f.isQuestion
            ? 'Beantwoording'
            : 'Toezegging',
    required: name,
    fields: (context, setState) => [
      if (f.isMotion || f.isQuestion)
        Align(
            alignment: Alignment.centerLeft,
            child: Text(f.name,
                style: const TextStyle(fontWeight: FontWeight.w700)))
      else
        TextField(
          controller: name,
          minLines: 2,
          maxLines: 5,
          decoration: const InputDecoration(labelText: 'Wat is toegezegd?'),
        ),
      const SizedBox(height: 12),
      DropdownButtonFormField<FollowUpStatus>(
        initialValue: status,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Status'),
        items: [
          for (final s in FollowUpStatus.values)
            DropdownMenuItem(value: s, child: Text(followUpLabel(f, s))),
        ],
        onChanged: (s) => setState(() => status = s ?? status),
      ),
      const SizedBox(height: 12),
      whoField(context, who, (w) => setState(() => who = w)),
      const SizedBox(height: 12),
      dueField(context, due, (d) => setState(() => due = d)),
      const SizedBox(height: 12),
      TextField(
        controller: note,
        minLines: 2,
        maxLines: 5,
        decoration: InputDecoration(
            labelText: status == FollowUpStatus.afgedaan
                ? (f.isQuestion ? 'Het antwoord' : 'Hoe is het afgedaan?')
                : 'Voortgang'),
      ),
      if (!f.isMotion && !f.isQuestion)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(Icons.delete_outline),
            label: const Text('Toezegging verwijderen'),
            onPressed: () async {
              final nav = Navigator.of(context);
              if (await confirmDelete(context, 'deze toezegging',
                      'Is de toezegging nagekomen, kies dan de status Afgedaan.') &&
                  context.mounted) {
                await act(context, () async {
                  await c.deleteTree(f.subject);
                  nav.pop();
                });
              }
            },
          ),
        ),
    ],
    save: () => c.updateFollowUp(f.subject,
        name: name.text,
        status: status,
        responsible: who,
        due: due,
        note: note.text),
  );
}

Future<void> _pickSubmitters(BuildContext context, Doc doc) async {
  final c = context.council;
  final picked = await pickMembers(
      context, 'Indieners', [for (final m in c.submittersOf(doc)) m.subject]);
  if (picked == null || !context.mounted) return;
  await act(context, () => c.setSubmitters(doc.subject, picked));
}

/// Ticks council members, per party. Null when cancelled.
Future<List<String>?> pickMembers(
    BuildContext context, String title, List<String> now) {
  final c = context.council;
  final chosen = {...now};
  return showDialog<List<String>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final party in c.membersByParty.values)
                for (final m in party)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(m.name),
                    subtitle: Text(m.party),
                    value: chosen.contains(m.subject),
                    onChanged: (on) => setState(() => on ?? false
                        ? chosen.add(m.subject)
                        : chosen.remove(m.subject)),
                  ),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Annuleren')),
          FilledButton(
              onPressed: () => Navigator.pop(context, chosen.toList()),
              child: const Text('Kiezen')),
        ],
      ),
    ),
  );
}

/// The names of [who], each with their party.
String memberNames(List<Member> who) => [
      for (final m in who) m.party.isEmpty ? m.name : '${m.name} (${m.party})'
    ].join(', ');

/// Saves the list on screen as a file. What is besloten or geheim is not in
/// [rows], unless the list is [secret] itself: a file goes where the app
/// cannot guard it.
class ExportButton extends StatelessWidget {
  const ExportButton(
      {super.key, required this.name, required this.rows, this.secret = false});
  final String name;
  final bool secret;

  /// See [Listing.rows].
  final List<List<Object>> Function() rows;

  @override
  Widget build(BuildContext context) {
    void save(String type, Uint8List Function(Listing) bytes) =>
        act(context, () async {
          final title = name[0].toUpperCase() + name.substring(1);
          await FilePicker.saveFile(
              dialogTitle: 'Lijst opslaan',
              fileName: '$name.$type',
              bytes: bytes(Listing(title, rows())));
        });
    return MenuAnchor(
      menuChildren: [
        MenuItemButton(
            onPressed: () => save('xlsx', (l) => l.xlsx()),
            child: const Text('Excel (.xlsx)')),
        MenuItemButton(
            onPressed: () => save('docx', (l) => l.docx()),
            child: const Text('Word (.docx)')),
        MenuItemButton(
            onPressed: () => save('csv', (l) => l.csv()),
            child: const Text('CSV')),
      ],
      builder: (context, menu, _) => IconButton(
        tooltip: secret ? 'Register opslaan' : 'Opslaan (alleen openbaar)',
        icon: const Icon(Icons.download_outlined),
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      ),
    );
  }
}
