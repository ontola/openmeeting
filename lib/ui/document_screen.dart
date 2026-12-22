import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/council.dart';
import '../data/models.dart';
import '../data/office_view.dart';
import '../data/ori.dart';
import 'agenda_item_screen.dart';
import 'app.dart';
import 'common.dart';
import 'dossiers.dart';
import 'follow_ups.dart';
import 'drafts_screen.dart';
import 'manage.dart';
import 'meldingen_screen.dart';
import 'meeting_screen.dart';
import 'office_screen.dart';
import 'pdf_screen.dart';
import 'remarks.dart';
import 'role.dart';
import 'secrecy_register.dart';
import 'saved_docs.dart';
import 'side_bar.dart';
import 'theme.dart';

/// A document. With a PDF it opens in the reader, its votes and comments in
/// a panel beside it; otherwise its text, file, vote and comments in one
/// page.
class DocumentScreen extends StatelessWidget {
  const DocumentScreen(
      {super.key, required this.doc, this.focus, this.page = 1});
  final String doc;

  /// A comment to mark in the panel beside the PDF.
  final String? focus;

  /// The page a PDF opens at.
  final int page;

  static Route<void> route(String doc, {String? focus, int page = 1}) =>
      MaterialPageRoute(
          builder: (_) => RememberOpened(
              doc: doc,
              child: DocumentScreen(doc: doc, focus: focus, page: page)));

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final d = c.doc(doc);
    // A motion or amendment the caucus wrote together: it opens in the editor.
    if (c.draft(doc) != null) return DraftScreen(draft: doc);
    if (d == null) {
      return const Scaffold(
          body: Center(child: Text('Dit stuk bestaat niet meer.')));
    }
    final actions = [
      if (context.clerk && !c.isConcept(d.subject))
        IconButton(
          key: const ValueKey('attenderen'),
          tooltip: 'Attendering sturen',
          icon: const Icon(Icons.campaign_outlined),
          onPressed: () => showAttenderen(context,
              about: d.subject, title: 'Nieuw stuk: ${d.name}'),
        ),
      if (context.clerk && !c.inSecretMeeting(d.subject))
        SecrecyMenu(
            current: d.secrecy,
            onPick: (s) async {
              await c.setDocSecrecy(d.subject, s);
              if (s == Secrecy.geheim && context.mounted) {
                await showSecrecyEditor(context, d.subject);
              }
            }),
      if (context.clerk)
        IconButton(
          tooltip: 'Stuk verwijderen',
          icon: const Icon(Icons.delete_outline),
          onPressed: () async {
            if (await confirmDelete(context, 'dit stuk',
                    'Stemmingen, opmerkingen en annotaties erop gaan ook weg.') &&
                context.mounted) {
              final nav = Navigator.of(context);
              await c.deleteTree(d.subject);
              // Also out of the details sheet, when it was deleted from there.
              nav.popUntil((r) => r is! PopupRoute);
              nav.pop();
            }
          },
        ),
    ];
    final source = pdfSourceOf(context, d);
    if (source != null) {
      return PdfScreen(
        doc: d.subject,
        source: source,
        focus: focus,
        page: page,
        panelBadge: c.votes(d.subject).any((v) => v.isOpen),
        // The clerk's actions go with the details, so a phone's bar keeps
        // room for the title.
        panel: (context, scroll) =>
            _DocDetails(doc: d.subject, scroll: scroll, manage: actions),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(docKindLabel(d.kind)), actions: [
        RemarksButton(about: d.subject, title: d.name),
        ...actions,
      ]),
      body: _DocDetails(doc: d.subject, withText: true),
    );
  }
}

/// What a document is about: where it is, its title, its file or text, the
/// votes and the comments. Beside the PDF ([withText] false) the text is
/// folded away.
class _DocDetails extends StatelessWidget {
  const _DocDetails(
      {required this.doc,
      this.scroll,
      this.withText = false,
      this.manage = const []});
  final String doc;
  final ScrollController? scroll;
  final bool withText;

