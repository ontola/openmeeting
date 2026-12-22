import 'package:flutter/material.dart';

import '../data/council.dart';
import '../data/models.dart';
import '../data/rights.dart';
import 'common.dart';
import 'theme.dart';

IconData channelIcon(Channel c) => switch (c) {
      Channel.fractie => Icons.groups_outlined,
      Channel.prive => Icons.lock_outline,
      Channel.raad => Icons.account_balance_outlined,
      Channel.commissie => Icons.visibility_off_outlined,
      Channel.groep => Icons.person_add_alt_outlined,
    };

Color channelInk(BuildContext context, Channel c) => switch (c) {
      Channel.fractie => context.om.caucusInk,
      Channel.prive => context.om.mineInk,
      Channel.raad => context.om.seal,
      Channel.commissie || Channel.groep => context.om.ink,
    };

/// Who reads what goes to [to].
String audienceHint(Council c, Audience to) => switch (to.channel) {
      Channel.fractie => 'Alleen je fractie leest dit',
      Channel.prive => 'Alleen jij leest dit',
      Channel.raad => 'Alle raadsleden lezen dit',
      Channel.commissie =>
        'Alleen de leden van deze geheime commissie lezen dit',
      Channel.groep => 'Alleen ${c.audienceLabel(to)} en jij lezen dit',
    };

/// Picks people to share notes on [about] with. Null when cancelled.
Future<Audience?> pickPeople(BuildContext context, String about) async {
  final c = context.council;
  final people = c.peopleFor(about)..sort((a, b) => a.name.compareTo(b.name));
  final picked = await showDialog<Set<String>>(
      context: context, builder: (_) => _PeopleDialog(people));
  if (picked == null || !context.mounted) return null;
  Audience? made;
  await act(context, () async => made = await c.shareWith(picked));
  return made;
}

class _PeopleDialog extends StatefulWidget {
  const _PeopleDialog(this.people);
  final List<Member> people;

  @override
  State<_PeopleDialog> createState() => _PeopleDialogState();
}

class _PeopleDialogState extends State<_PeopleDialog> {
  final _picked = <String>{};

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Delen met'),
        contentPadding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
        content: SizedBox(
          width: 420,
          child: ListView(shrinkWrap: true, children: [
            for (final m in widget.people)
              CheckboxListTile(
                value: _picked.contains(m.subject),
                title: Text(m.name),
                subtitle: Text([
                  if (m.party.isNotEmpty) m.party,
                  if (agentOf(m) == null) 'leest mee na het koppelen',
                ].join(' · ')),
                onChanged: (on) => setState(() => on == true
                    ? _picked.add(m.subject)
                    : _picked.remove(m.subject)),
              ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Annuleren')),
          FilledButton(
              onPressed: _picked.isEmpty
                  ? null
                  : () => Navigator.pop(context, _picked),
              child: const Text('Kiezen')),
        ],
      );
}
