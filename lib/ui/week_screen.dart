import 'package:flutter/material.dart';

import '../data/council.dart';
import '../data/models.dart';
import 'app.dart';
import 'calendar_item.dart';
import 'calendar_view.dart';
import 'common.dart';
import 'council_settings.dart';
import 'feedback.dart';
import 'role.dart';
import 'picture.dart';
import 'theme.dart';
import 'manage.dart';
import 'own_calendar_screen.dart';
import 'people_screen.dart';
import 'meeting_screen.dart';

/// The meetings I am part of, day by day, filtered by gremium. Past meetings
/// sit under "Eerder", most recent first.
class WeekScreen extends StatefulWidget {
  const WeekScreen({super.key});
  @override
  State<WeekScreen> createState() => _WeekScreenState();
}

class _WeekScreenState extends State<WeekScreen> {
  String? _gremium;
  final _todayKey = UniqueKey();

  /// Null: the list; otherwise a calendar.
  CalendarMode? get _view => calendarMode.value.value;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final now = DateTime.now();
    final startOfToday = DateTime(now.year, now.month, now.day);
    // The clerk works for every gremium, and sees the concepts too.
    final mine = context.clerk
        ? ([...c.meetings, ...c.concepts]
          ..sort((a, b) => a.startsAt.compareTo(b.startsAt)))
        : c.myMeetings;
    final all =
        mine.where((m) => _gremium == null || m.gremium == _gremium).toList();
    final coming =
        all.where((m) => !m.startsAt.isBefore(startOfToday)).toList();
    final past = all.where((m) => !coming.contains(m)).toList();

    Map<DateTime, List<Meeting>> byDay(List<Meeting> ms) {
      final days = <DateTime, List<Meeting>>{};
      for (final m in ms) {
        final d = DateTime(m.startsAt.year, m.startsAt.month, m.startsAt.day);
        (days[d] ??= []).add(m);
      }
      return days;
    }

    // The keyboard goes from today down, then to earlier days, newest
    // first; in plain reading order it began at an earlier meeting that is
    // built just above the screen.
    Widget day(MapEntry<DateTime, List<Meeting>> e, double order) =>
        SliverToBoxAdapter(
          child: FocusTraversalOrder(
            order: NumericFocusOrder(order),
            child: FocusTraversalGroup(
                child: Readable(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SectionTitle(fmtDay(e.key, now: now),
                          color: e.key == startOfToday ? om.seal : null),
                      Card(
                          child: Column(children: [
                        for (final m in e.value) MeetingTile(meeting: m)
                      ])),
                    ]),
              ),
            )),
          ),
        );

    final header = Readable(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // On a wide screen the logo is above the navigation.
          if (!wide && c.logo != null) ...[
            const CouncilMark(size: 32),
            const SizedBox(height: 8),
          ],
          Row(children: [
            Expanded(
                child: Heading(Text('Vergaderingen',
                    style: Theme.of(context).textTheme.headlineMedium))),
            if (c.ownCalendar case final own?)
              IconButton(
                tooltip: 'In eigen agenda',
                icon: const Icon(Icons.edit_calendar_outlined),
                onPressed: () =>
                    Navigator.of(context).push(OwnCalendarScreen.route(own)),
              ),
            // On a tablet the side rail has it, on every tab.
            if (!wide) const FeedbackButton(screen: 'Vergaderingen'),
            const _SourceMenu(),
            if (!wide && AppConfig.of(context).account != null)
              AppConfig.of(context).account!,
          ]),
          if (AppConfig.of(context).source case final s?)
            Text(s, style: TextStyle(color: om.muted)),
          const SizedBox(height: 12),
          if (c.welcomeText.isNotEmpty) ...[
            Card(
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: Icon(Icons.waving_hand_outlined, color: om.seal),
                title: const Text('Welkom'),
                subtitle: Text(c.welcomeText.replaceAll(RegExp(r'\s+'), ' '),
                    maxLines: context.lines(1),
                    overflow: TextOverflow.ellipsis),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(WelcomeScreen.route()),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _GremiumMenu(
                gremia: context.clerk ? c.gremia : c.myGremia,
                selected: _gremium,
                onChanged: (g) => setState(() => _gremium = g),
              ),
              _ViewMenu(
                view: _view,
                onChanged: (v) => setState(() => calendarMode.value.set(v)),
              ),
            ],
          ),
        ]),
      ),
    );

    final pastDays = byDay(past).entries.toList();
    // One list that opens at today: scroll up for earlier meetings.
    final comingDays = byDay(coming).entries.toList();
    final list = FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: CustomScrollView(
          center: _todayKey,
          slivers: [
            for (final (i, e) in pastDays.indexed)
              day(e, comingDays.length + pastDays.length - i.toDouble()),
            SliverToBoxAdapter(
              key: _todayKey,
              child: coming.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(32),
                      child: Center(
                          child: Text(
                              past.isEmpty
                                  ? 'Nog geen vergaderingen.'
                                  : 'Geen komende vergaderingen. Scroll omhoog voor eerdere.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: om.muted))),
                    )
                  : const SizedBox.shrink(),
            ),
            for (final (i, e) in comingDays.indexed) day(e, i.toDouble()),
            const SliverToBoxAdapter(child: SizedBox(height: 96)),
          ],
        ));

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('Vergadering', semanticsLabel: 'Nieuwe vergadering'),
        onPressed: () async {
          final nav = Navigator.of(context);
          final made = await nav.push(MeetingEditor.route());
          if (made != null) nav.push(MeetingScreen.route(made));
        },
      ),
      body: SafeArea(
        // The header before the list, whatever is scrolled behind it.
        child: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: Column(children: [
              FocusTraversalOrder(
                  order: const NumericFocusOrder(1), child: header),
              Expanded(
                  child: FocusTraversalOrder(
                order: const NumericFocusOrder(2),
                child: _view == null
                    ? list
                    : SingleChildScrollView(
                        child: Readable(
                          width: 1100,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(8, 8, 8, 96),
                            child: CalendarView(meetings: all, mode: _view!),
                          ),
                        ),
                      ),
              )),
            ])),
      ),
    );
  }
}

