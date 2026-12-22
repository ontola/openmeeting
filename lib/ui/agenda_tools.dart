import 'package:flutter/material.dart';

import '../data/council.dart';
import '../data/models.dart';
import 'common.dart';
import 'theme.dart';

/// Taking over agenda items, and a gremium's standard agenda.

/// Lets the clerk pick another meeting and which of its items [meeting]
/// takes over.
Future<void> showCopyItems(BuildContext context, String meeting) async {
  final c = context.council;
  final from = await showDialog<Meeting>(
    context: context,
    builder: (context) {
      final sources = c.copySources(meeting);
      return AlertDialog(
        title: const Text('Overnemen uit'),
        contentPadding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
        content: SizedBox(
          width: 480,
          child: sources.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Text('Er is nog geen andere vergadering met een '
                      'agenda.'))
              : ListView(shrinkWrap: true, children: [
                  for (final m in sources)
                    ListTile(
                      title: Text(m.name),
                      subtitle: Text([
                        capitalize(fmtDay(m.startsAt)),
                        if (c.isConcept(m.subject)) 'concept',
                      ].join(', ')),
                      onTap: () => Navigator.pop(context, m),
                    ),
                ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Annuleren')),
        ],
      );
    },
  );
  if (from == null || !context.mounted) return;
  final items = await pickItems(context, from.subject,
      title: 'Agendapunten overnemen',
      explanation: 'De stukken staan daarna op beide agenda\'s, zonder kopie. '
          'Besluiten en stemmingen blijven bij ${from.name}. Wat geheim is '
          'kan niet mee.',
      action: 'Overnemen',
      allow: c.canCopy,
      ticked: (_) => false);
  if (items == null || items.isEmpty || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  await act(context, () async {
    final missing =
        await c.copyItems([for (final i in items) i.subject], meeting);
    messenger.showSnackBar(SnackBar(
        content: Text([
      items.length == 1
          ? '1 agendapunt overgenomen.'
          : '${items.length} agendapunten overgenomen.',
      if (missing.isNotEmpty)
        'Voeg deze stukken zelf nog toe: ${missing.join(', ')}.',
    ].join(' '))));
  });
}

/// Keeps items of [meeting]'s agenda as the standard agenda of its gremium.
Future<void> showStandardAgenda(BuildContext context, Meeting meeting) async {
  final c = context.council;
  final g = c.gremium(meeting.gremium);
  if (g == null) return;
  final items = await pickItems(context, meeting.subject,
      title: 'Standaardagenda',
      explanation: 'Nieuwe vergaderingen van ${g.name} beginnen met deze '
          'punten, zonder stukken.'
          '${g.standardAgenda.isEmpty ? '' : ' De huidige standaardagenda wordt vervangen.'}',
      action: 'Bewaren',
      allow: c.fitsStandardAgenda,
      // What returns every time, such as the opening, has no documents.
      ticked: (i) => c.docs(i.subject).isEmpty);
  if (items == null || items.isEmpty || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  await act(context, () async {
    await c.setStandardAgenda(g.subject, items);
    messenger.showSnackBar(
        SnackBar(content: Text('Standaardagenda van ${g.name} bewaard')));
  });
}

/// Ticks items of [meeting]'s agenda, those that [allow] lets through. A
/// main item brings its sub-items along. Null when cancelled.
Future<List<AgendaItem>?> pickItems(BuildContext context, String meeting,
    {required String title,
    required String explanation,
    required String action,
    required bool Function(AgendaItem) allow,
    required bool Function(AgendaItem) ticked}) {
  final c = context.council;
  final om = context.om;
  final items = c.agenda(meeting).where(allow).toList();
  final chosen = {
    for (final i in items)
      if (ticked(i)) i.subject
  };
  return showDialog<List<AgendaItem>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(explanation,
                      style: TextStyle(color: om.muted, fontSize: 13)),
                  const SizedBox(height: 8),
                  for (final i in items)
                    CheckboxListTile(
                      contentPadding:
                          EdgeInsets.only(left: i.parent == meeting ? 0 : 24),
                      title: Text('${i.number}. ${i.name}'),
                      subtitle: switch (c.docs(i.subject).length) {
                        0 => null,
                        1 => const Text('1 stuk'),
                        final n => Text('$n stukken'),
                      },
                      value: chosen.contains(i.subject),
                      onChanged: (on) => setState(() {
                        final all = [
                          i.subject,
                          for (final s in items)
                            if (s.parent == i.subject) s.subject
                        ];
                        on ?? false
                            ? chosen.addAll(all)
                            : chosen.removeAll(all);
                      }),
                    ),
                ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Annuleren')),
          FilledButton(
              onPressed: chosen.isEmpty
                  ? null
                  : () => Navigator.pop(context, [
                        for (final i in items)
                          if (chosen.contains(i.subject)) i
                      ]),
              child: Text(action)),
        ],
      ),
    ),
  );
}