  /// Openbaarheid and deleting, when they are not in the app bar.
  final List<Widget> manage;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final d = c.doc(doc);
    if (d == null) return const SizedBox.shrink();
    final item = c.item(d.agendaItem);
    final secrecy = c.secrecyOfDoc(d);
    final text = Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: om.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: om.line),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 12,
              offset: const Offset(0, 4))
        ],
      ),
      child: _DocText(doc: d),
    );
    // Beside the PDF (no sheet, no text) the comments follow below, so the
    // details take only the room they need.
    final beside = scroll == null && !withText;
    return ListView(
        controller: scroll,
        shrinkWrap: beside,
        padding: EdgeInsets.fromLTRB(20, 8, 20,
            beside ? 16 : 40 + MediaQuery.viewPaddingOf(context).bottom),
        children: [
          Readable(
            width: 720,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (secrecy != Secrecy.openbaar || d.heldBack) ...[
                    Wrap(spacing: 6, runSpacing: 4, children: [
                      if (d.heldBack)
                        Tag('Concept',
                            icon: Icons.edit_note, color: om.mineInk),
                      if (secrecy != Secrecy.openbaar) SecrecyTag(secrecy),
                    ]),
                    const SizedBox(height: 8),
                  ],
                  if (c.placesOf(d) case final places when places.length > 1)
                    for (final (p, m) in places)
                      _Where(item: c.item(p), meeting: m)
                  else
                    _Where(item: item, meeting: c.meetingOfDoc(d)),
                  Heading(Text(d.name,
                      style: withText
                          ? Theme.of(context).textTheme.headlineSmall
                          : Theme.of(context).textTheme.titleLarge)),
                  const SizedBox(height: 6),
                  Text(
                      [
                        docKindLabel(d.kind),
                        if (d.pages > 0) '${d.pages} pagina\'s',
                      ].join(' · '),
                      style: TextStyle(color: om.muted)),
                  DossierLinks(about: d.subject),
                  if (d.file != null && withText) ...[
                    const SizedBox(height: 16),
                    FileCard(doc: d),
                  ],
                  const SizedBox(height: 16),
                  SaveDocChips(doc: d.subject),
                  const SizedBox(height: 12),
                  // A file of its own says it all, unless words came with it.
                  if (withText && (d.file == null || d.description.isNotEmpty))
                    text
                  else if (!withText && d.description.isNotEmpty ||
                      Ori.idOf(d).startsWith('document:'))
                    Theme(
                      data: Theme.of(context)
                          .copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        // Room inside the rounded hover.
                        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                        title: Semantics(
                          button: true,
                          child: const Text('Tekst van het stuk',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                        ),
                        children: [text],
                      ),
                    ),
                  if (d.url.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: () => launchUrl(Uri.parse(d.url)),
                        icon: const Icon(Icons.open_in_new),
                        label: const Text('Origineel openen'),
                      ),
                    ),
                  ],
                  _Votes(doc: d.subject),
                  MotionSection(doc: d),
                  if (manage.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    Divider(color: om.line),
                    Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: manage),
                  ],
                ]),
          ),
        ]);
  }
}

/// An uploaded file that is not a PDF: its name, type and size, a preview
/// for an image, and a button to save it on this device.
class FileCard extends StatelessWidget {
  const FileCard({super.key, required this.doc});
  final Doc doc;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final file = doc.file!;
    final info = c.fileOf(doc);
    final waiting = Text('Het bestand komt nog binnen van je andere apparaat…',
        style: TextStyle(color: om.muted));
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (info?.isImage ?? false)
          FileBytes(
            file: file,
            waiting: const SizedBox.shrink(),
            builder: (context, bytes) => ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: Image.memory(bytes,
                  fit: BoxFit.contain,
                  errorBuilder: (c, e, s) => const SizedBox.shrink()),
            ),
          ),
        ListTile(
          leading: Icon(fileIcon(info?.mimetype ?? ''), color: om.seal),
          title: Text(info?.filename ?? 'Bestand',
              maxLines: context.lines(2), overflow: TextOverflow.ellipsis),
          subtitle: info == null
              ? waiting
              : Text([
                  fileKindLabel(info.mimetype, info.filename),
                  if (info.size > 0) fmtSize(info.size),
                ].join(' · ')),
          trailing: !c.mayDownload
              ? null
              : FileBytes(
                  file: file,
                  waiting: const SizedBox.shrink(),
                  builder: (context, bytes) => TextButton.icon(
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('Opslaan'),
                    onPressed: () => act(
                        context,
                        () => FilePicker.saveFile(
                            dialogTitle: 'Bestand opslaan',
                            fileName: info?.filename ?? 'bestand',
                            bytes: bytes)),
                  ),
                ),
        ),
        if (info != null && isReadable(info.mimetype))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: FilledButton.icon(
              icon: const Icon(Icons.chrome_reader_mode_outlined, size: 18),
              label: const Text('Lezen'),
              onPressed: () => Navigator.of(context)
                  .push(OfficeScreen.route(doc.name, file, info.mimetype)),
            ),
          ),
      ]),
    );
  }
}

