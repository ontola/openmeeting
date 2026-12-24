import 'package:flutter/material.dart';

import '../data/council.dart';
import '../data/listing.dart';
import '../data/models.dart';
import 'agenda_item_screen.dart';
import 'common.dart';
import 'follow_ups.dart';
import 'theme.dart';

/// Every document of the council, by kind, gremium and period, to save as a
/// list.
class DocumentsListScreen extends StatefulWidget {
  const DocumentsListScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const DocumentsListScreen());

  @override
  State<DocumentsListScreen> createState() => _DocumentsListScreenState();
}

class _DocumentsListScreenState extends State<DocumentsListScreen> {
  DocKind? _kind;
  String? _gremium;
  DateTimeRange? _period;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final all = [for (final d in c.allDocs) (d, c.meetingOfDoc(d))];
    final gremia = {for (final (_, m) in all) m?.gremium};
    final shown = [
      for (final (d, m) in all)
        if ((_kind == null || d.kind == _kind) &&
            (_gremium == null || m?.gremium == _gremium) &&
            inPeriod(m?.startsAt, _period))
          (d, m)
    ];
    final groups = <String, List<Doc>>{};
    for (final (d, m) in shown) {
      (groups[m == null
              ? 'Zonder vergadering'
              : '${m.name}, ${fmtDate(m.startsAt)}'] ??= [])
          .add(d);
    }
    final sections = groups.entries.toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Stukken'), actions: [
        ExportButton(
          name: 'stukken',
          rows: () => [
            const ['Datum', 'Soort', 'Titel', 'Vergadering', 'Agendapunt'],
            for (final (d, m) in shown)
              if (c.exportable(d.r))
                [
                  m?.startsAt ?? '',
                  docKindLabel(d.kind),
                  LinkCell.of(d.name, d.url),
                  m?.name ?? '',
                  c.item(d.agendaItem)?.name ?? '',
                ],
          ],
        ),
      ]),
      // Years of documents: only the meetings in view are built.
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        itemCount: sections.length + 1,
        itemBuilder: (context, n) => Readable(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: n > 0
                ? [
                    SectionTitle(sections[n - 1].key),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(children: [
                        for (final (i, d) in sections[n - 1].value.indexed) ...[
                          if (i > 0) const Divider(),
                          DocRow(doc: d),
                        ],
                      ]),
                    ),
                  ]
                : [
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      MenuChip<DocKind?>(
                        icon: Icons.filter_list,
                        label:
                            _kind == null ? 'Elke soort' : docKindLabel(_kind!),
                        active: _kind != null,
                        options: [
                          (null, 'Elke soort'),
                          for (final k in DocKind.values) (k, docKindLabel(k)),
                        ],
                        onPick: (k) => setState(() => _kind = k),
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
                      PeriodChip(
                        period: _period,
                        onPick: (p) => setState(() => _period = p),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                          shown.isEmpty
                              ? 'Niets met deze keuze.'
                              : shown.length == 1
                                  ? '1 stuk'
                                  : '${shown.length} stukken',
                          style: TextStyle(color: context.om.muted)),
                    ),
                  ],
          ),
        ),
      ),
    );
  }
}
