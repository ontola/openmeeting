import 'package:atomic_sync/atomic_sync.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/council.dart';
import '../data/models.dart';
import '../data/ns.dart';
import 'agenda_item_screen.dart';
import 'common.dart';
import 'document_screen.dart';
import 'manage.dart';
import 'meeting_screen.dart';
import 'recording.dart';
import 'role.dart';
import 'theme.dart';

/// Themadossiers: what the council did on one subject, across meetings.

/// The dossiers as a list, with a way to make one for the clerk. Shows
/// nothing when there are none and I am not the clerk.
class DossierList extends StatelessWidget {
  const DossierList({super.key});

  @override
  Widget build(BuildContext context) {
    final dossiers = context.council.dossiers();
    if (dossiers.isEmpty && !context.clerk) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionTitle('Dossiers', icon: Icons.folder_special_outlined),
      Card(
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          for (final d in dossiers) DossierTile(dossier: d),
          if (context.clerk)
            _AddTile(
                icon: Icons.create_new_folder_outlined,
                label: 'Nieuw dossier',
                onTap: () => _newDossier(context)),
        ]),
      ),
    ]);
  }
}

class DossierTile extends StatelessWidget {
  const DossierTile({super.key, required this.dossier});
  final Dossier dossier;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final lines = c.timeline(dossier.subject);
    final subs = c.dossiers(parent: dossier.subject).length;
    final last = lines.firstOrNull?.when;
    return ListTile(
      leading:
          const SizedBox(width: 40, child: Icon(Icons.folder_special_outlined)),
      title: Text(dossier.name,
          style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text([
        if (lines.isNotEmpty || subs == 0)
          '${lines.length} ${lines.length == 1 ? 'onderdeel' : 'onderdelen'}',
        if (subs > 0) '$subs ${subs == 1 ? 'subthema' : "subthema's"}',
        if (last != null) 'laatste ${fmtDate(last)}',
      ].join(' · ')),
      trailing: const Icon(Icons.chevron_right),
      onTap: () =>
          Navigator.of(context).push(DossierScreen.route(dossier.subject)),
    );
  }
}

/// A dossier: its sub-themes and its timeline, newest first, with a search
/// inside it.
class DossierScreen extends StatefulWidget {
  const DossierScreen({super.key, required this.dossier});
  final String dossier;

  static Route<void> route(String dossier) =>
      MaterialPageRoute(builder: (_) => DossierScreen(dossier: dossier));

  @override
  State<DossierScreen> createState() => _DossierScreenState();
}

