import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/templates.dart';
import 'agenda_item_screen.dart';
import 'common.dart';
import 'editor/doc_editor.dart';
import 'manage.dart';
import 'my_notes.dart';
import 'remarks.dart';
import 'role.dart';
import 'saved_docs.dart';
import 'side_bar.dart';
import 'theme.dart';

/// The caucus's documents: start one from a template, write it together,
/// link it to an agenda item later and file it with the council.
class DraftsScreen extends StatelessWidget {
  const DraftsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final drafts = c.drafts;
    final open = drafts.where((d) => !d.filed).toList();
    final filed = drafts.where((d) => d.filed).toList();
    final clerk = context.clerk;
    final templates = c.councilTemplates;
    return Scaffold(
      appBar: AppBar(title: const Text('Documenten'), actions: [
        IconButton(
          tooltip: 'Bewaard',
          icon: const Icon(Icons.bookmarks_outlined),
          onPressed: () => Navigator.of(context).push(SavedDocsScreen.route()),
        ),
        IconButton(
          tooltip: 'Mijn aantekeningen',
          icon: const Icon(Icons.border_color_outlined),
          onPressed: () => Navigator.of(context).push(MyNotesScreen.route()),
        ),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        // Another tab has its own button in the same IndexedStack.
        heroTag: 'new-draft',
        onPressed: () => startDraft(context),
        icon: const Icon(Icons.edit_document),
        label: const Text('Nieuw document'),
      ),
      body: drafts.isEmpty && !clerk
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                    'Schrijf hier met je fractie aan moties, amendementen, vragen en spreekteksten. '
                    'Iedereen in de fractie ziet wijzigingen meteen.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: om.muted)),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
              children: [
                Readable(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (open.isNotEmpty) ...[
                        const SectionTitle('In de fractie'),
                        _List(drafts: open),
                      ],
                      if (filed.isNotEmpty) ...[
                        const SectionTitle('Ingediend bij de raad'),
                        _List(drafts: filed),
                      ],
                      if (clerk) ...[
                        const SectionTitle('Sjablonen van de griffie'),
                        Card(
                          clipBehavior: Clip.antiAlias,
                          child: Column(children: [
                            for (final t in templates) ...[
                              DraftRow(draft: t),
                              const Divider(),
                            ],
                            ListTile(
                              leading: Icon(Icons.post_add, color: om.seal),
                              title: Text('Sjabloon toevoegen',
                                  style: TextStyle(
                                      color: om.seal,
                                      fontWeight: FontWeight.w700)),
                              subtitle: const Text(
                                  'Fracties beginnen hun moties en amendementen hiermee'),
                              onTap: () => _addTemplate(context),
                            ),
                          ]),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _List extends StatelessWidget {
  const _List({required this.drafts});
  final List<Draft> drafts;
  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          for (final (n, d) in drafts.indexed) ...[
            if (n > 0) const Divider(),
            DraftRow(draft: d),
          ],
        ]),
      );
}

IconData draftIcon(DocKind kind) => switch (kind) {
      DocKind.motie => Icons.campaign_outlined,
      DocKind.amendement => Icons.rule_outlined,
      _ => Icons.description_outlined,
    };

/// A caucus document in a list: its kind and the agenda item it is about.
class DraftRow extends StatelessWidget {
  const DraftRow({super.key, required this.draft});
  final Draft draft;
  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final item = c.item(draft.agendaItem);
    final comments = c.remarkCount(draft.subject);
    return ListTile(
      leading: Icon(draftIcon(draft.kind), color: om.seal),
      title:
          Text(draft.name, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(draft.kind == DocKind.bijlage
                ? 'Document'
                : docKindLabel(draft.kind)),
            if (item != null)
              Text('bij ${item.name}',
                  maxLines: context.lines(1), overflow: TextOverflow.ellipsis),
            if (comments > 0) RemarkCount(comments),
          ]),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(DraftScreen.route(draft.subject)),
    );
  }
}

/// Pick a template and a title, make the document and open it. With [item]
/// it is linked to that agenda item from the start.
Future<void> startDraft(BuildContext context, {String? item}) async {
  final c = context.council;
  if (c.writing == null) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content:
            Text('Samen schrijven werkt in de app op je tablet of telefoon.')));
    return;
  }
  // The clerk's templates when there are any, else the app's own.
  final kept = c.councilTemplates;
  final picked = await showModalBottomSheet<Object>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: ListView(shrinkWrap: true, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Heading(Text('Nieuw document',
              style: Theme.of(context).textTheme.titleLarge)),
        ),
        if (kept.isEmpty)
          for (final t in draftTemplates)
            ListTile(
              leading: Icon(draftIcon(t.kind), color: context.om.seal),
              title: Text(t.label),
              subtitle: Text(t.hint),
              onTap: () => Navigator.pop(context, t),
            )
        else ...[
          ListTile(
            leading: Icon(draftIcon(DocKind.bijlage), color: context.om.seal),
            title: Text(draftTemplates.first.label),
            subtitle: Text(draftTemplates.first.hint),
            onTap: () => Navigator.pop(context, draftTemplates.first),
          ),
          for (final t in kept)
            ListTile(
              leading: Icon(draftIcon(t.kind), color: context.om.seal),
              title: Text(t.name),
              subtitle: const Text('Sjabloon van de griffie'),
              onTap: () => Navigator.pop(context, t),
            ),
        ],
      ]),
    ),
  );
  if (picked == null || !context.mounted) return;
  final label = switch (picked) {
    DraftTemplate t => t.label,
    Draft d => d.name,
    _ => '',
  };
  final title = await _askTitle(context, label);
  if (title == null || !context.mounted) return;
  String? made;
  await act(context, () async {
    made = switch (picked) {
      Draft d => await c.newDraftFrom(d, title, item: item),
      _ => await c.newDraft(picked as DraftTemplate, title, item: item),
    };
  });
  if (made != null && context.mounted) {
    await Navigator.of(context).push(DraftScreen.route(made!));
  }
}

