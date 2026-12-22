import 'package:flutter/material.dart';

import '../data/council.dart';
import '../data/models.dart';
import 'agenda_item_screen.dart';
import 'common.dart';
import 'theme.dart';

/// The documents I saved, and those of my fractie.
class SavedDocsScreen extends StatelessWidget {
  const SavedDocsScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const SavedDocsScreen());

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final mine = c.savedDocs(Channel.prive);
    final ours = c.savedDocs(Channel.fractie);
    Widget list(List<Doc> docs) => Card(
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (final (i, d) in docs.indexed) ...[
              if (i > 0) const Divider(),
              DocRow(doc: d),
            ],
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Bewaarde stukken')),
      body: mine.isEmpty && ours.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                    'Bewaar een stuk voor jezelf of voor je fractie, dan vind '
                    'je het hier terug. De knoppen staan bij het stuk.',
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

/// Saves [doc] for me or for my fractie, beside its details.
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
