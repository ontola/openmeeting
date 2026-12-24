import 'package:flutter/material.dart';

import '../data/council.dart';
import '../data/models.dart';
import 'agenda_item_screen.dart';
import 'common.dart';
import 'theme.dart';

/// The documents and agenda items I saved, and those of my fractie.
class SavedDocsScreen extends StatelessWidget {
  const SavedDocsScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const SavedDocsScreen());

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    List<Widget> rows(Channel by) => [
          for (final i in c.savedItems(by)) _ItemRow(i),
          for (final d in c.savedDocs(by)) DocRow(doc: d),
        ];
    final mine = rows(Channel.prive);
    final ours = rows(Channel.fractie);
    Widget list(List<Widget> rows) => Card(
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (final (i, r) in rows.indexed) ...[
              if (i > 0) const Divider(),
              r,
            ],
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Bewaard')),
      body: mine.isEmpty && ours.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                    'Bewaar een stuk of agendapunt voor jezelf of voor je '
                    'fractie, dan vind je het hier terug. De knoppen staan '
                    'bij het stuk en bij het agendapunt.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: context.om.muted)),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
              children: [
                  Readable(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (mine.isNotEmpty) ...[
                            const SectionTitle('Voor mij'),
                            list(mine),
                          ],
                          if (ours.isNotEmpty) ...[
                            const SectionTitle('Van de fractie'),
                            list(ours),
                          ],
                        ]),
                  ),
                ]),
    );
  }
}

/// A marked agenda item, with the meeting it is in.
class _ItemRow extends StatelessWidget {
  const _ItemRow(this.item);
  final AgendaItem item;

  @override
  Widget build(BuildContext context) {
    final m = context.council.meetingOf(item);
    return ListTile(
      leading: Icon(Icons.bookmark, color: context.om.seal),
      title: Text(item.name),
      subtitle: Text([
        'Agendapunt ${item.number}',
        if (m != null) '${m.name}, ${fmtDate(m.startsAt)}',
      ].join(' · ')),
      trailing: const Icon(Icons.chevron_right),
      onTap: () =>
          Navigator.of(context).push(AgendaItemScreen.route(item.subject)),
    );
  }
}

/// Saves [doc], a document or agenda item, for me or for my fractie, beside its details.
class SaveDocChips extends StatelessWidget {
  const SaveDocChips({super.key, required this.doc});
  final String doc;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    Widget chip(String label, Channel by) {
      final on = c.isSaved(doc, by);
      return FilterChip(
        avatar: Icon(on ? Icons.bookmark : Icons.bookmark_border, size: 18),
        label: Text(label),
        selected: on,
        showCheckmark: false,
        onSelected: (v) => act(context, () => c.setSaved(doc, by, v)),
      );
    }

    return Wrap(spacing: 8, runSpacing: 8, children: [
      chip('Bewaren voor mij', Channel.prive),
      if (c.canSaveForFractie(doc) || c.isSaved(doc, Channel.fractie))
        chip('Voor de fractie', Channel.fractie),
    ]);
  }
}
