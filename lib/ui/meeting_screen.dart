import 'package:flutter/material.dart';

import '../data/council.dart';
import '../data/models.dart';
import '../data/ns.dart';
import 'agenda_item_screen.dart';
import 'broadcast.dart';
import 'calendar_item.dart';
import 'common.dart';
import 'decisions_screen.dart';
import 'doc_thumb.dart';
import 'dossiers.dart';
import 'manage.dart';
import 'meldingen_screen.dart';
import 'publish.dart';
import 'participants.dart';
import 'recording.dart';
import 'remarks.dart';
import 'role.dart';
import 'theme.dart';
import 'call/call.dart';

/// A meeting: its header, and the agenda as a numbered list. On a tablet the
/// chosen item opens beside it.
class MeetingScreen extends StatefulWidget {
  const MeetingScreen({super.key, required this.meeting});
  final String meeting;

  static Route<void> route(String meeting) =>
      MaterialPageRoute(builder: (_) => MeetingScreen(meeting: meeting));

  @override
  State<MeetingScreen> createState() => _MeetingScreenState();
}

class _MeetingScreenState extends State<MeetingScreen> {
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final m = c.meeting(widget.meeting);
    if (m == null) {
      return const Scaffold(
          body: Center(child: Text('Deze vergadering bestaat niet meer.')));
    }
    final event = m.kind != CalendarKind.vergadering;
    final wide = !event && MediaQuery.sizeOf(context).width >= 900;
    final items = c.agenda(m.subject);
    final selected = _selected ??
        (wide
            ? (items.where((i) => c.docs(i.subject).isNotEmpty).firstOrNull ??
                    items.where((i) => i.kind != ItemKind.kop).firstOrNull)
                ?.subject
            : null);

    final list = _AgendaList(
      meeting: m,
      items: items,
      // The clerk manages the agenda: a menu on every item, and adding items.
      editing: context.clerk,
      selected: wide ? selected : null,
      onOpen: (i) {
        if (wide) {
          setState(() => _selected = i.subject);
        } else {
          Navigator.of(context).push(AgendaItemScreen.route(i.subject));
        }
      },
    );

    return Scaffold(
      appBar: AppBar(title: Text(m.name), actions: [
        if (CallScope.available(context) && c.callable(m))
          TextButton.icon(
            key: const ValueKey('join-call'),
            onPressed: () => CallScope.start(context, m.subject),
            icon: const Icon(Icons.videocam_outlined),
            label: const Text('Deelnemen'),
          ),
        if (context.clerk && c.callable(m))
          IconButton(
            key: const ValueKey('broadcast'),
            tooltip: 'Uitzending',
            icon: Icon(c.liveBroadcast(m.subject) != null
                ? Icons.live_tv
                : Icons.live_tv_outlined),
            onPressed: () =>
                Navigator.of(context).push(BroadcastScreen.route(m.subject)),
          ),
        RemarksButton(about: m.subject, title: m.name),
        if (context.clerk && !c.isConcept(m.subject))
          IconButton(
            key: const ValueKey('attenderen'),
            tooltip: 'Attendering sturen',
            icon: const Icon(Icons.campaign_outlined),
            onPressed: () =>
                showAttenderen(context, about: m.subject, title: m.name),
          ),
        if (context.clerk) MeetingMenu(meeting: m),
      ]),
      body: wide
          ? Row(children: [
              SizedBox(width: 440, child: list),
              VerticalDivider(width: 1, color: context.om.line),
              Expanded(
                child: selected == null
                    ? const SizedBox.shrink()
                    : AgendaItemPane(key: ValueKey(selected), item: selected),
              ),
            ])
          : event
              ? Readable(child: list)
              : list,
    );
  }
}

