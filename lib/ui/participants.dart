import 'package:flutter/material.dart';

import '../data/council.dart';
import '../data/models.dart';
import 'common.dart';
import 'role.dart';
import 'theme.dart';

/// Who takes part, in short: "Gemeenteraad (12)", or "14 personen" when the
/// clerk picked them.
String participantsLabel(
    BuildContext context, String? gremium, List<String>? picked) {
  final c = context.council;
  final n = c.participantsIn(gremium, picked).length;
  if (picked == null || picked.isEmpty) {
    final g = c.gremium(gremium);
    if (g != null) return '${g.name} ($n)';
  }
  return n == 1 ? '1 persoon' : '$n personen';
}

/// The participants of [meeting] on its page. Tapping shows their names; the
/// clerk changes them there.
class ParticipantsButton extends StatelessWidget {
  const ParticipantsButton({super.key, required this.meeting});
  final Meeting meeting;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final who = c.participants(meeting);
    if (who.isEmpty && !context.clerk) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        key: const ValueKey('participants'),
        style: TextButton.styleFrom(padding: EdgeInsets.zero),
        icon: const Icon(Icons.groups_outlined, size: 20),
        label:
            Text(who.length == 1 ? '1 deelnemer' : '${who.length} deelnemers'),
        onPressed: () => _open(context),
      ),
    );
  }

  Future<void> _open(BuildContext context) async {
    final c = context.council;
    if (context.clerk) {
      final picked = await pickParticipants(context,
          gremium: meeting.gremium,
          secrecy: meeting.secrecy,
          now: [for (final m in c.participants(meeting)) m.subject]);
      if (picked == null || !context.mounted) return;
      await act(context, () => c.setParticipants(meeting.subject, picked));
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Deelnemers'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final m in c.participants(meeting))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(m.name),
                  subtitle: _about(m),
                ),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Sluiten')),
        ],
      ),
    );
  }
}

Widget? _about(Member m) {
  final text = [m.role, m.party].where((s) => s.isNotEmpty).join(', ');
  return text.isEmpty ? null : Text(text);
}

/// Ticks people, one by one or a whole gremium. Null when cancelled. For a
/// geheim gremium only its members: nobody else can read the meeting.
Future<List<String>?> pickParticipants(BuildContext context,
    {required String? gremium,
    required List<String> now,
    Secrecy secrecy = Secrecy.openbaar}) {
  final c = context.council;
  final om = context.om;
  final own = c.gremium(gremium);
  final secret = own?.secret ?? false;
  final people = secret ? c.participantsIn(gremium, null) : c.members;
  final cards = {for (final m in people) m.subject};
  final groups = [
    for (final g in secret ? const <Gremium>[] : c.gremia)
      if (!g.secret && g.members.any(cards.contains))
        (g.name, g.members.where(cards.contains).toSet()),
  ];
  final chosen = {...now};
  return showDialog<List<String>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('Deelnemers'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                      secret
                          ? 'Alleen leden van ${own!.name} kunnen meedoen.'
                          : secrecy == Secrecy.geheim
                              ? 'Deze vergadering is geheim: alleen de '
                                  'deelnemers en de griffie zien haar.'
                              : 'Deelnemers krijgen hiermee geen extra '
                                  'rechten op besloten of geheime stukken.',
                      style: TextStyle(color: om.muted, fontSize: 13)),
                  if (groups.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Wrap(spacing: 8, runSpacing: 4, children: [
                      for (final (label, members) in groups)
                        FilterChip(
                          label: Text(label),
                          selected: members.every(chosen.contains),
                          onSelected: (on) => setState(() => on
                              ? chosen.addAll(members)
                              : chosen.removeAll(members)),
                        ),
                    ]),
                  ],
                  const SizedBox(height: 8),
                  for (final m in people)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(m.name),
                      subtitle: _about(m),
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
              onPressed: chosen.isEmpty
                  ? null
                  : () => Navigator.pop(context, chosen.toList()),
              child: const Text('Kiezen')),
        ],
      ),
    ),
  );
}
