import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/council.dart';
import '../data/models.dart';
import 'common.dart';
import 'dossiers.dart';
import 'follow_ups.dart';
import 'manage.dart';
import 'remarks.dart' show routeFor;
import 'role.dart';
import 'theme.dart';

/// The long-term agenda (langetermijnagenda): per month the coming meetings
/// with their agenda, planned subjects, and what should be settled then.
class LongTermScreen extends StatefulWidget {
  const LongTermScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const LongTermScreen());

  @override
  State<LongTermScreen> createState() => _LongTermScreenState();
}

enum _Order {
  date('Op datum'),
  kind('Op soort'),
  status('Op status'),
  who('Per persoon');

  const _Order(this.label);
  final String label;
}

class _LongTermScreenState extends State<LongTermScreen> {
  PlanLineKind? _kind;
  String? _gremium;
  String? _who;
  String? _dossier;
  int? _year;
  PlanStatus? _status;
  _Order _order = _Order.date;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final now = DateTime.now();
    bool past(PlanLine l) => l.when.isBefore(
        DateTime(now.year, now.month, l.view is PlanTopic ? 1 : now.day));
    final all = c.longTermAgenda(now);
    final shown = [
      for (final l in all)
        if ((_kind == null || l.kind == _kind) &&
            (_gremium == null || l.gremium == _gremium) &&
            (_who == null || l.responsible == _who) &&
            (_dossier == null ||
                l.dossiers.any(
                    (d) => d.subject == _dossier || d.parent == _dossier)) &&
            (_year == null || l.when.year == _year) &&
            (_status == null || l.status(now) == _status))
          l
    ];
    final gremia = {for (final l in all) l.gremium};
    final people = {
      for (final l in all)
        if (c.member(l.responsible) case final m?) m
    }.toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final years = {for (final l in all) l.when.year}.toList()..sort();
    final groups = <String, List<PlanLine>>{};
    for (final l in shown) {
      (groups[switch (_order) {
        _Order.date => past(l) ? 'Eerder, nog open' : fmtMonth(l.when),
        _Order.kind => l.kind.label,
        _Order.status => l.status(now).label,
        _Order.who => c.member(l.responsible)?.name ?? 'Niemand ingevuld',
      }] ??= [])
          .add(l);
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Langetermijnagenda'), actions: [
        ExportButton(
          name: 'langetermijnagenda',
          rows: () => [
            const [
              'Wanneer', 'Soort', 'Onderwerp', 'Status', 'Gremium', 'Wie', //
              'Dossier'
            ],
            for (final l in shown)
              if (c.exportable(l.view.r))
                [
                  _when(l),
                  _label(l),
                  l.view.name,
                  l.status(now).label,
                  c.gremium(l.gremium)?.name ?? '',
                  c.member(l.responsible)?.name ?? '',
                  [for (final d in l.dossiers) d.name].join(', '),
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
                // The bar has no room for it in large text.
                if (context.largeText) ...[
                  Text('Langetermijnagenda',
                      style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 12),
                ],
                Wrap(spacing: 8, runSpacing: 8, children: [
                  MenuChip<PlanLineKind?>(
                    icon: Icons.filter_list,
                    label: _kind?.label ?? 'Elke soort',
                    active: _kind != null,
                    options: [
                      (null, 'Elke soort'),
                      for (final k in PlanLineKind.values) (k, k.label),
                    ],
                    onPick: (k) => setState(() => _kind = k),
                  ),
                  MenuChip<PlanStatus?>(
                    icon: Icons.checklist,
                    label: _status?.label ?? 'Elke status',
                    active: _status != null,
                    options: [
                      (null, 'Elke status'),
                      for (final s in PlanStatus.values) (s, s.label),
                    ],
                    onPick: (s) => setState(() => _status = s),
                  ),
                  MenuChip<_Order>(
                    icon: Icons.sort,
                    label: _order.label,
                    active: false,
                    options: [for (final o in _Order.values) (o, o.label)],
                    onPick: (o) => setState(() => _order = o),
                  ),
                  MenuChip<int?>(
                    icon: Icons.date_range,
                    label: _year?.toString() ?? 'Elk jaar',
                    active: _year != null,
                    options: [
                      (null, 'Elk jaar'),
                      for (final y in years) (y, '$y'),
                    ],
                    onPick: (y) => setState(() => _year = y),
                  ),
                  MenuChip<String?>(
                    icon: Icons.groups_outlined,
                    label: c.gremium(_gremium)?.name ?? 'Elk gremium',
                    active: _gremium != null,
                    options: [
                      (null, 'Elk gremium'),
                      for (final g in c.gremia)
                        if (gremia.contains(g.subject)) (g.subject, g.name),
                    ],
                    onPick: (g) => setState(() => _gremium = g),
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
                  if (c.dossiers().isNotEmpty)
                    MenuChip<String?>(
                      icon: Icons.folder_special_outlined,
                      label: c.dossier(_dossier)?.name ?? 'Elk dossier',
                      active: _dossier != null,
                      options: [
                        (null, 'Elk dossier'),
                        for (final d in c.dossiers()) (d.subject, d.name),
                      ],
                      onPick: (d) => setState(() => _dossier = d),
                    ),
                ]),
                if (context.clerk) ...[
                  const SizedBox(height: 16),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: AddTile(
                        icon: Icons.event_note_outlined,
                        label: 'Onderwerp plannen',
                        onTap: () => _editTopic(context)),
                  ),
                ],
                if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                        child: Text('Niets gepland met deze keuze.',
                            style: TextStyle(color: om.muted))),
                  ),
                for (final MapEntry(:key, :value) in groups.entries) ...[
                  SectionTitle(key),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(children: [
                      for (final (n, l) in value.indexed) ...[
                        if (n > 0) const Divider(),
                        _PlanTile(line: l),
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

String _when(PlanLine l) =>
    l.view is PlanTopic ? fmtMonth(l.when) : fmtDate(l.when);

String planKindLabel(PlanKind k) => switch (k) {
      PlanKind.besluit => 'Besluit',
      PlanKind.bespreking => 'Bespreking',
      PlanKind.informatie => 'Ter informatie',
    };

String _label(PlanLine l) => switch (l.view) {
      PlanTopic t => 'Gepland, ${planKindLabel(t.kind).toLowerCase()}',
      FollowUp f when f.isMotion => 'Termijn van motie',
      Question _ => 'Termijn van schriftelijke vragen',
      FollowUp _ => 'Termijn van toezegging',
      _ => l.kind.label,
    };

class _PlanTile extends StatelessWidget {
  const _PlanTile({required this.line});
  final PlanLine line;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final v = line.view;
    if (v is PlanTopic) return PlanTopicTile(topic: v);
    final m = line.meeting;
    final late = v is FollowUp && v.overdue(DateTime.now());
    // A toezegging opens the agenda item where it was made.
    final to = routeFor(context, v.subject) == null ? v.parent : v.subject;
    return ListTile(
      title: Text(v.name, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text([
          fmtDate(line.when),
          _label(line),
          if (v is FollowUp)
            c.member(v.responsible)?.name
          else if (m != null && m.subject != v.subject)
            m.name,
        ].nonNulls.join(' · ')),
        if (late || _secrecy(c) != Secrecy.openbaar)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(spacing: 6, children: [
              if (late) FollowUpTag(v),
              SecrecyTag(_secrecy(c)),
            ]),
          ),
        if (line.dossiers.isNotEmpty)
          Text(
              'Dossier: ${[for (final d in line.dossiers) d.name].join(', ')}'),
      ]),
      trailing: const Icon(Icons.chevron_right),
      onTap: () {
        final route = to == null ? null : routeFor(context, to);
        if (route != null) Navigator.of(context).push(route);
      },
    );
  }

  Secrecy _secrecy(Council c) {
    final v = line.view;
    return v is Doc
        ? c.secrecyOfDoc(v)
        : v is AgendaItem
            ? c.secrecyOfItem(v)
            : Secrecy.openbaar;
  }
}

/// A planned subject. For the clerk with a menu: change it, put it on an
/// agenda or in a dossier, or delete it.
class PlanTopicTile extends StatelessWidget {
  const PlanTopicTile({super.key, required this.topic});
  final PlanTopic topic;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final t = topic;
    final dossiers = c.dossiersOf(t.subject);
    final onAgenda = c.item(t.agendaItem);
    return ListTile(
      title: Text(t.name, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text([
          if (t.month != null) capitalize(fmtMonth(t.month!)),
          planKindLabel(t.kind),
          c.gremium(t.gremium)?.name,
          c.member(t.responsible)?.name,
        ].nonNulls.join(' · ')),
        if (t.description.isNotEmpty) Text(t.description),
        if (onAgenda != null)
          Text('Staat op de agenda van ${c.meetingOf(onAgenda)?.name ?? ''}'),
        if (dossiers.isNotEmpty)
          Text('Dossier: ${[for (final d in dossiers) d.name].join(', ')}'),
      ]),
      onTap: onAgenda == null
          ? null
          : () {
              final route = routeFor(context, onAgenda.subject);
              if (route != null) Navigator.of(context).push(route);
            },
      trailing: !context.clerk
          ? null
          : PopupMenuButton<void Function()>(
              tooltip: 'Onderwerp beheren: ${t.name}',
              icon: const Icon(Icons.more_vert),
              onSelected: (run) => run(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: () => _editTopic(context, t),
                  child: const ListTile(
                      leading: Icon(Icons.edit_outlined),
                      title: Text('Bewerken')),
                ),
                if (onAgenda == null)
                  PopupMenuItem(
                    value: () => _schedule(context, t),
                    child: const ListTile(
                        leading: Icon(Icons.playlist_add),
                        title: Text('Op een agenda zetten')),
                  ),
                PopupMenuItem(
                  value: () => showDossierPicker(context, t.subject),
                  child: const ListTile(
                      leading: Icon(Icons.folder_special_outlined),
                      title: Text('In dossier zetten')),
                ),
                PopupMenuItem(
                  value: () async {
                    if (await confirmDelete(context, 'dit onderwerp',
                            'Het verdwijnt van de langetermijnagenda.') &&
                        context.mounted) {
                      await act(context, () => c.deleteTree(t.subject));
                    }
                  },
                  child: const ListTile(
                      leading: Icon(Icons.delete_outline),
                      title: Text('Verwijderen')),
                ),
              ],
            ),
    );
  }
}

Future<void> _schedule(BuildContext context, PlanTopic t) async {
  final c = context.council;
  final now = DateTime.now();
  final open = [
    for (final m in [...c.meetings, ...c.concepts])
      if (m.state == MeetingState.planned &&
          !m.startsAt.isBefore(DateTime(now.year, now.month, now.day)) &&
          !(c.gremium(m.gremium)?.secret ?? false) &&
          c.gremium(m.gremium)?.kind != GremiumKind.fractie)
        m
  ]..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  final picked = await showDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Op welke agenda?'),
      children: [
        if (open.isEmpty)
          const Padding(
              padding: EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: Text('Er is nog geen vergadering gepland.')),
        for (final m in open)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            title: Text(m.name),
            subtitle: Text([
              fmtDate(m.startsAt),
              if (c.isConcept(m.subject)) 'Concept',
            ].join(' · ')),
            onTap: () => Navigator.pop(context, m.subject),
          ),
      ],
    ),
  );
  if (picked == null || !context.mounted) return;
  await act(context, () => c.scheduleTopic(t.subject, picked));
}