class _AgendaList extends StatelessWidget {
  const _AgendaList(
      {required this.meeting,
      required this.items,
      required this.onOpen,
      this.editing = false,
      this.selected});
  final Meeting meeting;
  final bool editing;
  final List<AgendaItem> items;
  final String? selected;
  final void Function(AgendaItem) onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final g = c.gremium(meeting.gremium);
    // Not on the agenda, or not yet.
    final loose = c.docs(meeting.subject, withHeld: context.clerk);
    // Each main item with its sub-items.
    final groups = <List<AgendaItem>>[];
    for (final i in items) {
      i.parent == meeting.subject || groups.isEmpty
          ? groups.add([i])
          : groups.last.add(i);
    }
    Widget row(AgendaItem i, {int? drag}) => AgendaRow(
          item: i,
          menu: editing ? ItemMenu(item: i, meeting: meeting.subject) : null,
          drag: drag,
          selected: selected == i.subject,
          // The clerk opens a heading too, to add documents to it.
          onTap: !editing &&
                  i.kind == ItemKind.kop &&
                  c.docs(i.subject).isEmpty &&
                  i.description.isEmpty
              ? null
              : () => onOpen(i),
        );
    return ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          // The top bar has one line for the name, too little for large text.
          if (context.largeText) ...[
            Heading(Text(meeting.name,
                style: Theme.of(context).textTheme.titleLarge)),
            const SizedBox(height: 8),
          ],
          // Wraps, so large text (200%) never runs off the screen.
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                            color: gremiumColor(g), shape: BoxShape.circle)),
                    Text(g?.name ?? '',
                        style: TextStyle(
                            fontWeight: FontWeight.w700, color: om.muted)),
                    if (meeting.kind != CalendarKind.vergadering)
                      Tag(calendarKindLabel(meeting.kind),
                          icon: Icons.event_outlined, color: om.ink),
                    if (g?.kind == GremiumKind.fractie)
                      Tag('Besloten',
                          icon: Icons.lock_outline,
                          color: om.caucusInk,
                          background: om.caucus),
                    if (g != null && !g.secret) SecrecyTag(meeting.secrecy),
                    if (g != null && g.secret)
                      Tag('Geheim',
                          icon: Icons.visibility_off_outlined, color: om.ink),
                  ]),
            ),
            const SizedBox(width: 8),
            if (c.isConcept(meeting.subject))
              Tag('Concept', icon: Icons.edit_note, color: om.mineInk)
            else
              switch (meeting.state) {
                MeetingState.ended => Tag('Afgelopen', color: om.muted),
                MeetingState.cancelled => Tag('Geannuleerd', color: om.live),
                MeetingState.planned => Tag('Gepland', color: om.seal),
              },
          ]),
          const SizedBox(height: 8),
          Text(
              '${capitalize(fmtDay(meeting.startsAt))}, ${fmtTime(meeting.startsAt)}'
              '${meeting.endsAt == null ? '' : ' tot ${fmtTime(meeting.endsAt!)}'}',
              style: Theme.of(context).textTheme.titleMedium),
          if (meeting.location.isNotEmpty)
            Text(meeting.location, style: TextStyle(color: om.muted)),
          ParticipantsButton(meeting: meeting),
          if (meeting.description.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(meeting.description, style: const TextStyle(height: 1.45)),
          ],
          CalendarActions(meeting: meeting),
          DossierLinks(about: meeting.subject),
          if (g != null && g.secret)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(children: [
                Expanded(
                  child: Text(
                      'Alleen de ${g.members.length} leden van ${g.name} zien deze vergadering.',
                      style: TextStyle(color: om.muted, fontSize: 13)),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context)
                      .push(GremiumEditor.route(g.subject)),
                  child: const Text('Leden'),
                ),
              ]),
            ),
          if (editing && c.isConcept(meeting.subject)) ...[
            const SizedBox(height: 12),
            ConceptCard(meeting: meeting),
          ],
          if (meeting.state == MeetingState.ended ||
              items.any((i) => i.decision.isNotEmpty)) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.task_alt, size: 18),
                label: const Text('Besluitenlijst'),
                onPressed: () => Navigator.of(context)
                    .push(DecisionsScreen.route(meeting.subject)),
              ),
            ),
          ],
          for (final r in c.recordings(meeting.subject)) ...[
            const SizedBox(height: 12),
            RecordingCard(recording: r),
          ],
          if (meeting.kind == CalendarKind.vergadering || items.isNotEmpty) ...[
            const SectionTitle('Agenda'),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(children: [
                if (editing)
                  // The clerk drags an item to its place; its sub-items go
                  // along. The menu has up and down for who cannot drag.
                  ReorderableListView(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    buildDefaultDragHandles: false,
                    onReorderItem: (from, to) => act(
                        context,
                        () =>
                            c.moveItem(groups[from].first.subject, to - from)),
                    children: [
                      for (final (n, group) in groups.indexed)
                        Column(key: ValueKey(group.first.subject), children: [
                          if (n > 0) const Divider(),
                          for (final (k, i) in group.indexed) ...[
                            if (k > 0) const Divider(),
                            row(i, drag: k == 0 ? n : null),
                          ],
                        ]),
                    ],
                  )
                else
                  for (final (n, i) in items.indexed) ...[
                    if (n > 0) const Divider(),
                    row(i),
                  ],
                if (editing || items.isEmpty) ...[
                  if (items.isNotEmpty) const Divider(),
                  ListTile(
                    leading: Icon(Icons.playlist_add, color: om.seal),
                    title: Text('Agendapunt toevoegen',
                        style: TextStyle(
                            color: om.seal, fontWeight: FontWeight.w700)),
                    onTap: () =>
                        showItemEditor(context, meeting: meeting.subject),
                  ),
                ],
              ]),
            ),
          ],
          if (editing || loose.isNotEmpty) ...[
            SectionTitle(meeting.kind == CalendarKind.vergadering
                ? 'Stukken bij de vergadering'
                : 'Stukken'),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(children: [
                for (final (n, d) in loose.indexed) ...[
                  if (n > 0) const Divider(),
                  DocRow(doc: d, at: meeting.subject),
                ],
                if (editing) ...[
                  if (loose.isNotEmpty) const Divider(),
                  ListTile(
                    leading: Icon(Icons.note_add_outlined, color: om.seal),
                    title: Text(
                        meeting.kind == CalendarKind.vergadering
                            ? 'Stuk zonder agendapunt'
                            : 'Stuk toevoegen',
                        style: TextStyle(
                            color: om.seal, fontWeight: FontWeight.w700)),
                    onTap: () => showDocEditor(context, item: meeting.subject),
                  ),
                ],
              ]),
            ),
          ],
        ]);
  }
}

