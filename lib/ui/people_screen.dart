import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/council.dart';
import '../data/join.dart';
import '../data/models.dart';
import '../data/rights.dart';
import 'app.dart';
import 'common.dart';
import 'theme.dart';

/// The clerk's list of people: what each one is (griffie, raadslid, college,
/// fractie, geen), whether they joined, and a join link to send them.
class PeopleScreen extends StatelessWidget {
  const PeopleScreen({super.key});

  static const _labels = {
    MemberAccess.griffie: 'Griffie',
    MemberAccess.raadslid: 'Raadslid',
    MemberAccess.college: 'College',
    MemberAccess.fractie: 'Fractielid',
    MemberAccess.geen: 'Geen toegang',
  };

  @override
  Widget build(BuildContext context) {
    final c = CouncilScope.of(context);
    final config = AppConfig.of(context);
    final om = context.om;
    return Scaffold(
      appBar: AppBar(title: const Text('Leden en rollen')),
      body: ListView(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Text(
              'Wat iemand is, bepaalt welke drives die kan lezen. Besloten stukken '
              'lezen griffie, raadsleden en college; fractieleden lezen wat '
              'openbaar is en hun eigen fractie.',
              style: TextStyle(color: om.muted)),
        ),
        for (final m in c.members)
          ListTile(
            title: Text(m.name),
            subtitle: Text([
              if (m.party.isNotEmpty) m.party,
              c.joined(m.subject) ? 'gekoppeld' : 'nog niet gekoppeld',
            ].join(' · ')),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              DropdownButton<MemberAccess>(
                value: c.accessOf(m),
                underline: const SizedBox.shrink(),
                onChanged: (a) {
                  if (a != null) c.setAccess(m.subject, a);
                },
                items: [
                  for (final a in MemberAccess.values)
                    DropdownMenuItem(value: a, child: Text(_labels[a]!)),
                ],
              ),
              if (config.invite != null)
                IconButton(
                  tooltip: 'Uitnodiging voor ${m.name}',
                  icon: const Icon(Icons.link),
                  onPressed: () => _invite(context, c, config, m),
                ),
            ]),
          ),
      ]),
    );
  }

  Future<void> _invite(
      BuildContext context, Council c, AppConfig config, Member m) async {
    final caucus = c.caucusFor(m.subject);
    if (caucus == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Geen fractiedrive voor ${m.party.isEmpty ? m.name : m.party}.')));
      return;
    }
    final claim = await c.claimFor(m.subject);
    final made = await config.invite!(claim);
    if (made == null || !context.mounted) return;
    final link = JoinLink(
            server: made.server,
            invite: made.invite,
            council: c.drives.council,
            caucus: caucus,
            member: m.subject)
        .encode();
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Uitnodiging voor ${m.name}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text(
              'Stuur deze link. Wie hem in OpenMeeting opent, wordt aan deze '
              'kaart gekoppeld. De link werkt één keer en twee weken lang.'),
          const SizedBox(height: 12),
          SelectableText(link, style: const TextStyle(fontSize: 12)),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Sluiten')),
          FilledButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: link));
              Navigator.pop(context);
            },
            child: const Text('Kopiëren'),
          ),
        ],
      ),
    );
  }
}