/// Where a document is: its meeting and agenda item, each a link, so a
/// document found in search leads to the meeting.
class _Where extends StatelessWidget {
  const _Where({required this.item, required this.meeting});
  final AgendaItem? item;
  final Meeting? meeting;

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    final i = item;
    final m = meeting;
    if (i == null && m == null) return const SizedBox.shrink();
    final link =
        TextStyle(color: om.muted, fontSize: 14, fontWeight: FontWeight.w600);
    Widget crumb(String text, VoidCallback onTap) => Semantics(
          button: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Align(
                alignment: Alignment.centerLeft,
                widthFactor: 1,
                heightFactor: 1,
                child: Text(text,
                    maxLines: context.lines(1),
                    overflow: TextOverflow.ellipsis,
                    style: link),
              ),
            ),
          ),
        );
    // The agenda item goes below the meeting when they do not fit.
    return Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (m != null)
        crumb('${m.name}, ${fmtShortDay(m.startsAt)}',
            () => Navigator.of(context).push(MeetingScreen.route(m.subject))),
      if (m != null && i != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Icon(Icons.chevron_right, size: 16, color: om.muted),
        ),
      if (i != null)
        crumb(
            '${i.number}. ${i.name}',
            () =>
                Navigator.of(context).push(AgendaItemScreen.route(i.subject))),
    ]);
  }
}

/// The votes on a document: the open one with my ballot, the closed ones with
/// their result. In the demo the clerk's buttons open and close a vote.
class _Votes extends StatelessWidget {
  const _Votes({required this.doc});
  final String doc;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final votes = c.votes(doc);
    final demo = context.clerk && !c.isConcept(doc);
    final open = votes.where((v) => v.isOpen).firstOrNull;
    if (votes.isEmpty && !demo) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionTitle('Stemming',
          trailing: demo && open == null
              ? MenuAnchor(
                  menuChildren: [
                    MenuItemButton(
                      leadingIcon: const Icon(Icons.how_to_vote_outlined),
                      onPressed: () => act(context, () => c.openVote(doc)),
                      child: const Text('Stemming openen'),
                    ),
                    MenuItemButton(
                      leadingIcon: const Icon(Icons.edit_note),
                      onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                              fullscreenDialog: true,
                              builder: (_) => ManualVoteScreen(doc: doc))),
                      child: const Text('Uitslag achteraf invoeren'),
                    ),
                  ],
                  builder: (context, menu, _) => TextButton.icon(
                      onPressed: () => menu.isOpen ? menu.close() : menu.open(),
                      icon: const Icon(Icons.gavel, size: 18),
                      label: const Text('Griffie')),
                )
              : null),
      if (votes.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text('Nog geen stemming over dit stuk.',
              style: TextStyle(color: context.om.muted)),
        ),
      for (final v in votes.reversed) ...[
        v.isOpen ? _BallotCard(vote: v) : VoteResultCard(vote: v),
        const SizedBox(height: 8),
      ],
    ]);
  }
}

