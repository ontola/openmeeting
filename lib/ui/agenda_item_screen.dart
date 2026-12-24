import 'package:flutter/material.dart';

import '../data/council.dart';
import '../data/models.dart';
import 'common.dart';
import 'doc_thumb.dart';
import 'dossiers.dart';
import 'recording.dart';
import 'document_screen.dart';
import 'drafts_screen.dart';
import 'follow_ups.dart';
import 'manage.dart';
import 'remarks.dart';
import 'role.dart';
import 'secrecy_register.dart';
import 'saved_docs.dart';
import 'theme.dart';
import 'zaak.dart';

class AgendaItemScreen extends StatelessWidget {
  const AgendaItemScreen({super.key, required this.item});
  final String item;

  static Route<void> route(String item) =>
      MaterialPageRoute(builder: (_) => AgendaItemScreen(item: item));

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final i = c.item(item);
    final m = i == null ? null : c.meetingOf(i);
    return Scaffold(
      appBar: AppBar(title: Text(m?.name ?? 'Agendapunt'), actions: [
        if (i != null) RemarksButton(about: i.subject, title: i.name),
      ]),
      body: AgendaItemPane(item: item),
    );
  }
}

/// One agenda item: its explanation, decision and documents.
class AgendaItemPane extends StatelessWidget {
  const AgendaItemPane({super.key, required this.item});
  final String item;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final i = c.item(item);
    if (i == null) {
      return const Center(child: Text('Dit agendapunt bestaat niet meer.'));
    }
    final docs = c.docs(i.subject, withHeld: context.clerk);
    final drafts = c.draftsOf(i.subject);

    return ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          Readable(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text('Agendapunt ${i.number}',
                          style: TextStyle(
                              color: om.muted, fontWeight: FontWeight.w700)),
                    ),
                    SecrecyTag(c.secrecyOfItem(i)),
                    if (context.clerk && !c.inSecretMeeting(i.subject))
                      SecrecyMenu(
                          current: i.secrecy,
                          onPick: (s) async {
                            await c.setItemSecrecy(i.subject, s);
                            if (s == Secrecy.geheim && context.mounted) {
                              await showSecrecyEditor(context, i.subject);
                            }
                          }),
                  ]),
                  const SizedBox(height: 4),
                  Heading(Text(i.name,
                      style: Theme.of(context).textTheme.headlineSmall)),
                  DossierLinks(about: i.subject),
                  const SizedBox(height: 8),
                  SaveDocChips(doc: i.subject),
                  if (c.recordingOf(i) != null) ...[
                    const SizedBox(height: 12),
                    WatchItemButton(item: i),
                  ],
                  if (i.kind == ItemKind.hamerstuk) ...[
                    const SizedBox(height: 8),
                    const Align(
                        alignment: Alignment.centerLeft,
                        child: Tag('Hamerstuk', icon: Icons.gavel)),
                  ],
                  if (i.description.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(i.description,
                        style: const TextStyle(fontSize: 16, height: 1.45)),
                  ],
                  if (i.decision.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: om.done.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border:
                            Border.all(color: om.done.withValues(alpha: 0.3)),
                      ),
                      child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.task_alt, color: om.done),
                            const SizedBox(width: 10),
                            Expanded(
                                child: Text(i.decision,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600))),
                          ]),
                    ),
                  ],
                  CommitmentsSection(item: i.subject),
                  const SectionTitle('Stukken'),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(children: [
                      for (final (n, d) in docs.indexed) ...[
                        if (n > 0) const Divider(),
                        DocRow(doc: d, at: i.subject),
                      ],
                      if (docs.isEmpty && !context.clerk)
                        ListTile(
                            title: Text('Nog geen stukken.',
                                style: TextStyle(color: om.muted))),
                      if (docs.isNotEmpty && context.clerk) const Divider(),
                      if (context.clerk)
                        ListTile(
                          leading:
                              Icon(Icons.note_add_outlined, color: om.seal),
                          title: Text('Stuk toevoegen',
                              style: TextStyle(
                                  color: om.seal, fontWeight: FontWeight.w700)),
                          onTap: () => showDocEditor(context, item: i.subject),
                        ),
                      if (context.clerk)
                        ListTile(
                          leading:
                              Icon(Icons.library_add_outlined, color: om.seal),
                          title: Text('Meer bestanden tegelijk',
                              style: TextStyle(
                                  color: om.seal, fontWeight: FontWeight.w700)),
                          onTap: () => addManyDocs(context, item: i.subject),
                        ),
                      if (context.clerk)
                        ListTile(
                          leading: Icon(Icons.link, color: om.seal),
                          title: Text('Stuk van een andere agenda',
                              style: TextStyle(
                                  color: om.seal, fontWeight: FontWeight.w700)),
                          onTap: () => linkExistingDoc(context, i.subject),
                        ),
                      if (context.clerk)
                        ZaakTile(key: ValueKey(i.subject), item: i.subject),
                    ]),
                  ),
                  // The fractie cannot write on what it cannot see yet.
                  if (!c.isConcept(i.subject)) ...[
                    const SectionTitle('Fractiedocumenten'),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(children: [
                        for (final d in drafts) ...[
                          DraftRow(draft: d),
                          const Divider(),
                        ],
                        ListTile(
                          leading: Icon(Icons.edit_document, color: om.seal),
                          title: Text('Motie, amendement of inbreng schrijven',
                              style: TextStyle(
                                  color: om.seal, fontWeight: FontWeight.w700)),
                          onTap: () => startDraft(context, item: i.subject),
                        ),
                      ]),
                    ),
                  ],
                ]),
          ),
        ]);
  }
}

