import 'package:flutter/material.dart';

import '../data/council.dart';
import '../data/models.dart';
import '../data/rights.dart';
import 'agenda_item_screen.dart';
import 'common.dart';
import 'document_screen.dart';
import 'manage.dart';
import 'role.dart';
import 'theme.dart';

/// What the council waits for: toezeggingen and carried motions, with who
/// carries them out, by when, and how they were settled.

String followUpLabel(FollowUpStatus s) => switch (s) {
      FollowUpStatus.open => 'Open',
      FollowUpStatus.loopt => 'Loopt',
      FollowUpStatus.afgedaan => 'Afgedaan',
    };

/// The way in from Zoeken, with how many are open and late. Nothing when
/// there is nothing to follow.
class FollowUpsEntry extends StatelessWidget {
  const FollowUpsEntry({super.key});

  @override
  Widget build(BuildContext context) {
    final all = context.council.followUps;
    if (all.isEmpty) return const SizedBox.shrink();
    final now = DateTime.now();
    final open = all.where((f) => !f.settled).length;
    final late = all.where((f) => f.overdue(now)).length;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          leading: const SizedBox(width: 40, child: Icon(Icons.checklist)),
          title: const Text('Moties en toezeggingen',
              style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text([
            open == 0 ? 'Alles afgedaan' : '$open nog niet afgedaan',
            if (late > 0) '$late te laat',
          ].join(' · ')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(FollowUpsScreen.route()),
        ),
      ),
    );
  }
}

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
  bool? _motions;
  String? _who;
  bool _perMeeting = false;

  static const _shows = [
    (_Show.open, 'Niet afgedaan'),
    (_Show.late, 'Te laat'),
    (_Show.settled, 'Afgedaan'),
    (_Show.all, 'Elke status'),
  ];
  static const _kinds = <(bool?, String)>[
    (null, 'Moties en toezeggingen'),
    (true, 'Alleen moties'),
    (false, 'Alleen toezeggingen'),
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
            (_motions == null || f.isMotion == _motions) &&
            (_who == null || f.responsible == _who))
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
      appBar: AppBar(title: const Text('Moties en toezeggingen')),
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
                  MenuChip<bool?>(
                    icon: Icons.checklist,
                    label: _kinds.firstWhere((k) => k.$1 == _motions).$2,
                    active: _motions != null,
                    options: _kinds,
                    onPick: (k) => setState(() => _motions = k),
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
        Tag('Afgedaan', icon: Icons.task_alt, color: om.done),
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
                  f.isMotion ? 'Motie' : 'Toezegging',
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

/// On a motion or amendment: who submitted it, and for a carried motion how
/// it is being carried out.
class MotionSection extends StatelessWidget {
  const MotionSection({super.key, required this.doc});
  final Doc doc;

  @override
  Widget build(BuildContext context) {
    if (doc.kind != DocKind.motie && doc.kind != DocKind.amendement) {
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
              : Text([
                  for (final m in who)
                    m.party.isEmpty ? m.name : '${m.name} (${m.party})'
                ].join(', ')),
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
  bool college(Member m) => c.accessOf(m) == MemberAccess.college;
  return [...all.where(college), ...all.whereNot(college)];
}

extension on List<Member> {
  Iterable<Member> whereNot(bool Function(Member) test) =>
      where((m) => !test(m));
}

Widget _whoField(
    BuildContext context, String? value, void Function(String?) onChanged) {
  final c = context.council;
  // Large text wraps in a higher row, instead of ending in dots.
  final large = context.largeText;
  return DropdownButtonFormField<String?>(
    initialValue: value,
    isExpanded: true,
    isDense: !large,
    itemHeight: large ? null : kMinInteractiveDimension,
    decoration: const InputDecoration(labelText: 'Wie voert het uit'),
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

Widget _dueField(BuildContext context, DateTime? due,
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
      _whoField(context, who, (w) => setState(() => who = w)),
      const SizedBox(height: 12),
      _dueField(context, due, (d) => setState(() => due = d)),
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
    title: f.isMotion ? 'Afhandeling van de motie' : 'Toezegging',
    required: name,
    fields: (context, setState) => [
      if (f.isMotion)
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
            DropdownMenuItem(value: s, child: Text(followUpLabel(s))),
        ],
        onChanged: (s) => setState(() => status = s ?? status),
      ),
      const SizedBox(height: 12),
      _whoField(context, who, (w) => setState(() => who = w)),
      const SizedBox(height: 12),
      _dueField(context, due, (d) => setState(() => due = d)),
      const SizedBox(height: 12),
      TextField(
        controller: note,
        minLines: 2,
        maxLines: 5,
        decoration: InputDecoration(
            labelText: status == FollowUpStatus.afgedaan
                ? 'Hoe is het afgedaan?'
                : 'Voortgang'),
      ),
      if (!f.isMotion)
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

Future<void> _pickSubmitters(BuildContext context, Doc doc) {
  final c = context.council;
  final chosen = {for (final m in c.submittersOf(doc)) m.subject};
  return showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('Indieners'),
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
              onPressed: () => act(context, () async {
                    final nav = Navigator.of(context);
                    await c.setSubmitters(doc.subject, chosen.toList());
                    nav.pop();
                  }),
              child: const Text('Bewaren')),
        ],
      ),
    ),
  );
}