/// An open vote: three buttons, mine highlighted; my ballot can change until
/// the vote closes.
class _BallotCard extends StatelessWidget {
  const _BallotCard({required this.vote});
  final Vote vote;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final mine = c.myBallot(vote.subject)?.choice;
    final count = c.ballots(vote.subject).length;
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: om.live, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(Icons.how_to_vote, color: om.live),
            const SizedBox(width: 8),
            Expanded(
                // Said when it opens while you read (WCAG 4.1.3).
                child: Semantics(
                    container: true,
                    liveRegion: true,
                    header: true,
                    child: Text('De stemming is open',
                        style: TextStyle(
                            fontWeight: FontWeight.w800, color: om.live)))),
            Text('$count ${count == 1 ? 'stem' : 'stemmen'}',
                style: TextStyle(color: om.muted)),
          ]),
          const SizedBox(height: 12),
          _BallotButtons(
              mine: mine,
              onPick: (ch) =>
                  act(context, () => c.castBallot(vote.subject, ch))),
          if (mine != null) ...[
            const SizedBox(height: 8),
            Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                  'Je stemde ${mine.name}. Je stem is ondertekend. Je kunt hem wijzigen tot de stemming sluit.',
                  style: TextStyle(color: om.muted, fontSize: 13)),
            ),
          ],
          if (context.clerk) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(spacing: 4, children: [
                TextButton(
                  onPressed: () =>
                      act(context, () => c.cancelVote(vote.subject)),
                  child: const Text('Annuleren'),
                ),
                TextButton(
                  onPressed: () =>
                      act(context, () => c.restartVote(vote.subject)),
                  child: const Text('Opnieuw'),
                ),
                FilledButton.tonal(
                  onPressed: () =>
                      act(context, () => c.closeVote(vote.subject)),
                  child: const Text('Sluiten (griffie)'),
                ),
              ]),
            ),
          ],
        ]),
      ),
    );
  }
}

/// Voor, tegen, onthouden: side by side, or below each other when the words
/// would have to shrink to fit (large text, a narrow window).
class _BallotButtons extends StatelessWidget {
  const _BallotButtons({required this.mine, required this.onPick});
  final Choice? mine;
  final ValueChanged<Choice> onPick;

  Widget _button(BuildContext context, Choice ch) {
    final on = mine == ch;
    final label = Text(choiceLabel(ch));
    return Semantics(
      container: true,
      inMutuallyExclusiveGroup: true,
      selected: on,
      child: on
          // A tick too, so my vote does not show by colour alone.
          ? FilledButton.icon(
              style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  backgroundColor: _choiceColor(context, ch)),
              onPressed: () {},
              icon: const Icon(Icons.check, size: 18),
              label: label)
          : OutlinedButton(
              style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8)),
              onPressed: () => onPick(ch),
              child: label),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        if (box.maxWidth < 340 * context.textScale) {
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final ch in Choice.values)
                  Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: _button(context, ch)),
              ]);
        }
        return Row(children: [
          for (final (n, ch) in Choice.values.indexed) ...[
            if (n > 0) const SizedBox(width: 8),
            Expanded(child: _button(context, ch)),
          ],
        ]);
      });
}

Color _choiceColor(BuildContext context, Choice c) => switch (c) {
      Choice.voor => context.om.done,
      Choice.tegen => context.om.live,
      Choice.onthouden => context.om.muted,
    };