Future<void> _editTopic(BuildContext context, [PlanTopic? t]) {
  final c = context.council;
  final name = TextEditingController(text: t?.name);
  final description = TextEditingController(text: t?.description);
  final now = DateTime.now();
  var month = t?.month ?? DateTime(now.year, now.month + 1);
  var kind = t?.kind ?? PlanKind.besluit;
  var gremium = c.gremium(t?.gremium)?.subject;
  var who = c.member(t?.responsible)?.subject;
  final first = month.year < now.year ? month.year : now.year;
  return showForm(
    context,
    title: t == null ? 'Onderwerp plannen' : 'Gepland onderwerp',
    required: name,
    fields: (context, setState) => [
      TextField(
        controller: name,
        autofocus: t == null,
        decoration: const InputDecoration(labelText: 'Onderwerp'),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<int>(
        initialValue: month.month,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Maand'),
        items: [
          for (var m = 1; m <= 12; m++)
            DropdownMenuItem(
                value: m,
                child:
                    Text(DateFormat('MMMM', 'nl').format(DateTime(2000, m)))),
        ],
        onChanged: (m) =>
            setState(() => month = DateTime(month.year, m ?? month.month)),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<int>(
        initialValue: month.year,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Jaar'),
        items: [
          for (var y = first; y <= now.year + 10; y++)
            DropdownMenuItem(value: y, child: Text('$y')),
        ],
        onChanged: (y) =>
            setState(() => month = DateTime(y ?? month.year, month.month)),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<PlanKind>(
        initialValue: kind,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Wat doet de raad ermee'),
        items: [
          for (final k in PlanKind.values)
            DropdownMenuItem(value: k, child: Text(planKindLabel(k))),
        ],
        onChanged: (k) => setState(() => kind = k ?? kind),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<String?>(
        initialValue: gremium,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Gremium'),
        items: [
          const DropdownMenuItem(child: Text('Nog niet bekend')),
          for (final g in c.gremia)
            if (!g.secret && g.kind != GremiumKind.fractie)
              DropdownMenuItem(value: g.subject, child: Text(g.name)),
        ],
        onChanged: (g) => setState(() => gremium = g),
      ),
      const SizedBox(height: 12),
      whoField(context, who, (w) => setState(() => who = w),
          label: 'Portefeuillehouder'),
      const SizedBox(height: 12),
      TextField(
        controller: description,
        minLines: 2,
        maxLines: 6,
        decoration: const InputDecoration(labelText: 'Toelichting'),
      ),
    ],
    save: () => t == null
        ? c.addPlanTopic(
            name: name.text,
            month: month,
            kind: kind,
            description: description.text,
            gremium: gremium,
            responsible: who)
        : c.updatePlanTopic(t.subject,
            name: name.text,
            month: month,
            kind: kind,
            description: description.text,
            gremium: gremium,
            responsible: who),
  );
}
