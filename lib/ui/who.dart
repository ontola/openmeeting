import 'package:flutter/material.dart';

import '../data/council.dart';
import '../data/listing.dart';
import '../data/models.dart';
import 'agenda_item_screen.dart';
import 'common.dart';
import 'document_screen.dart';
import 'follow_ups.dart';
import 'theme.dart';

/// Wie is wie: the council by fractie, each with their page.
class WhoScreen extends StatelessWidget {
  const WhoScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const WhoScreen());

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    return Scaffold(
      appBar: AppBar(title: const Text('Wie is wie')),
      body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: [
            Readable(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final MapEntry(key: party, value: people)
                        in c.membersByParty.entries) ...[
                      SectionTitle(
                          party.isEmpty ? 'College en griffie' : party),
                      Card(
                        clipBehavior: Clip.antiAlias,
                        child: Column(children: [
                          if (party.isNotEmpty) ...[
                            ListTile(
                              leading: const SizedBox(
                                  width: 32,
                                  child: Icon(Icons.how_to_vote_outlined)),
                              title: const Text('Stemgedrag van de fractie'),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => Navigator.of(context)
                                  .push(ProfileScreen.ofParty(party)),
                            ),
                            const Divider(),
                          ],
                          for (final (n, m) in people.indexed) ...[
                            if (n > 0) const Divider(),
                            ListTile(
                              leading: Initials(m),
                              title: Text(m.name),
                              subtitle: m.role.isEmpty ? null : Text(m.role),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => Navigator.of(context)
                                  .push(ProfileScreen.ofMember(m.subject)),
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

/// A member's page, or a fractie's: who it is, how they voted and what they
/// submitted.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen._({this.member, this.party});
  final String? member;
  final String? party;

  static Route<void> ofMember(String member) =>
      MaterialPageRoute(builder: (_) => ProfileScreen._(member: member));
  static Route<void> ofParty(String party) =>
      MaterialPageRoute(builder: (_) => ProfileScreen._(party: party));

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final m = c.member(member);
    final people =
        m != null ? [m] : c.membersByParty[party] ?? const <Member>[];
    final name = m?.name ?? party ?? '';
    final ids = {for (final p in people) p.subject};
    final votes = c.votingRecord(ids);
    final submitted = [
      for (final s in c.submissions)
        if (c.submittersOf(s.view).any((p) => ids.contains(p.subject))) s
    ];
    final gremia = [
      for (final g in c.gremia)
        if (m != null &&
            !g.secret &&
            g.kind != GremiumKind.fractie &&
            g.members.contains(m.subject))
          g.name
    ];
    final total = {
      for (final choice in Choice.values)
        choice: votes.fold<int>(0, (n, v) => n + (v.cast[choice] ?? 0))
    };
    return Scaffold(
      appBar: AppBar(title: Text(m == null ? 'Fractie' : 'Profiel'), actions: [
        if (votes.isNotEmpty)
          ExportButton(
            name: 'stemgedrag ${name.toLowerCase()}',
            rows: () => [
              ['Datum', 'Stuk', 'Uitslag', ...Choice.values.map(choiceLabel)],
              for (final v in votes)
                if (c.exportable(v.doc.r))
                  [
                    v.vote.closedAt!,
                    LinkCell.of(v.doc.name, v.doc.url),
                    v.vote.result,
                    for (final choice in Choice.values)
                      '${v.cast[choice] ?? 0}',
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
                    Row(children: [
                      if (m != null) ...[
                        Initials(m, size: 56),
                        const SizedBox(width: 14),
                      ],
                      Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Heading(Text(name,
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall)),
                              Text(
                                  m == null
                                      ? people.map((p) => p.name).join(', ')
                                      : [m.role, m.party]
                                          .where((s) => s.isNotEmpty)
                                          .join(' · '),
                                  style: TextStyle(color: om.muted)),
                              if (gremia.isNotEmpty)
                                Text(gremia.join(', '),
                                    style: TextStyle(color: om.muted)),
                            ]),
                      ),
                    ]),
                    const SectionTitle('Stemgedrag',
                        icon: Icons.how_to_vote_outlined),
                    if (votes.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                        child: Text(
                            '${votes.length} ${votes.length == 1 ? 'stemming' : 'stemmingen'}: '
                            '${_counts(total)}',
                            style: TextStyle(color: om.muted)),
                      ),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(children: [
                        if (votes.isEmpty)
                          ListTile(
                              title: Text('Nog niet gestemd.',
                                  style: TextStyle(color: om.muted))),
                        for (final (n, v) in votes.indexed) ...[
                          if (n > 0) const Divider(),
                          _VoteTile(line: v, single: m != null),
                        ],
                      ]),
                    ),
                    if (submitted.isNotEmpty) ...[
                      const SectionTitle('Ingediend',
                          icon: Icons.edit_document),
                      Card(
                        clipBehavior: Clip.antiAlias,
                        child: Column(children: [
                          for (final (n, s) in submitted.indexed) ...[
                            if (n > 0) const Divider(),
                            switch (s.view) {
                              final Doc d => DocRow(doc: d),
                              final v => FollowUpTile(followUp: v as Question),
                            },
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

/// "8 voor, 3 tegen": without what nobody chose.
String _counts(Map<Choice, int> t) => [
      for (final c in Choice.values)
        if ((t[c] ?? 0) > 0) '${t[c]} ${choiceLabel(c).toLowerCase()}'
    ].join(', ');

class _VoteTile extends StatelessWidget {
  const _VoteTile({required this.line, required this.single});
  final VotingLine line;

  /// One member's vote, not a fractie's.
  final bool single;

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    final v = line.vote;
    final mine =
        line.cast.entries.where((e) => e.value > 0).map((e) => e.key).toList();
    // A fractie that voted as one reads like one vote.
    final one = mine.length == 1 ? mine.first : null;
    return ListTile(
      title: Text(line.doc.name,
          style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Tag(single && one != null ? choiceLabel(one) : _counts(line.cast),
                  icon: switch (one) {
                    Choice.voor => Icons.thumb_up_outlined,
                    Choice.tegen => Icons.thumb_down_outlined,
                    _ => Icons.how_to_vote_outlined,
                  },
                  color: switch (one) {
                    Choice.voor => om.done,
                    Choice.tegen => om.live,
                    _ => om.muted,
                  }),
              Text('${v.result} · ${fmtDate(v.closedAt!)}'),
            ]),
      ),
      onTap: () =>
          Navigator.of(context).push(DocumentScreen.route(line.doc.subject)),
    );
  }
}
