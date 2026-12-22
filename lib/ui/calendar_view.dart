import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/models.dart';
import 'common.dart';
import 'meeting_screen.dart';
import 'theme.dart';
import 'week_screen.dart';

enum CalendarMode { dag, week, maand }

/// Meetings on a calendar: a day or week as a timeline (meetings at the same
/// time side by side), or a month as a grid. Arrows page, "Vandaag" returns.
class CalendarView extends StatefulWidget {
  const CalendarView({super.key, required this.meetings, required this.mode});
  final List<Meeting> meetings;
  final CalendarMode mode;

  @override
  State<CalendarView> createState() => _CalendarViewState();
}

DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

/// A meeting without an end time (openbesluitvorming.nl gives none) takes
/// two hours on the calendar.
DateTime _end(Meeting m) =>
    m.endsAt ?? m.startsAt.add(const Duration(hours: 2));

class _CalendarViewState extends State<CalendarView> {
  DateTime _anchor = _day(DateTime.now());

  DateTime get _weekStart =>
      _anchor.subtract(Duration(days: _anchor.weekday - 1));

  void _page(int step) => setState(() {
        _anchor = switch (widget.mode) {
          CalendarMode.dag => _anchor.add(Duration(days: step)),
          CalendarMode.week => _anchor.add(Duration(days: 7 * step)),
          CalendarMode.maand => DateTime(_anchor.year, _anchor.month + step, 1),
        };
      });

  String get _title {
    switch (widget.mode) {
      case CalendarMode.dag:
        return capitalize(DateFormat('EEEE d MMMM y', 'nl').format(_anchor));
      case CalendarMode.week:
        final end = _weekStart.add(const Duration(days: 6));
        final week = _isoWeek(_weekStart);
        return 'Week $week, ${DateFormat('d MMM', 'nl').format(_weekStart)} tot ${DateFormat('d MMM', 'nl').format(end)}';
      case CalendarMode.maand:
        return capitalize(DateFormat('MMMM y', 'nl').format(_anchor));
    }
  }

  static int _isoWeek(DateTime monday) {
    final thursday = monday.add(const Duration(days: 3));
    final firstThursday = DateTime(thursday.year, 1, 4);
    final firstMonday =
        firstThursday.subtract(Duration(days: firstThursday.weekday - 1));
    return 1 + thursday.difference(firstMonday).inDays ~/ 7;
  }

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        IconButton(
            tooltip: 'Vorige',
            onPressed: () => _page(-1),
            icon: const Icon(Icons.chevron_left)),
        Expanded(
          child: Text(_title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
        IconButton(
            tooltip: 'Volgende',
            onPressed: () => _page(1),
            icon: const Icon(Icons.chevron_right)),
        TextButton(
          onPressed: () => setState(() => _anchor = _day(DateTime.now())),
          child: const Text('Vandaag'),
        ),
      ]),
      const SizedBox(height: 8),
      switch (widget.mode) {
        CalendarMode.dag =>
          _Timeline(days: [_anchor], meetings: widget.meetings),
        CalendarMode.week => _Timeline(days: [
            for (var i = 0; i < 7; i++) _weekStart.add(Duration(days: i))
          ], meetings: widget.meetings),
        CalendarMode.maand => _Month(
            month: DateTime(_anchor.year, _anchor.month),
            meetings: widget.meetings),
      },
      if (widget.meetings.isEmpty)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text('Geen vergaderingen.',
              textAlign: TextAlign.center, style: TextStyle(color: om.muted)),
        ),
    ]);
  }
}

/// Hours down, [days] across; each meeting a block from start to end.
/// Meetings that overlap on a day share its width.
class _Timeline extends StatelessWidget {
  const _Timeline({required this.days, required this.meetings});
  final List<DateTime> days;
  final List<Meeting> meetings;