Future<String?> _askTitle(BuildContext context, String label) {
  final field = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(label),
      content: TextField(
        controller: field,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
            labelText: 'Titel', hintText: 'Waar gaat het over?'),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuleren')),
        FilledButton(
            onPressed: () => Navigator.pop(context, field.text),
            child: const Text('Maken')),
      ],
    ),
  );
}

/// For the clerk: a new council template, from one of the app's own, opened
/// in the editor to make it the council's.
Future<void> _addTemplate(BuildContext context) async {
  final c = context.council;
  if (c.writing == null) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content:
            Text('Sjablonen maken werkt in de app op je tablet of telefoon.')));
    return;
  }
  final base = await showModalBottomSheet<DraftTemplate>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: ListView(shrinkWrap: true, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Heading(Text('Sjabloon toevoegen',
              style: Theme.of(context).textTheme.titleLarge)),
        ),
        for (final t in draftTemplates)
          ListTile(
            leading: Icon(draftIcon(t.kind), color: context.om.seal),
            title: Text(t.label),
            subtitle: Text(t.hint),
            onTap: () => Navigator.pop(context, t),
          ),
      ]),
    ),
  );
  if (base == null || !context.mounted) return;
  String? made;
  await act(context, () async {
    made = await c.addCouncilTemplate(base);
  });
  if (made != null && context.mounted) {
    await Navigator.of(context).push(DraftScreen.route(made!));
  }
}

/// One caucus document, open in the editor. The bar links it to an agenda
/// item and files it with the council.
class DraftScreen extends StatelessWidget {
  const DraftScreen({super.key, required this.draft});
  final String draft;