/// One agenda item: number, title, and how many documents, open votes and
/// caucus comments it has.
class AgendaRow extends StatelessWidget {
  const AgendaRow(
      {super.key,
      required this.item,
      this.selected = false,
      this.onTap,
      this.menu,
      this.drag});
  final AgendaItem item;

  /// Its place in the list to drag from, with a handle instead of the
  /// chevron.
  final int? drag;

  /// Management actions, shown before the chevron.
  final Widget? menu;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final all = c.docs(item.subject, withHeld: context.clerk);
    final docs = all.where((d) => !d.heldBack).toList();
    final held = all.length - docs.length;
    final openVotes = [
      for (final d in docs) ...c.votes(d.subject).where((v) => v.isOpen)
    ].length;
    final comments =
        c.remarkCountIn([item.subject, for (final d in docs) d.subject]);
    final heading = item.kind == ItemKind.kop;
    final watch = c.recordingOf(item);
    final mine = c.isSaved(item.subject, Channel.prive);
    final ours = c.isSaved(item.subject, Channel.fractie);
    final sub = c.resource(item.parent)?.isA(OmClass.agendaItem) ?? false;
    return Material(
      color: selected ? om.seal.withValues(alpha: 0.07) : Colors.transparent,
      child: Semantics(
          button: onTap != null,
          header: heading,
          // On a tablet: this item is open beside the list.
          selected: selected ? true : null,
          child: InkWell(
            onTap: onTap,
            child: Container(
              // The menu is 48 high, and only works inside the row.
              constraints: const BoxConstraints(minHeight: 48),
              padding: EdgeInsets.fromLTRB(sub ? 36 : 14, 12, 12, 12),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  width: 30 * context.textScale,
                  child: Text(item.number,
                      style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                          color: om.muted)),
                ),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.name,
                            style: TextStyle(
                                fontWeight:
                                    heading ? FontWeight.w500 : FontWeight.w700,
                                fontSize: 15,
                                color: heading ? om.muted : om.ink)),
                        if (mine ||
                            ours ||
                            all.isNotEmpty ||
                            watch != null ||
                            item.secrecy != Secrecy.openbaar ||
                            item.kind == ItemKind.hamerstuk ||
                            item.decision.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Wrap(spacing: 6, runSpacing: 4, children: [
                            if (mine)
                              Tag('Bewaard',
                                  icon: Icons.bookmark, color: om.mineInk),
                            if (ours)
                              Tag('Fractie',
                                  icon: Icons.bookmark, color: om.caucusInk),
                            if (item.secrecy != Secrecy.openbaar)
                              SecrecyTag(item.secrecy),
                            if (item.kind == ItemKind.hamerstuk)
                              const Tag('Hamerstuk', icon: Icons.gavel),
                            if (docs.isNotEmpty)
                              Tag('${docs.length} ${docs.length == 1 ? 'stuk' : 'stukken'}',
                                  icon: Icons.description_outlined),
                            if (held > 0)
                              Tag('$held concept',
                                  icon: Icons.edit_note, color: om.mineInk),
                            if (openVotes > 0)
                              Tag('Stemming open',
                                  icon: Icons.how_to_vote_outlined,
                                  color: om.live),
                            if (comments > 0) RemarkCount(comments),
                            if (watch != null)
                              Tag(fmtSeconds(watch.$2.start),
                                  icon: Icons.play_circle_outline,
                                  color: om.seal),
                            if (item.decision.isNotEmpty)
                              Tag('Afgehandeld',
                                  icon: Icons.task_alt, color: om.done),
                          ]),
                        ],
                        if (docs.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Row(children: [
                            for (final d in docs.take(4))
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: DocThumb(doc: d, width: 34),
                              ),
                            if (docs.length > 4)
                              Text('+${docs.length - 4}',
                                  style: TextStyle(color: om.muted)),
                          ]),
                        ],
                      ]),
                ),
                if (menu != null)
                  SizedBox(
                      width: 48,
                      height: 24,
                      child: OverflowBox(maxHeight: 48, child: menu)),
                if (drag != null)
                  ReorderableDragStartListener(
                    index: drag!,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.grab,
                      // No label: a screen reader moves items with the menu.
                      child: Icon(Icons.drag_indicator, color: om.muted),
                    ),
                  )
                else if (onTap != null)
                  Icon(Icons.chevron_right, color: om.muted),
              ]),
            ),
          )),
    );
  }
}
