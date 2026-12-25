import 'dart:async';

import 'package:flutter/material.dart';

import 'feedback.dart';
import '../data/council.dart';
import '../data/models.dart';
import '../data/recent_docs.dart';
import 'common.dart';
import 'drafts_screen.dart' show draftIcon;
import 'picture.dart';
import 'role.dart';
import 'theme.dart';

/// The navigation on a wide window: the tabs, the next meeting, and the
/// documents opened last.
class SideBar extends StatefulWidget {
  const SideBar({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelect,
    required this.onMeeting,
    required this.onDoc,
    this.account,
  });

  /// From this window width on; a smaller one has the narrow rail.
  static const minWindow = 1150.0;
  static const width = 256.0;

  /// How many documents are listed.
  static const docs = 6;

  final List<NavigationDestination> tabs;
  final int selected;
  final ValueChanged<int> onSelect;
  final ValueChanged<String> onMeeting;
  final ValueChanged<String> onDoc;
  final Widget? account;

  @override
  State<SideBar> createState() => _SideBarState();
}

class _SideBarState extends State<SideBar> {
  /// The next meeting changes as time passes, also when nothing else does.
  late final Timer _clock =
      Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _clock;
  }

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final now = DateTime.now();
    final next = c.nextMeeting(now, all: context.clerk);
    return Material(
      color: om.card,
      child: SizedBox(
        width: SideBar.width,
        child: SafeArea(
          right: false,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                        child: Row(children: [
                          const CouncilMark(),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                                c.councilName.isEmpty
                                    ? 'OpenMeeting'
                                    : c.councilName,
                                maxLines: context.lines(2),
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 15, fontWeight: FontWeight.w700)),
                          ),
                        ]),
                      ),
                      for (final (i, t) in widget.tabs.indexed)
                        _Row(
                          icon: i == widget.selected
                              ? t.selectedIcon ?? t.icon
                              : t.icon,
                          title: t.label,
                          selected: i == widget.selected,
                          onTap: () => widget.onSelect(i),
                        ),
                      if (next != null) ...[
                        const _Title('Eerstvolgende vergadering'),
                        _Row(
                          icon: Container(
                            width: 4,
                            height: 36,
                            decoration: BoxDecoration(
                                color: gremiumColor(c.gremium(next.gremium)),
                                borderRadius: BorderRadius.circular(2)),
                          ),
                          title: next.name,
                          subtitle: next.startsAt.isAfter(now)
                              ? '${fmtDay(next.startsAt, now: now)}, '
                                  '${fmtTime(next.startsAt)}'
                              : 'nu bezig',
                          onTap: () => widget.onMeeting(next.subject),
                        ),
                      ],
                      _recent(c),
                      const SizedBox(height: 16),
                      _Row(
                        icon: const Icon(Icons.feedback_outlined),
                        title: 'Feedback geven',
                        onTap: () => showFeedback(context,
                            screen: widget.tabs[widget.selected].label),
                      ),
                    ]),
              ),
            ),
            if (widget.account case final account?)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Align(alignment: Alignment.centerLeft, child: account),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _recent(Council c) => ValueListenableBuilder(
        valueListenable: recentDocs,
        builder: (context, history, _) => ValueListenableBuilder(
          valueListenable: history,
          builder: (context, opened, _) {
            final rows = [
              for (final s in opened)
                if (c.titleOf(s) case (final name, final kind))
                  _Row(
                    icon: Icon(draftIcon(kind), size: 20),
                    title: name,
                    onTap: () => widget.onDoc(s),
                  ),
            ].take(SideBar.docs).toList();
            return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (rows.isNotEmpty) const _Title('Laatst geopend'),
                  ...rows,
                ]);
          },
        ),
      );
}

extension on Council {
  /// The name and kind of a document or a caucus document I can read.
  (String, DocKind)? titleOf(String subject) {
    if (draft(subject) case final d?) return (d.name, d.kind);
    if (doc(subject) case final d?) return (d.name, d.kind);
    return null;
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 24, 12, 4),
        child: Heading(Text(text,
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: context.om.muted))),
      );
}

class _Row extends StatelessWidget {
  const _Row(
      {required this.icon,
      required this.title,
      required this.onTap,
      this.subtitle,
      this.selected});
  final Widget icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  /// Whether this tab is open; null for a shortcut.
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    final on = selected ?? false;
    final color = on ? om.seal : om.ink;
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        child: Tooltip(
          // The whole title, for one that is cut off.
          message: selected == null ? title : '',
          excludeFromSemantics: true,
          waitDuration: const Duration(milliseconds: 600),
          child: Material(
            color: on ? om.seal.withValues(alpha: 0.14) : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(children: [
                    SizedBox(
                      width: 24,
                      child: Center(
                        child: IconTheme.merge(
                            data: IconThemeData(color: color), child: icon),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title,
                                maxLines:
                                    context.lines(selected == null ? 2 : 1),
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: selected == null ? 13 : 14,
                                    color: color,
                                    fontWeight: on
                                        ? FontWeight.w800
                                        : FontWeight.w600)),
                            if (subtitle case final s?)
                              Text(s,
                                  style:
                                      TextStyle(fontSize: 13, color: om.muted)),
                          ]),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Puts [doc] on top of the documents opened last, when it opens.
class RememberOpened extends StatefulWidget {
  const RememberOpened({super.key, required this.doc, required this.child});
  final String doc;
  final Widget child;
  @override
  State<RememberOpened> createState() => _RememberOpenedState();
}

class _RememberOpenedState extends State<RememberOpened> {
  @override
  void initState() {
    super.initState();
    // The side bar is built already in this frame.
    WidgetsBinding.instance
        .addPostFrameCallback((_) => recentDocs.value.add(widget.doc));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