  static const _hour = 44.0;
  static const _gutter = 40.0;

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    final perDay = [
      for (final d in days)
        meetings.where((m) => _day(m.startsAt) == d).toList()
          ..sort((a, b) => a.startsAt.compareTo(b.startsAt)),
    ];
    // Show 8:00 to 24:00, wider when a meeting falls outside.
    var first = 8, last = 24;
    for (final m in perDay.expand((x) => x)) {
      if (m.startsAt.hour < first) first = m.startsAt.hour;
    }
    final today = _day(DateTime.now());
    return Column(children: [
      if (days.length > 1)
        Row(children: [
          const SizedBox(width: _gutter),
          for (final d in days)
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 4),
                decoration: BoxDecoration(
                  color: d == today ? om.seal.withValues(alpha: 0.10) : null,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Column(children: [
                  Text(DateFormat('EEE', 'nl').format(d),
                      style: TextStyle(fontSize: 11, color: om.muted)),
                  Text('${d.day}',
                      style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: d == today ? om.seal : om.ink)),
                ]),
              ),
            ),
        ]),
      SizedBox(
        height: (last - first) * _hour,
        child: Stack(children: [
          for (var h = first; h < last; h++)
            Positioned(
              top: (h - first) * _hour,
              left: 0,
              right: 0,
              child: Row(children: [
                SizedBox(
                  width: _gutter,
                  child: Text('${h.toString().padLeft(2, '0')}:00',
                      style: TextStyle(fontSize: 11, color: om.muted)),
                ),
                Expanded(child: Divider(height: 1, color: om.line)),
              ]),
            ),
          Positioned.fill(
            left: _gutter,
            child: Row(children: [
              for (var n = 0; n < days.length; n++)
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      border: n == 0
                          ? null
                          : Border(left: BorderSide(color: om.line)),
                    ),
                    child: LayoutBuilder(
                      builder: (context, box) => Stack(children: [
                        for (final (m, col, cols) in _columns(perDay[n]))
                          Positioned(
                            top: _offset(m.startsAt, first),
                            height: (_offset(_end(m), first) -
                                    _offset(m.startsAt, first))
                                .clamp(22.0, double.infinity),
                            left: box.maxWidth / cols * col + 1,
                            width: box.maxWidth / cols - 2,
                            child: _Block(meeting: m, compact: days.length > 1),
                          ),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
        ]),
      ),
    ]);
  }

  double _offset(DateTime t, int first) =>
      ((t.hour - first) + t.minute / 60) * _hour;

  /// Each meeting with its column and the number of columns in its group of
  /// overlapping meetings.
  static List<(Meeting, int, int)> _columns(List<Meeting> day) {
    final out = <(Meeting, int, int)>[];
    var group = <(Meeting, int)>[];
    DateTime? groupEnd;
    void flush() {
      final cols = group.fold(0, (a, e) => e.$2 + 1 > a ? e.$2 + 1 : a);
      for (final (m, c) in group) {
        out.add((m, c, cols));
      }
      group = [];
    }

    for (final m in day) {
      if (groupEnd != null && !m.startsAt.isBefore(groupEnd)) {
        flush();
        groupEnd = null;
      }
      final used = {
        for (final (o, c) in group)
          if (_end(o).isAfter(m.startsAt)) c
      };
      var col = 0;
      while (used.contains(col)) {
        col++;
      }
      group.add((m, col));
      final e = _end(m);
      if (groupEnd == null || e.isAfter(groupEnd)) groupEnd = e;
    }
    flush();
    return out;
  }
}

class _Block extends StatelessWidget {
  const _Block({required this.meeting, required this.compact});
  final Meeting meeting;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final color = gremiumColor(c.gremium(meeting.gremium));
    final concept = context.council.isConcept(meeting.subject);
    return Material(
      color: color.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(6),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () =>
            Navigator.of(context).push(MeetingScreen.route(meeting.subject)),
        child: Container(
          decoration: BoxDecoration(
              border: Border(left: BorderSide(color: color, width: 3))),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Text(
            (concept ? 'Concept: ' : '') +
                (compact
                    ? meeting.name
                    : '${fmtTime(meeting.startsAt)} ${meeting.name}${meeting.location.isEmpty ? '' : ', ${meeting.location}'}'),
            maxLines: compact ? 4 : 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: compact ? 10.5 : 13,
                fontWeight: FontWeight.w700,
                decoration: meeting.state == MeetingState.cancelled
                    ? TextDecoration.lineThrough
                    : null),
          ),
        ),
      ),
    );
  }
}

/// A month: weeks down, Monday to Sunday across, each day its meetings.
class _Month extends StatelessWidget {
  const _Month({required this.month, required this.meetings});
  final DateTime month;
  final List<Meeting> meetings;

  void _showDay(BuildContext context, DateTime d, List<Meeting> day) =>
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (_) => SafeArea(
          child: ListView(shrinkWrap: true, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(capitalize(fmtDay(d)),
                  style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
            for (final m in day) MeetingTile(meeting: m),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    final c = context.council;
    final start = month.subtract(Duration(days: month.weekday - 1));
    final today = _day(DateTime.now());
    final weeks = ((month.weekday - 1) +
            DateTime(month.year, month.month + 1, 0).day +
            6) ~/
        7;
    return Column(children: [
      Row(children: [
        for (final d in const ['ma', 'di', 'wo', 'do', 'vr', 'za', 'zo'])
          Expanded(
              child: Text(d,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: om.muted))),
      ]),
      const SizedBox(height: 4),
      for (var w = 0; w < weeks; w++)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < 7; i++)
            Builder(builder: (context) {
              final d = start.add(Duration(days: w * 7 + i));
              final inMonth = d.month == month.month;
              final mine =
                  meetings.where((m) => _day(m.startsAt) == d).toList();
              return Expanded(
                child: Container(
                  height: 84,
                  margin: const EdgeInsets.all(1),
                  decoration: BoxDecoration(
                    color: inMonth ? om.card : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                    border: d == today
                        ? Border.all(color: om.seal, width: 1.5)
                        : null,
                  ),
                  padding: const EdgeInsets.all(3),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${d.day}',
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: d == today
                                    ? om.seal
                                    : inMonth
                                        ? om.ink
                                        : om.muted)),
                        for (final m in mine.take(3))
                          GestureDetector(
                            onTap: () => Navigator.of(context)
                                .push(MeetingScreen.route(m.subject)),
                            child: Container(
                              margin: const EdgeInsets.only(top: 2),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 2),
                              decoration: BoxDecoration(
                                color: gremiumColor(c.gremium(m.gremium))
                                    .withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(3),
                              ),
                              child: Text(m.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.clip,
                                  style: const TextStyle(fontSize: 9.5)),
                            ),
                          ),
                        if (mine.length > 3)
                          GestureDetector(
                            onTap: () => _showDay(context, d, mine),
                            child: Text('+${mine.length - 3}',
                                style:
                                    TextStyle(fontSize: 9.5, color: om.muted)),
                          ),
                      ]),
                ),
              );
            }),
        ]),
    ]);
  }
}