class _DossierScreenState extends State<DossierScreen> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final d = c.dossier(widget.dossier);
    if (d == null) {
      return const Scaffold(
          body: Center(child: Text('Dit dossier bestaat niet meer.')));
    }
    final clerk = context.clerk;
    final up = c.dossier(d.parent);
    final subs = c.dossiers(parent: d.subject);
    final query = _q.text.trim();
    final all = c.timeline(d.subject);
    final lines = query.isEmpty ? all : c.timeline(d.subject, query);
    final suggestions =
        clerk ? c.dossierSuggestions(d.subject) : const <Resource>[];
    return Scaffold(
      appBar: AppBar(title: Text(up?.name ?? 'Dossier'), actions: [
        if (clerk) _DossierMenu(dossier: d),
      ]),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          Readable(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Heading(Text(d.name,
                    style: Theme.of(context).textTheme.headlineSmall)),
                if (d.description.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(d.description,
                      style: const TextStyle(fontSize: 16, height: 1.45)),
                ],
                if (subs.isNotEmpty || (clerk && up == null)) ...[
                  const SectionTitle("Subthema's"),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(children: [
                      for (final s in subs) DossierTile(dossier: s),
                      if (clerk && up == null)
                        _AddTile(
                            icon: Icons.create_new_folder_outlined,
                            label: 'Nieuw subthema',
                            onTap: () =>
                                _newDossier(context, parent: d.subject)),
                    ]),
                  ),
                ],
                const SectionTitle('Tijdlijn', icon: Icons.timeline),
                if (all.length > 1) ...[
                  Named('Zoek in dit dossier',
                      child: TextField(
                        controller: _q,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search),
                          hintText: 'Zoek in dit dossier',
                          hintMaxLines: context.lines(1),
                          suffixIcon: _q.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Wissen',
                                  icon: const Icon(Icons.close),
                                  onPressed: () => setState(_q.clear)),
                        ),
                      )),
                  const SizedBox(height: 12),
                ],
                if (lines.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                          query.isNotEmpty
                              ? 'Niets gevonden in dit dossier.'
                              : 'Nog niets in de tijdlijn.',
                          style: TextStyle(color: om.muted)),
                    ),
                  ),
                for (final l in lines)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _Line(dossier: d.subject, line: l),
                  ),
                if (clerk)
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: _AddTile(
                        icon: Icons.event_note_outlined,
                        label: 'Gebeurtenis of link toevoegen',
                        onTap: () => _newEvent(context, d.subject)),
                  ),
                if (suggestions.isNotEmpty) ...[
                  const SectionTitle('Misschien ook in dit dossier',
                      icon: Icons.lightbulb_outline),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(children: [
                      for (final r in suggestions)
                        _Suggestion(dossier: d.subject, r: r),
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

/// One part of the timeline: its date, what it is, and for an agenda item
/// its decision, documents and recording.
class _Line extends StatelessWidget {
  const _Line({required this.dossier, required this.line});
  final String dossier;
  final DossierLine line;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final e = line.entry;
    final target = line.target;
    final item = c.item(target?.subject);
    final doc = c.doc(target?.subject);
    final meeting = c.meetingAbout(target?.subject);
    final name = target?.getString(Props.name) ?? e.name;
    final kind = item != null
        ? 'Agendapunt'
        : doc != null
            ? docKindLabel(doc.kind)
            : meeting != null
                ? 'Vergadering'
                : 'Gebeurtenis';
    final VoidCallback? open = item != null
        ? () => Navigator.of(context).push(AgendaItemScreen.route(item.subject))
        : doc != null
            ? () =>
                Navigator.of(context).push(DocumentScreen.route(doc.subject))
            : meeting != null
                ? () => Navigator.of(context)
                    .push(MeetingScreen.route(meeting.subject))
                : null;
    final secrecy = item != null
        ? c.secrecyOfItem(item)
        : doc != null
            ? c.secrecyOfDoc(doc)
            : Secrecy.openbaar;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ListTile(
          title:
              Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text([
              if (line.when != null) fmtDate(line.when!),
              if (target != null && meeting?.subject != target.subject)
                meeting?.name ?? kind
              else
                kind,
            ].join(' · ')),
            if (secrecy != Secrecy.openbaar)
              Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: SecrecyTag(secrecy)),
          ]),
          onTap: open,
          trailing: context.clerk
              ? IconButton(
                  tooltip: 'Uit dossier halen: $name',
                  icon: const Icon(Icons.close),
                  onPressed: () => _remove(context, name),
                )
              : open == null
                  ? null
                  : const Icon(Icons.chevron_right),
        ),
        if (target == null && e.description.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(e.description, style: const TextStyle(height: 1.4)),
          ),
        if (e.url.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => launchUrl(Uri.parse(e.url)),
                icon: const Icon(Icons.open_in_new),
                label: Text('Openen op ${Uri.parse(e.url).host}'),
              ),
            ),
          ),
        if (item != null) ...[
          if (item.decision.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.task_alt, size: 18, color: om.done),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(item.decision,
                        style: const TextStyle(fontWeight: FontWeight.w600))),
              ]),
            ),
          if (c.recordingOf(item) != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: WatchItemButton(item: item),
            ),
          for (final d in c.docs(item.subject)) ...[
            const Divider(),
            DocRow(doc: d),
          ],
        ],
      ]),
    );
  }

  Future<void> _remove(BuildContext context, String name) async {
    final c = context.council;
    // A link is easily put back; an event exists only here.
    if (line.target == null &&
        !await confirmDelete(context, 'deze gebeurtenis',
            '"$name" staat alleen in dit dossier.')) {
      return;
    }
    if (!context.mounted) return;
    await act(context, () => c.deleteTree(line.entry.subject));
  }
}

