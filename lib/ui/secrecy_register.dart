import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide View;

import '../data/council.dart';
import '../data/csv.dart';
import '../data/models.dart';
import 'common.dart';
import 'remarks.dart' show routeFor;
import 'theme.dart';

/// The interests of Woo art. 5.1 for which geheimhouding can be imposed
/// (Gemeentewet art. 87), those a council meets first. Anything else can be
/// typed.
const secrecyGrounds = [
  'Woo 5.1 lid 2 b: economische of financiële belangen',
  'Woo 5.1 lid 2 e: persoonlijke levenssfeer',
  'Woo 5.1 lid 2 f: concurrentiegevoelige bedrijfsgegevens',
  'Woo 5.1 lid 2 i: goed functioneren van het bestuur',
  'Woo 5.1 lid 2 h: beveiliging van personen en bedrijven',
  'Woo 5.1 lid 2 d: inspectie, controle en toezicht',
  'Woo 5.1 lid 2 c: opsporing en vervolging',
  'Woo 5.1 lid 2 a: internationale betrekkingen',
  'Woo 5.1 lid 2 g: bescherming van het milieu',
  'Woo 5.1 lid 1 c: vertrouwelijk verstrekte bedrijfsgegevens',
  'Woo 5.1 lid 1 d: bijzondere persoonsgegevens',
  'Woo 5.1 lid 1 e: identificatienummers',
  'Woo 5.1 lid 1 b: veiligheid van de Staat',
  'Woo 5.1 lid 1 a: eenheid van de Kroon',
];

const _bodies = ['College', 'Burgemeester', 'Raad', 'Commissie'];

/// Everything that is geheim, with its ground, reason and term, for the clerk.
class SecrecyRegisterScreen extends StatelessWidget {
  const SecrecyRegisterScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const SecrecyRegisterScreen());

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final entries = c.secrecyRegister;
    final lifted = c.liftedSecrecy;
    final groups = <String, List<SecrecyEntry>>{};
    for (final e in entries) {
      final m = c.meetingAbout(e.view.subject);
      (groups[m == null ? 'Overig' : '${m.name}, ${fmtDate(m.startsAt)}'] ??=
              [])
          .add(e);
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Geheimhouding'), actions: [
        if (entries.isNotEmpty || lifted.isNotEmpty)
          IconButton(
            tooltip: 'Register opslaan voor Excel',
            icon: const Icon(Icons.download_outlined),
            onPressed: () => act(
                context,
                () => FilePicker.saveFile(
                    dialogTitle: 'Register opslaan',
                    fileName: 'geheimhoudingsregister.csv',
                    bytes: csvBytes(_rows(c, entries, lifted)))),
          ),
      ]),
      body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: [
            Readable(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                        'Alles wat nu geheim is. Alleen de griffie ziet dit '
                        'overzicht en de motivering. Een einddatum heft de '
                        'geheimhouding niet op: dat doe je bij het stuk zelf, na '
                        'een besluit.',
                        style: TextStyle(color: om.muted, fontSize: 13)),
                    if (entries.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: Text('Er is nu niets geheim.')),
                      ),
                    for (final MapEntry(:key, :value) in groups.entries) ...[
                      SectionTitle(key),
                      Card(
                        clipBehavior: Clip.antiAlias,
                        child: Column(children: [
                          for (final (n, e) in value.indexed) ...[
                            if (n > 0) const Divider(),
                            _EntryTile(e),
                          ],
                        ]),
                      ),
                    ],
                    if (lifted.isNotEmpty) ...[
                      const SectionTitle('Opgeheven'),
                      Card(
                        clipBehavior: Clip.antiAlias,
                        child: Column(children: [
                          for (final (n, r) in lifted.indexed) ...[
                            if (n > 0) const Divider(),
                            ListTile(
                              title: Text(r.name),
                              subtitle: Text([
                                if (r.since != null)
                                  'geheim van ${fmtDate(r.since!)}',
                                'opgeheven op ${fmtDate(r.liftedAt!)}',
                                if (r.ground.isNotEmpty) r.ground,
                              ].join(' · ')),
                            ),
                          ],
                        ]),
                      ),
                    ],
                  ]),
            ),
          ]),
    );
  }
}

String _kind(View v) => switch (v) {
      Meeting() => 'Vergadering',
      AgendaItem() => 'Agendapunt',
      Doc(:final kind) => docKindLabel(kind),
      _ => '',
    };

List<List<String>> _rows(
        Council c, List<SecrecyEntry> entries, List<SecrecyRecord> lifted) =>
    [
      const [
        'Soort',
        'Titel',
        'Vergadering',
        'Grondslag',
        'Motivering',
        'Opgelegd door',
        'Opgelegd op',
        'Einddatum',
        'Eindigt als',
        'Geheim via',
        'Opgeheven op',
      ],
      for (final e in entries)
        [
          _kind(e.view),
          e.view.name,
          if (c.meetingAbout(e.view.subject) case final m?)
            '${m.name}, ${fmtDate(m.startsAt)}'
          else
            '',
          ..._details(e.record, e.since),
          e.inherited ? e.source.name : '',
          '',
        ],
      for (final r in lifted)
        ['', r.name, '', ..._details(r, r.since), '', fmtDate(r.liftedAt!)],
    ];