  static Route<void> route(String draft) => MaterialPageRoute(
      builder: (_) =>
          RememberOpened(doc: draft, child: DraftScreen(draft: draft)));

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final d = c.draft(draft);
    if (d == null) {
      return const Scaffold(
          body: Center(child: Text('Dit document bestaat niet meer.')));
    }
    final item = c.item(d.agendaItem);
    final template = d.parent != null && d.parent == c.templatesFolder;
    return Scaffold(
      appBar: AppBar(
        title: Text(d.name),
        actions: [
          if (!template) RemarksButton(about: d.subject, title: d.name),
          if (!d.filed && (!template || context.clerk))
            PopupMenuButton<String>(
              tooltip: 'Meer',
              onSelected: (v) async {
                switch (v) {
                  case 'link':
                    final picked = await pickAgendaItem(context);
                    if (picked != null && context.mounted) {
                      await act(context, () => c.linkDraft(d.subject, picked));
                    }
                  case 'unlink':
                    await act(context, () => c.linkDraft(d.subject, null));
                  case 'file':
                    if (await _confirmFile(context, d, item?.name ?? '') &&
                        context.mounted) {
                      await act(context, () => c.fileDraft(d.subject));
                    }
                  case 'delete':
                    if (await confirmDelete(
                            context,
                            template ? 'dit sjabloon' : 'dit document',
                            template
                                ? 'Raadsleden kunnen het dan niet meer kiezen. Documenten die ervan gemaakt zijn blijven bestaan.'
                                : '"${d.name}" is dan voor de hele fractie weg.') &&
                        context.mounted) {
                      final nav = Navigator.of(context);
                      await act(context, () => c.deleteDraft(d.subject));
                      if (nav.mounted) nav.pop();
                    }
                }
              },
              itemBuilder: (_) => [
                if (!template) ...[
                  PopupMenuItem(
                      value: 'link',
                      child: Text(item == null
                          ? 'Koppelen aan agendapunt'
                          : 'Ander agendapunt kiezen')),
                  if (item != null)
                    const PopupMenuItem(
                        value: 'unlink', child: Text('Loskoppelen')),
                  PopupMenuItem(
                      value: 'file',
                      enabled: item != null,
                      child: const Text('Indienen bij de raad')),
                ],
                const PopupMenuItem(
                    value: 'delete',
                    child: ListTile(
                        leading: Icon(Icons.delete_outline),
                        title: Text('Verwijderen'))),
              ],
            ),
        ],
      ),
      body: Column(children: [
        if (item != null || d.filed)
          Material(
            color: context.om.card,
            child: ListTile(
              dense: true,
              leading: Icon(d.filed ? Icons.how_to_vote_outlined : Icons.link,
                  color: context.om.muted),
              title: Text(
                  d.filed
                      ? 'Ingediend bij ${item?.name ?? 'de raad'}'
                      : 'Bij ${item!.name}',
                  maxLines: context.lines(1),
                  overflow: TextOverflow.ellipsis),
              trailing: item == null ? null : const Icon(Icons.chevron_right),
              onTap: item == null
                  ? null
                  : () => Navigator.of(context)
                      .push(AgendaItemScreen.route(item.subject)),
            ),
          ),
        Expanded(child: DocEditor(subject: d.subject, writing: c.writing)),
      ]),
    );
  }
}

Future<bool> _confirmFile(BuildContext context, Draft d, String item) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Indienen bij de raad?'),
        content: Text(
            '"${d.name}" komt bij de stukken van "$item". De hele raad kan het dan lezen, erop reageren en erover stemmen.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuleren')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Indienen')),
        ],
      ),
    ) ??
    false;

/// An agenda item of my upcoming meetings (and the last two weeks), picked
/// from a list grouped by meeting.
Future<String?> pickAgendaItem(BuildContext context) {
  final c = context.council;
  final since = DateTime.now().subtract(const Duration(days: 14));
  final meetings =
      c.myMeetings.where((m) => m.startsAt.isAfter(since)).toList();
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      builder: (context, scroll) => ListView(controller: scroll, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Heading(Text('Kies een agendapunt',
              style: Theme.of(context).textTheme.titleLarge)),
        ),
        if (meetings.isEmpty)
          const ListTile(title: Text('Geen vergaderingen in de komende tijd.')),
        for (final m in meetings) ...[
          ListTile(
            dense: true,
            title: Heading(Text(m.name,
                style: TextStyle(
                    color: context.om.muted, fontWeight: FontWeight.w700))),
          ),
          for (final i in c.agenda(m.subject))
            ListTile(
              leading: Text(i.number),
              title: Text(i.name),
              onTap: () => Navigator.pop(context, i.subject),
            ),
        ],
      ]),
    ),
  );
}