class _Suggestion extends StatelessWidget {
  const _Suggestion({required this.dossier, required this.r});
  final String dossier;
  final Resource r;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final m = c.meetingAbout(r.subject);
    final name = r.getString(Props.name) ?? '';
    return ListTile(
      title: Text(name,
          maxLines: context.lines(2), overflow: TextOverflow.ellipsis),
      subtitle: Text([
        if (m != null) '${fmtDate(m.startsAt)} · ${m.name}',
      ].join()),
      onTap: () => Navigator.of(context).push(r.isA(OmClass.agendaItem)
          ? AgendaItemScreen.route(r.subject)
          : DocumentScreen.route(r.subject)),
      trailing: IconButton(
        tooltip: 'Aan dossier toevoegen: $name',
        icon: const Icon(Icons.add_circle_outline),
        onPressed: () => act(context, () => c.addToDossier(dossier, r.subject)),
      ),
    );
  }
}

/// The dossiers [about] (a meeting, agenda item or document) is in, each a
/// link, and for the clerk a button to change that.
class DossierLinks extends StatelessWidget {
  const DossierLinks({super.key, required this.about});
  final String about;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final dossiers = c.dossiersOf(about);
    final edit = context.clerk && c.canBeInDossier(about);
    if (dossiers.isEmpty && !edit) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Wrap(spacing: 8, runSpacing: 4, children: [
        for (final d in dossiers)
          ActionChip(
            avatar: const Icon(Icons.folder_special_outlined, size: 18),
            label: Text('Dossier: ${d.name}'),
            onPressed: () =>
                Navigator.of(context).push(DossierScreen.route(d.subject)),
          ),
        if (edit)
          ActionChip(
            avatar: const Icon(Icons.create_new_folder_outlined, size: 18),
            label: const Text('In dossier zetten'),
            onPressed: () => showDossierPicker(context, about),
          ),
      ]),
    );
  }
}

/// Lets the clerk tick which dossiers [about] is in.
Future<void> showDossierPicker(BuildContext context, String about) {
  final c = context.council;
  return showDialog<void>(
    context: context,
    builder: (context) => ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final inside = {for (final d in c.dossiersOf(about)) d.subject};
        Widget box(Dossier d, {bool sub = false}) => CheckboxListTile(
              contentPadding: EdgeInsets.only(left: sub ? 24 : 0),
              title: Text(d.name),
              value: inside.contains(d.subject),
              onChanged: (on) => act(
                  context,
                  () => on ?? false
                      ? c.addToDossier(d.subject, about)
                      : c.removeFromDossier(d.subject, about)),
            );
        return AlertDialog(
          title: const Text('In dossier zetten'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                for (final d in c.dossiers()) ...[
                  box(d),
                  for (final s in c.dossiers(parent: d.subject))
                    box(s, sub: true),
                ],
                _AddTile(
                    icon: Icons.create_new_folder_outlined,
                    label: 'Nieuw dossier',
                    onTap: () => _newDossier(context, about: about)),
              ]),
            ),
          ),
          actions: [
            FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Klaar')),
          ],
        );
      },
    ),
  );
}

class _AddTile extends StatelessWidget {
  const _AddTile(
      {required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        leading: Icon(icon, color: context.om.seal),
        title: Text(label,
            style:
                TextStyle(color: context.om.seal, fontWeight: FontWeight.w700)),
        onTap: onTap,
      );
}

class _DossierMenu extends StatelessWidget {
  const _DossierMenu({required this.dossier});
  final Dossier dossier;

