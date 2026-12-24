import 'package:flutter/material.dart';

import '../data/council.dart';
import '../data/models.dart';
import 'agenda_item_screen.dart';
import 'common.dart';
import 'meldingen_screen.dart';
import 'theme.dart';

/// On a concept meeting, for the clerk: who can see it, what is missing, and
/// the way to publish it.
class ConceptCard extends StatelessWidget {
  const ConceptCard({super.key, required this.meeting});
  final Meeting meeting;

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    final gaps = context.council.gaps(meeting.subject).length;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: om.mine,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Heading(Text('Concept',
            style: TextStyle(color: om.mineInk, fontWeight: FontWeight.w800))),
        const SizedBox(height: 4),
        Text('Alleen de griffie ziet deze vergadering.',
            style: TextStyle(color: om.ink)),
        const SizedBox(height: 10),
        Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(
                icon: const Icon(Icons.publish_outlined, size: 18),
                label: const Text('Controleren en publiceren'),
                onPressed: () => showPublish(context, meeting.subject),
              ),
              Text(
                  gaps == 0
                      ? 'Alles is compleet'
                      : '$gaps ${gaps == 1 ? 'aandachtspunt' : 'aandachtspunten'}',
                  style: TextStyle(
                      color: om.mineInk, fontWeight: FontWeight.w700)),
            ]),
      ]),
    );
  }
}

String gapLabel(Gap g) => switch (g.kind) {
      GapKind.location => 'Er is geen locatie ingevuld',
      GapKind.agenda => 'De agenda is nog leeg',
      GapKind.documents =>
        'Geen stukken bij ${g.item!.number}. ${g.item!.name}',
      GapKind.file => '"${g.doc!.name}" heeft nog geen bestand'
          '${g.item == null ? '' : ' (${g.item!.number}. ${g.item!.name})'}',
    };

/// The check before publishing [meeting]: what is missing, and who will see
/// it. Then it publishes, and offers to tell the members.
Future<void> showPublish(BuildContext context, String meeting) async {
  final c = context.council;
  final m = c.meeting(meeting);
  if (m == null) return;
  final messenger = ScaffoldMessenger.of(context);
  final nav = Navigator.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialog) => _PublishDialog(
      meeting: meeting,
      onOpen: (item) {
        Navigator.pop(dialog, false);
        nav.push(AgendaItemScreen.route(item));
      },
    ),
  );
  if (ok != true) return;
  try {
    await c.publish(meeting);
  } catch (e) {
    messenger.showSnackBar(
        SnackBar(content: Text('Publiceren is niet helemaal gelukt: $e')));
    return;
  }
  messenger.showSnackBar(SnackBar(
    // With an action it would stay until it is dismissed.
    persist: false,
    duration: const Duration(seconds: 10),
    content: Text('${m.name} is gepubliceerd'),
    action: SnackBarAction(
      label: 'Leden attenderen',
      onPressed: () {
        // Not [context]: the concept card went when it was published.
        if (nav.mounted) {
          showAttenderen(nav.context,
              about: meeting, title: 'Agenda gepubliceerd: ${m.name}');
        }
      },
    ),
  ));
}

class _PublishDialog extends StatelessWidget {
  const _PublishDialog({required this.meeting, required this.onOpen});
  final String meeting;
  final void Function(String item) onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final m = c.meeting(meeting);
    if (m == null) return const SizedBox.shrink();
    final g = c.gremium(m.gremium);
    final secret = g?.secret ?? false;
    final gaps = c.gaps(meeting);
    final all = c.meetingDocs(meeting);
    final docs = all.where((d) => !d.heldBack).toList();
    final held = all.length - docs.length;
    final closed =
        docs.where((d) => c.secrecyOfDoc(d) != Secrecy.openbaar).length;
    return AlertDialog(
      title: const Text('Agenda publiceren?'),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${m.name}, ${fmtDay(m.startsAt)} om ${fmtTime(m.startsAt)}. '
              '${c.agenda(meeting).length} agendapunten, ${docs.length} stukken.'),
          const SizedBox(height: 8),
          Text(secret
              ? 'Daarna zien de leden van ${g!.name} deze vergadering.'
              : 'Daarna ziet iedereen met toegang tot de gemeente deze vergadering.'),
          if (!secret && closed > 0) ...[
            const SizedBox(height: 8),
            Text(closed == 1
                ? '1 stuk is besloten of geheim en blijft dat.'
                : '$closed stukken zijn besloten of geheim en blijven dat.'),
          ],
          if (held > 0) ...[
            const SizedBox(height: 8),
            Text(held == 1
                ? '1 stuk blijft nog concept: dat ziet alleen de griffie.'
                : '$held stukken blijven nog concept: die ziet alleen de '
                    'griffie.'),
          ],
          const SizedBox(height: 16),
          if (gaps.isEmpty)
            Row(children: [
              Icon(Icons.task_alt, color: om.done),
              const SizedBox(width: 10),
              const Expanded(
                  child: Text('Elk agendapunt heeft stukken en elk stuk is '
                      'in te zien.')),
            ])
          else ...[
            const Heading(Text('Nog nakijken',
                style: TextStyle(fontWeight: FontWeight.w800))),
            for (final gap in gaps)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.error_outline, color: om.mineInk),
                title: Text(gapLabel(gap)),
                trailing:
                    gap.item == null ? null : const Icon(Icons.chevron_right),
                onTap:
                    gap.item == null ? null : () => onOpen(gap.item!.subject),
              ),
          ],
        ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuleren')),
        FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(gaps.isEmpty ? 'Publiceren' : 'Toch publiceren')),
      ],
    );
  }
}

/// Asks, then takes a published [meeting] back to the concepts.
Future<void> takeBack(BuildContext context, String meeting) async {
  final c = context.council;
  final messenger = ScaffoldMessenger.of(context);
  final blocked = c.unpublishBlocked(meeting);
  if (blocked != null) {
    messenger.showSnackBar(SnackBar(content: Text(blocked)));
    return;
  }
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Terug naar concept?'),
      content: const Text(
          'Alleen de griffie ziet de vergadering dan nog. Wie de stukken al '
          'heeft gelezen of gedownload, kan ze nog hebben.'),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuleren')),
        FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Terug naar concept')),
      ],
    ),
  );
  if (ok == true && context.mounted) {
    await act(context, () => c.unpublish(meeting));
  }
}
