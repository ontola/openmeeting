import 'package:flutter/material.dart';

import '../data/council.dart';
import '../data/models.dart';
import '../data/ns.dart';
import 'agenda_item_screen.dart';
import 'common.dart';
import 'document_screen.dart';
import 'meeting_screen.dart';
import 'theme.dart';

/// Everything I annotated or commented on, the latest first, to find it back.
class MyNotesScreen extends StatelessWidget {
  const MyNotesScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const MyNotesScreen());

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    // What opens: a document, an agenda item or a meeting.
    final notes = [
      for (final n in context.council.myNotes)
        if (n.about.isA(OmClass.document) ||
            n.about.isA(OmClass.agendaItem) ||
            n.about.isA(AtomicNs.meeting))
          n
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Mijn aantekeningen')),
      body: notes.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                    'Hier komen de stukken en agendapunten waar je iets bij '
                    'hebt gemarkeerd, getekend of geschreven.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: om.muted)),
              ),
            )
          : ListView(padding: const EdgeInsets.all(16), children: [
              Readable(
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(children: [
                    for (final (i, n) in notes.indexed) ...[
                      if (i > 0) const Divider(),
                      _row(context, n),
                    ],
                  ]),
                ),
              ),
            ]),
    );
  }

  Widget _row(BuildContext context, MyNotes n) {
    final c = context.council;
    final r = n.about;
    final doc = r.isA(OmClass.document) ? Doc(r) : null;
    final item = doc != null
        ? c.item(doc.agendaItem)
        : r.isA(OmClass.agendaItem)
            ? AgendaItem(r)
            : null;
    final m = doc != null
        ? c.meetingOfDoc(doc)
        : item != null
            ? c.meetingOf(item)
            : c.meeting(r.subject);
    String many(int n, String one, String more) => '$n ${n == 1 ? one : more}';
    return ListTile(
      leading: Icon(
          doc != null ? Icons.description_outlined : Icons.event_note_outlined,
          color: context.om.muted),
      title: Text(doc?.name ?? item?.name ?? m?.name ?? ''),
      subtitle: Text([
        if (m != null) '${m.name}, ${fmtDay(m.startsAt)}',
        [
          if (n.strokes > 0) many(n.strokes, 'markering', 'markeringen'),
          if (n.remarks > 0) many(n.remarks, 'reactie', 'reacties'),
          if (n.pages.isNotEmpty) 'blz. ${n.pages.join(', ')}',
        ].join(' · '),
      ].join('\n')),
      onTap: () => Navigator.of(context).push(doc != null
          ? DocumentScreen.route(doc.subject, page: n.pages.firstOrNull ?? 1)
          : item != null
              ? AgendaItemScreen.route(item.subject)
              : MeetingScreen.route(r.subject)),
    );
  }
}