List<String> _details(SecrecyRecord? r, DateTime? since) => [
      r?.ground ?? '',
      r?.reason ?? '',
      r?.by ?? '',
      since == null ? '' : fmtDate(since),
      r?.until == null ? '' : fmtDate(r!.until!),
      r?.endsWhen ?? '',
    ];

class _EntryTile extends StatelessWidget {
  const _EntryTile(this.entry);
  final SecrecyEntry entry;

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    final e = entry, r = e.record;
    final route = routeFor(context, e.view.subject);
    return ListTile(
      title: Text(e.view.name,
          style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text([
            _kind(e.view),
            if (e.inherited) 'via ${e.source.name}',
            if (!e.inherited && e.since != null) 'sinds ${fmtDate(e.since!)}',
            if (!e.inherited && (r?.by.isNotEmpty ?? false)) r!.by,
          ].join(' · ')),
          if (!e.inherited && r != null) ...[
            if (r.ground.isNotEmpty) Text(r.ground),
            if (r.reason.isNotEmpty) Text(r.reason),
            if (r.until != null || r.endsWhen.isNotEmpty)
              Text('Tot ${[
                if (r.until != null) fmtDate(r.until!),
                if (r.endsWhen.isNotEmpty) r.endsWhen,
              ].join(', of ')}'),
          ],
          if (!e.inherited && (!e.complete || e.overdue(DateTime.now())))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(spacing: 6, runSpacing: 4, children: [
                if (!e.complete)
                  Tag('Nog aan te vullen',
                      icon: Icons.hourglass_empty, color: om.mineInk),
                if (e.overdue(DateTime.now()))
                  Tag('Termijn voorbij',
                      icon: Icons.event_busy, color: om.live),
              ]),
            ),
        ]),
      ),
      trailing: e.inherited
          ? null
          : IconButton(
              tooltip: 'Geheimhouding vastleggen: ${e.view.name}',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => showSecrecyEditor(context, e.view.subject),
            ),
      onTap: route == null ? null : () => Navigator.of(context).push(route),
    );
  }
}

/// Writes down why [subject] is geheim, since when and until when.
Future<void> showSecrecyEditor(BuildContext context, String subject) async {
  final c = context.council;
  final entry =
      c.secrecyRegister.where((e) => e.view.subject == subject).firstOrNull;
  if (entry == null) return;
  final r = entry.record;
  final ground = TextEditingController(text: r?.ground);
  final reason = TextEditingController(text: r?.reason);
  final ends = TextEditingController(text: r?.endsWhen);
  var by = r?.by ?? '';
  // Unknown stays unknown: a date nobody chose would be wrong.
  var since = entry.since;
  var until = r?.until;
  Future<DateTime?> pick(BuildContext context, DateTime from) => showDatePicker(
      context: context,
      initialDate: from,
      firstDate: DateTime(1990),
      lastDate: DateTime(DateTime.now().year + 50));
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('Geheimhouding vastleggen'),
        scrollable: true,
        content: SizedBox(
          width: 480,
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(entry.view.name,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text('Alleen de griffie leest wat je hier invult.',
                    style: TextStyle(color: context.om.muted, fontSize: 13)),
                const SizedBox(height: 12),
                TextField(
                  controller: ground,
                  minLines: 1,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: 'Grondslag',
                    suffixIcon: PopupMenuButton<String>(
                      tooltip: 'Grondslag kiezen',
                      icon: const Icon(Icons.arrow_drop_down),
                      onSelected: (g) => ground.text = g,
                      itemBuilder: (_) => [
                        for (final g in secrecyGrounds)
                          PopupMenuItem(value: g, child: Text(g)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reason,
                  minLines: 2,
                  maxLines: 6,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Motivering'),
                ),
                const SizedBox(height: 12),
                const Text('Opgelegd door'),
                const SizedBox(height: 6),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final b in _bodies)
                    ChoiceChip(
                      label: Text(b),
                      selected: by == b,
                      onSelected: (on) => setState(() => by = on ? b : ''),
                    ),
                ]),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.event_outlined),
                    label: Text(since == null
                        ? 'Datum opgelegd kiezen'
                        : 'Opgelegd op ${fmtDate(since!)}'),
                    onPressed: () async {
                      final d = await pick(context, since ?? DateTime.now());
                      if (d != null) setState(() => since = d);
                    },
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.event_outlined),
                    label: Text(until == null
                        ? 'Einddatum kiezen'
                        : 'Tot ${fmtDate(until!)}'),
                    onPressed: () async {
                      final d = await pick(
                          context,
                          until ??
                              DateTime.now().add(const Duration(days: 365)));
                      if (d != null) setState(() => until = d);
                    },
                  ),
                  if (until != null)
                    TextButton(
                        onPressed: () => setState(() => until = null),
                        child: const Text('Geen einddatum')),
                ]),
                const SizedBox(height: 12),
                TextField(
                  controller: ends,
                  minLines: 1,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                      labelText: 'Of eindigt als',
                      hintText: 'De koop is gesloten'),
                ),
              ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(r == null ? 'Later' : 'Annuleren')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Bewaren')),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  await act(
      context,
      () => c.describeSecrecy(subject,
          ground: ground.text,
          reason: reason.text,
          by: by,
          since: since,
          until: until,
          endsWhen: ends.text));
}