class MeetingTile extends StatelessWidget {
  const MeetingTile({super.key, required this.meeting});
  final Meeting meeting;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final g = c.gremium(meeting.gremium);
    final docs = c.meetingDocs(meeting.subject).length;
    return Semantics(
        button: true,
        child: InkWell(
          onTap: () =>
              Navigator.of(context).push(MeetingScreen.route(meeting.subject)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(children: [
              Container(
                width: 4,
                height: 44,
                decoration: BoxDecoration(
                    color: gremiumColor(g),
                    borderRadius: BorderRadius.circular(2)),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 52 * context.textScale,
                child: Column(children: [
                  Text(fmtTime(meeting.startsAt),
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  if (meeting.endsAt != null)
                    Text(fmtTime(meeting.endsAt!),
                        semanticsLabel: 'tot ${fmtTime(meeting.endsAt!)}',
                        style: TextStyle(fontSize: 12, color: om.muted)),
                ]),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Flexible(
                          child: Text(meeting.name,
                              maxLines: context.lines(1),
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 15)),
                        ),
                        if (g?.kind == GremiumKind.fractie) ...[
                          const SizedBox(width: 8),
                          Icon(Icons.lock_outline,
                              size: 14,
                              color: om.caucusInk,
                              semanticLabel: 'Besloten'),
                        ],
                        if (g?.kind != GremiumKind.fractie &&
                            !(g?.secret ?? false) &&
                            meeting.secrecy != Secrecy.openbaar) ...[
                          const SizedBox(width: 8),
                          Icon(Icons.lock_outline,
                              size: 14,
                              color: om.ink,
                              semanticLabel: secrecyLabel(meeting.secrecy)),
                        ],
                        if (g != null && g.secret) ...[
                          const SizedBox(width: 8),
                          Icon(Icons.visibility_off_outlined,
                              size: 14, color: om.ink, semanticLabel: 'Geheim'),
                        ],
                      ]),
                      const SizedBox(height: 2),
                      Text(
                          [
                            if (meeting.kind != CalendarKind.vergadering)
                              calendarKindLabel(meeting.kind),
                            if (meeting.location.isNotEmpty) meeting.location,
                            if (docs > 0)
                              '$docs ${docs == 1 ? 'stuk' : 'stukken'}'
                          ].join(' · '),
                          maxLines: context.lines(1),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: om.muted, fontSize: 13)),
                      if (c.isConcept(meeting.subject)) ...[
                        const SizedBox(height: 4),
                        Tag('Concept',
                            icon: Icons.edit_note, color: om.mineInk),
                      ],
                      if (meeting.state == MeetingState.cancelled)
                        Text('Geannuleerd',
                            style: TextStyle(
                                color: om.live, fontWeight: FontWeight.w700)),
                    ]),
              ),
              Icon(Icons.chevron_right, color: om.muted),
            ]),
          ),
        ));
  }
}

/// Comments addressed to me: a badge with those of the last week.