/// A document in a list: kind, pages, and whether there is a vote or caucus
/// talk about it.
class DocRow extends StatelessWidget {
  const DocRow({super.key, required this.doc, this.at});
  final Doc doc;

  /// The agenda item or meeting it is listed on. When that is not its own,
  /// the row says where it comes from.
  final String? at;
  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final votes = at == null ? c.votes(doc.subject) : c.votesAt(at!, doc);
    final open = votes.any((v) => v.isOpen);
    final comments = c.remarkCount(doc.subject);
    final linked = at != null && at != doc.agendaItem;
    final from = linked ? c.meetingOfDoc(doc) : null;
    return ListTile(
      leading: DocThumb(doc: doc),
      title:
          Text(doc.name, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                  '${docKindLabel(doc.kind)}${doc.pages > 0 ? ' · ${doc.pages} blz.' : ''}'),
              if (from != null)
                Tag('Uit ${from.name}, ${fmtShortDay(from.startsAt)}',
                    icon: Icons.link),
              if (c.secrecyOfDoc(doc) != Secrecy.openbaar)
                SecrecyTag(c.secrecyOfDoc(doc)),
              if (doc.heldBack)
                Tag('Concept', icon: Icons.edit_note, color: om.mineInk),
              if (context.clerk && !c.hasContent(doc))
                Tag('Nog geen bestand',
                    icon: Icons.hourglass_empty, color: om.mineInk),
              if (open)
                Tag('Stemming open',
                    icon: Icons.how_to_vote_outlined, color: om.live),
              if (!open && votes.isNotEmpty)
                Tag(votes.last.result.split(',').first,
                    icon: Icons.how_to_vote_outlined,
                    color: votes.last.result.startsWith('Aangenomen')
                        ? om.done
                        : om.live),
              if (comments > 0) RemarkCount(comments),
            ]),
      ),
      trailing: !context.clerk
          ? const Icon(Icons.chevron_right)
          : linked
              ? IconButton(
                  tooltip: 'Van deze agenda halen',
                  icon: Icon(Icons.link_off, color: om.muted),
                  onPressed: () =>
                      act(context, () => c.unlinkDoc(doc.subject, at!)))
              : DocMenu(doc: doc),
      onTap: () =>
          Navigator.of(context).push(DocumentScreen.route(doc.subject)),
    );
  }
}