/// The outcome of a closed vote, per choice and per party.
class VoteResultCard extends StatelessWidget {
  const VoteResultCard({super.key, required this.vote});
  final Vote vote;
  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final t = c.tally(vote.subject);
    final total = t.values.fold(0, (a, b) => a + b);
    final byParty = <String, Map<Choice, int>>{};
    for (final b in c.ballots(vote.subject)) {
      final p = c.member(b.voter)?.party ?? '';
      final ch = b.choice;
      if (ch == null) continue;
      (byParty[p] ??= {})[ch] = (byParty[p]![ch] ?? 0) + 1;
    }
    final mine = c.myBallot(vote.subject)?.choice;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (vote.result.isNotEmpty)
            Text(vote.result,
                style: TextStyle(
                    color: vote.isCancelled
                        ? om.muted
                        : switch (vote.outcome) {
                            VoteOutcome.aangenomen => om.done,
                            VoteOutcome.staken => om.warn,
                            _ => vote.result.startsWith('Aangenomen')
                                ? om.done
                                : om.live,
                          },
                    fontWeight: FontWeight.w700,
                    decoration:
                        vote.isCancelled ? TextDecoration.lineThrough : null)),
          if (c.doc(vote.about) case final d? when c.placesOf(d).length > 1)
            if (c.meetingAbout(vote.subject) case final m?)
              Text('${m.name}, ${fmtShortDay(m.startsAt)}',
                  style: TextStyle(color: om.muted, fontSize: 13)),
          if (vote.isCancelled)
            Text(
                'Geannuleerd ${fmtDay(vote.cancelledAt!)} ${fmtTime(vote.cancelledAt!)}',
                style: TextStyle(color: om.muted, fontSize: 13))
          else if (vote.closedAt != null)
            Text(
                '${vote.isManual ? 'Achteraf ingevoerd' : 'Gesloten'} ${fmtDay(vote.closedAt!)} ${fmtTime(vote.closedAt!)}',
                style: TextStyle(color: om.muted, fontSize: 13)),
          const SizedBox(height: 10),
          if (total > 0)
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Row(children: [
                if (t[Choice.voor]! > 0)
                  Expanded(
                      flex: t[Choice.voor]!,
                      child: Container(height: 10, color: om.done)),
                if (t[Choice.tegen]! > 0)
                  Expanded(
                      flex: t[Choice.tegen]!,
                      child: Container(height: 10, color: om.live)),
                if (t[Choice.onthouden]! > 0)
                  Expanded(
                      flex: t[Choice.onthouden]!,
                      child: Container(height: 10, color: om.edge)),
              ]),
            ),
          const SizedBox(height: 10),
          for (final e in byParty.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              // The counts go below the party when they do not fit beside it.
              child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  children: [
                    Text(e.key.isEmpty ? 'Overig' : e.key,
                        style: TextStyle(color: om.muted)),
                    Text([
                      if ((e.value[Choice.voor] ?? 0) > 0)
                        '${e.value[Choice.voor]} voor',
                      if ((e.value[Choice.tegen] ?? 0) > 0)
                        '${e.value[Choice.tegen]} tegen',
                      if ((e.value[Choice.onthouden] ?? 0) > 0)
                        '${e.value[Choice.onthouden]} onthouden',
                    ].join(', ')),
                  ]),
            ),
          if (mine != null) ...[
            const SizedBox(height: 8),
            Text('Jij stemde ${mine.name}',
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
          Align(
            alignment: Alignment.centerRight,
            child: RemarksButton(
                about: vote.subject, title: titleOf(context, vote.subject)),
          ),
        ]),
      ),
    );
  }
}

/// The text of a document. A document loaded from openbesluitvorming.nl comes
/// without it; it is fetched the first time it is opened, and kept.
class _DocText extends StatefulWidget {
  const _DocText({required this.doc});
  final Doc doc;
  @override
  State<_DocText> createState() => _DocTextState();
}

class _DocTextState extends State<_DocText> {
  bool _loading = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final load = AppConfig.of(context).loadText;
    final id = Ori.idOf(widget.doc);
    if (!_loading &&
        _error == null &&
        widget.doc.description.isEmpty &&
        load != null &&
        context.council.lacksText(widget.doc)) {
      _loading = true;
      final c = context.council;
      load(id).then((text) async {
        await c.setImportedText(widget.doc.subject, text);
      }).catchError((Object e) {
        if (mounted) {
          setState(() =>
              _error = 'De tekst ophalen lukte niet. Open het origineel.');
        }
      }).whenComplete(() {
        if (mounted) setState(() => _loading = false);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = context.council.doc(widget.doc.subject)?.description ?? '';
    if (text.isNotEmpty) return _SimpleMarkdown(text);
    if (_loading) {
      return const Row(children: [
        SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2)),
        SizedBox(width: 12),
        Text('Tekst ophalen…'),
      ]);
    }
    return Text(_error ?? 'Geen tekst beschikbaar.',
        style: TextStyle(color: context.om.muted));
  }
}