/// Choose another municipality, load this one again, or look at the app as
/// the clerk (griffie) does.
class _SourceMenu extends StatelessWidget {
  const _SourceMenu();
  @override
  Widget build(BuildContext context) {
    final config = AppConfig.of(context);
    final clerk = context.clerk;
    return PopupMenuButton<VoidCallback>(
      tooltip: 'Gemeente en weergave',
      icon: const Icon(Icons.account_balance_outlined),
      onSelected: (run) => run(),
      itemBuilder: (context) => [
        if (config.onReload case final reload?)
          PopupMenuItem(value: reload, child: const Text('Opnieuw laden')),
        if (config.onSwitch case final pick?)
          PopupMenuItem(value: pick, child: const Text('Andere gemeente')),
        if (config.onReload != null || config.onSwitch != null)
          const PopupMenuDivider(),
        if (clerk)
          PopupMenuItem(
            value: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const PeopleScreen())),
            child: const Text('Leden en rollen'),
          ),
        if (clerk)
          PopupMenuItem(
            value: () =>
                Navigator.of(context).push(CouncilSettingsScreen.route()),
            child: const Text('Instellingen'),
          ),
        if (context.council.learningUrl.isNotEmpty)
          PopupMenuItem(
            value: () => openLearning(context.council),
            child: const Text('Leeromgeving'),
          ),
        CheckedPopupMenuItem(
          value: () => viewAsClerk.value = !clerk,
          checked: clerk,
          child: const Text('Bekijk als griffie'),
        ),
      ],
    );
  }
}

/// Alles or one of my gremia: one compact button that opens a menu, like
/// [_ViewMenu].
class _GremiumMenu extends StatelessWidget {
  const _GremiumMenu(
      {required this.gremia, required this.selected, required this.onChanged});
  final List<Gremium> gremia;
  final String? selected;
  final ValueChanged<String?> onChanged;

  Widget _dot(Gremium? g) => g == null
      ? const Icon(Icons.filter_list, size: 20)
      : CircleAvatar(radius: 5, backgroundColor: gremiumColor(g));

  @override
  Widget build(BuildContext context) {
    final current = gremia.where((g) => g.subject == selected).firstOrNull;
    return MenuAnchor(
      menuChildren: [
        MenuItemButton(
          leadingIcon: _dot(null),
          trailingIcon:
              current == null ? const Icon(Icons.check, size: 18) : null,
          onPressed: () => onChanged(null),
          child: const Text('Alles'),
        ),
        for (final g in gremia)
          MenuItemButton(
            leadingIcon: SizedBox(width: 20, child: Center(child: _dot(g))),
            trailingIcon: g.subject == selected
                ? const Icon(Icons.check, size: 18)
                : null,
            onPressed: () => onChanged(g.subject),
            child: Text(g.name),
          ),
      ],
      builder: (context, controller, _) => OutlinedButton.icon(
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: _dot(current),
        label: Row(mainAxisSize: MainAxisSize.min, children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 200),
            child: Text(current?.name ?? 'Alles',
                semanticsLabel: 'Gremium: ${current?.name ?? 'alles'}',
                maxLines: context.lines(1),
                overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.arrow_drop_down, size: 20),
        ]),
      ),
    );
  }
}

/// List, day, week or month: one compact button that opens a menu.
class _ViewMenu extends StatelessWidget {
  const _ViewMenu({required this.view, required this.onChanged});
  final CalendarMode? view;
  final ValueChanged<CalendarMode?> onChanged;

  static const _options = <(CalendarMode?, IconData, String)>[
    (null, Icons.view_agenda_outlined, 'Lijst'),
    (CalendarMode.dag, Icons.view_day_outlined, 'Dag'),
    (CalendarMode.week, Icons.view_week_outlined, 'Week'),
    (CalendarMode.maand, Icons.calendar_month_outlined, 'Maand'),
  ];

  @override
  Widget build(BuildContext context) {
    final (_, icon, label) = _options.firstWhere((o) => o.$1 == view);
    return MenuAnchor(
      menuChildren: [
        for (final (mode, i, l) in _options)
          MenuItemButton(
            leadingIcon: Icon(i),
            trailingIcon:
                mode == view ? const Icon(Icons.check, size: 18) : null,
            onPressed: () => onChanged(mode),
            child: Text(l),
          ),
      ],
      builder: (context, controller, _) => OutlinedButton.icon(
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: Icon(icon, size: 20),
        label: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(label, semanticsLabel: 'Weergave: ${label.toLowerCase()}'),
          const SizedBox(width: 4),
          const Icon(Icons.arrow_drop_down, size: 20),
        ]),
      ),
    );
  }
}