  @override
  Widget build(BuildContext context) => PopupMenuButton<void Function()>(
        tooltip: 'Dossier beheren',
        icon: const Icon(Icons.more_vert),
        onSelected: (run) => run(),
        itemBuilder: (_) => [
          PopupMenuItem(
            value: () => _editDossier(context, dossier),
            child: const ListTile(
                leading: Icon(Icons.edit_outlined), title: Text('Bewerken')),
          ),
          PopupMenuItem(
            value: () async {
              final c = context.council;
              final nav = Navigator.of(context);
              if (await confirmDelete(context, 'dit dossier',
                      "Subthema's en gebeurtenissen gaan ook weg. De vergaderingen, agendapunten en stukken zelf blijven.") &&
                  context.mounted) {
                await act(context, () async {
                  await c.deleteTree(dossier.subject);
                  nav.pop();
                });
              }
            },
            child: const ListTile(
                leading: Icon(Icons.delete_outline),
                title: Text('Verwijderen')),
          ),
        ],
      );
}

Future<void> _newDossier(BuildContext context,
    {String? parent, String? about}) {
  final c = context.council;
  return _dossierForm(
    context,
    title: parent == null ? 'Nieuw dossier' : 'Nieuw subthema',
    save: (name, description, terms) async {
      final d = await c.addDossier(
          name: name,
          description: description,
          searchTerms: terms,
          parent: parent);
      if (about != null) await c.addToDossier(d, about);
    },
  );
}

Future<void> _editDossier(BuildContext context, Dossier d) {
  final c = context.council;
  return _dossierForm(
    context,
    title: 'Dossier',
    existing: d,
    save: (name, description, terms) => c.updateDossier(d.subject,
        name: name, description: description, searchTerms: terms),
  );
}

Future<void> _dossierForm(BuildContext context,
    {required String title,
    Dossier? existing,
    required Future<void> Function(String, String, String) save}) async {
  final name = TextEditingController(text: existing?.name);
  final description = TextEditingController(text: existing?.description);
  final terms = TextEditingController(text: existing?.searchTerms);
  await _form(
    context,
    title: title,
    required: name,
    fields: (context, setState) => [
      TextField(
        controller: name,
        autofocus: existing == null,
        decoration: const InputDecoration(labelText: 'Naam'),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: description,
        minLines: 2,
        maxLines: 6,
        decoration: const InputDecoration(labelText: 'Waar gaat het over?'),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: terms,
        decoration: const InputDecoration(
            labelText: 'Zoekwoorden voor suggesties',
            hintText: 'zonnepark OR warmtenet',
            helperText: 'Leeg: de naam van het dossier',
            helperMaxLines: 2),
      ),
    ],
    save: () => save(name.text, description.text, terms.text),
  );
}

Future<void> _newEvent(BuildContext context, String dossier) async {
  final c = context.council;
  final name = TextEditingController();
  final url = TextEditingController();
  final description = TextEditingController();
  final now = DateTime.now();
  var date = DateTime(now.year, now.month, now.day);
  await _form(
    context,
    title: 'Gebeurtenis of link',
    required: name,
    fields: (context, setState) => [
      TextField(
        controller: name,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Titel'),
      ),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          icon: const Icon(Icons.event_outlined),
          label: Text('Datum: ${fmtDate(date)}'),
          onPressed: () async {
            final picked = await showDatePicker(
                context: context,
                initialDate: date,
                firstDate: DateTime(1990),
                lastDate: DateTime(now.year + 10));
            if (picked != null) setState(() => date = picked);
          },
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: url,
        keyboardType: TextInputType.url,
        decoration: const InputDecoration(
            labelText: 'Webadres (mag leeg)', hintText: 'https://'),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: description,
        minLines: 2,
        maxLines: 6,
        decoration: const InputDecoration(labelText: 'Toelichting'),
      ),
    ],
    save: () => c.addDossierEvent(dossier,
        name: name.text,
        date: date,
        url: url.text,
        description: description.text),
  );
}

/// A dialog with [fields] that stays open, with the reason, when [save]
/// fails. Bewaren works once [required] is filled in.
Future<void> _form(
  BuildContext context, {
  required String title,
  required TextEditingController required,
  required List<Widget> Function(BuildContext, StateSetter) fields,
  required Future<void> Function() save,
}) {
  String? error;
  return showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ...fields(context, setState),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(error!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                  ),
                ),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Annuleren')),
          ListenableBuilder(
            listenable: required,
            builder: (context, _) => FilledButton(
              onPressed: required.text.trim().isEmpty
                  ? null
                  : () async {
                      try {
                        await save();
                        if (context.mounted) Navigator.pop(context);
                      } catch (e) {
                        if (!context.mounted) return;
                        setState(() => error = e is ArgumentError
                            ? '${e.message}'
                            : 'Bewaren lukte niet: $e');
                      }
                    },
              child: const Text('Bewaren'),
            ),
          ),
        ],
      ),
    ),
  );
}