/// Paragraphs, headings, **bold** lines and numbered lines; enough for
/// summaries.
class _SimpleMarkdown extends StatelessWidget {
  const _SimpleMarkdown(this.text);
  final String text;
  @override
  Widget build(BuildContext context) {
    final blocks = text.trim().split(RegExp(r'\n\s*\n'));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final b in blocks)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: (b.startsWith('**') && b.trim().endsWith('**')) ||
                  b.startsWith('#')
              ? Heading(Text(
                  b.replaceAll('**', '').replaceFirst(RegExp(r'^#+\s*'), ''),
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 16)))
              : Text(b.replaceAll('**', ''),
                  style: const TextStyle(fontSize: 16, height: 1.55)),
        ),
    ]);
  }
}

/// The clerk enters a vote held without the app: per fractie, and per member
/// where a fractie split. Afwezig gives no ballot.
class ManualVoteScreen extends StatefulWidget {
  const ManualVoteScreen({super.key, required this.doc});
  final String doc;
  @override
  State<ManualVoteScreen> createState() => _ManualVoteScreenState();
}

class _ManualVoteScreenState extends State<ManualVoteScreen> {
  /// Per member subject; null is afwezig.
  final Map<String, Choice?> _choice = {};
  final Set<String> _split = {};
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final parties = c.membersByParty;
    final t = {for (final ch in Choice.values) ch: 0};
    for (final ch in _choice.values) {
      if (ch != null) t[ch] = t[ch]! + 1;
    }
    final (_, preview) = Council.outcome(t);
    return Scaffold(
      appBar: AppBar(title: const Text('Uitslag'), actions: [
        TextButton(
          onPressed: _saving || _choice.values.every((x) => x == null)
              ? null
              : () async {
                  setState(() => _saving = true);
                  await act(
                      context,
                      () => c.recordVote(widget.doc, {
                            for (final e in _choice.entries)
                              if (e.value != null) e.key: e.value!,
                          }));
                  if (context.mounted) Navigator.of(context).pop();
                },
          child: const Text('Opslaan'),
        ),
      ]),
      body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: [
            Readable(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(c.doc(widget.doc)?.name ?? '',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    Text(
                        'Voor een stemming bij handopsteking of op het stemsysteem in de zaal. Kies per fractie; splitst een fractie, zet dan per raadslid.',
                        style: TextStyle(color: om.muted)),
                    const SizedBox(height: 12),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Semantics(
                          container: true,
                          liveRegion: true,
                          child: Text(preview,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ),
                    ),
                    for (final e in parties.entries) ...[
                      SectionTitle('${e.key} (${e.value.length})',
                          trailing: TextButton(
                            onPressed: () => setState(() =>
                                _split.contains(e.key)
                                    ? _split.remove(e.key)
                                    : _split.add(e.key)),
                            child: Text(_split.contains(e.key)
                                ? 'Per fractie'
                                : 'Per raadslid'),
                          )),
                      if (!_split.contains(e.key))
                        _ChoicePicker(
                          name: e.key,
                          value: _same(e.value),
                          onPick: (ch) => setState(() {
                            for (final m in e.value) {
                              _choice[m.subject] = ch;
                            }
                          }),
                        )
                      else
                        for (final m in e.value)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            // The choices below the name on a phone.
                            child: Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 12,
                                children: [
                                  Text(m.name),
                                  _ChoicePicker(
                                    name: m.name,
                                    value: _choice[m.subject],
                                    onPick: (ch) =>
                                        setState(() => _choice[m.subject] = ch),
                                  ),
                                ]),
                          ),
                    ],
                  ]),
            ),
          ]),
    );
  }

  Choice? _same(List<Member> members) {
    final set = {for (final m in members) _choice[m.subject]};
    return set.length == 1 ? set.first : null;
  }
}

class _ChoicePicker extends StatelessWidget {
  const _ChoicePicker(
      {required this.name, required this.value, required this.onPick});

  /// Whose vote it is, for screen readers.
  final String name;
  final Choice? value;
  final void Function(Choice?) onPick;
  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        explicitChildNodes: true,
        label: 'Stem van $name',
        child: PickOne<Choice?>(
          options: [
            for (final ch in Choice.values) (ch, choiceLabel(ch), null),
            (null, 'Afwezig', null),
          ],
          selected: value,
          onPick: onPick,
        ),
      );
}
