import 'dart:async';

import 'package:atomic_sync/atomic_sync.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'council.dart';
import 'ns.dart';

/// Whether the server gives out the calendar at a link yet.
enum CalendarLink { checking, works, fails }

/// My meetings in my own calendar app, kept up to date by itself: a
/// [CalendarFeed] on my own drive, which the server turns into a calendar on
/// a secret link. It shows the meetings of the gremia I am in, those I was
/// added to and those I signed up for; a clerk's shows them all. What is
/// besloten or geheim goes without its name, place and text, as in
/// `icsBytes`: the app cannot guard another calendar.
class OwnCalendar extends ChangeNotifier {
  OwnCalendar(this.council, this.homeDrive,
      {required this.origin,
      required this.agent,
      Future<bool> Function(Uri)? fetch})
      : _fetch = fetch ?? _exists;

  final Council council;

  /// The member's own drive (only they read and write it).
  final String homeDrive;

  /// The server the council is on.
  final String origin;

  /// Who is signed in.
  final String agent;
  final Future<bool> Function(Uri) _fetch;

  static const _name = 'OpenMeeting';

  CalendarFeed? _feed;
  CalendarLink _state = CalendarLink.checking;
  Future<void> _last = Future.value();
  bool _disposed = false;

  /// Whether the server can make a calendar from [homeDrive]: an account
  /// from before the private drive had a fixed id has another one.
  bool get possible => _possible;
  bool _possible = true;

  bool get on => _feed != null;
  CalendarLink get state => _state;

  /// Whoever has this link can read the calendar.
  String? get link => _feed?.url(origin);

  /// Finds the feed made earlier, on this device or another, and brings it
  /// up to date.
  Future<void> load() => _inTurn(() async {
        if (!await _look()) return;
        _feed = await CalendarFeed.find(council.store, homeDrive, key: _name);
        if (on) _feed = await _save();
      });

  /// Takes along a drive I was given, or drops one I lost. Which meetings
  /// are mine the server sees by itself.
  Future<void> refresh() => _inTurn(() async {
        if (on) _feed = await _save();
      });

  Future<void> turn(bool on) => _inTurn(() async {
        if (on) {
          // My drive may not have been here yet when this was loaded.
          if (await _look()) _feed = await _save();
        } else {
          await _feed?.remove();
          _feed = null;
        }
      });

  Future<bool> _look() async => _possible =
      await CalendarFeed.worksIn(council.store, homeDrive, agent) ?? true;

  /// Ends the old link; calendars that use it have to subscribe again.
  Future<void> renew() => _inTurn(() async => _feed?.renew());

  /// Asks the server for the calendar until it is there: a feed made just
  /// now still has to reach it.
  Future<void> check({Duration pause = const Duration(seconds: 2)}) async {
    final at = link;
    if (at == null) return;
    _state = CalendarLink.checking;
    _changed();
    for (var i = 0; i < 5 && !_disposed && link == at; i++) {
      if (i > 0) await Future<void>.delayed(pause);
      if (await _fetch(Uri.parse(at))) {
        if (link == at) _state = CalendarLink.works;
        return _changed();
      }
    }
    if (link == at) _state = CalendarLink.fails;
    _changed();
  }

  Future<CalendarFeed> _save() {
    final c = council;
    final claim = c.myClaimSubject;
    return CalendarFeed.save(c.store, homeDrive,
        name: _name,
        sources: [c.drives.council],
        privateSources: c.closedDrives,
        classes: [AtomicNs.meeting],
        mapping: CalendarMapping(
          start: OmProp.startsAt,
          end: OmProp.endsAt,
          location: OmProp.location,
          description: Props.description,
          defaultLength: const Duration(hours: 2),
          include: c.isClerk
              ? null
              : [
                  CalendarRule.path(
                      [OmProp.gremium, OmProp.members], [c.drives.me]),
                  CalendarRule.path([OmProp.participants], [c.drives.me]),
                  // Where `signUp` keeps it: my claim, or my card without one.
                  for (final at in [c.drives.me, if (claim != null) claim])
                    CalendarRule.listed(at, OmProp.attends),
                ],
          private: [
            CalendarRule.path([OmProp.secrecy], ['besloten', 'geheim']),
            CalendarRule.path(
                [OmProp.gremium, OmProp.secrecy], ['besloten', 'geheim']),
            CalendarRule.path(
                [OmProp.gremium, OmProp.gremiumKind], ['fractie']),
          ],
          privateTitle: 'Besloten bijeenkomst',
          cancelled: [
            CalendarRule.path([OmProp.meetingStatus], ['geannuleerd']),
          ],
        ));
  }

  /// One change at a time, so two never make two feeds.
  Future<void> _inTurn(Future<void> Function() run) {
    final next = _last.then((_) async {
      if (_disposed) return;
      await run();
      _changed();
    });
    _last = next.catchError((Object _) {});
    return next;
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

Future<bool> _exists(Uri link) async {
  try {
    final r = await http.get(link).timeout(const Duration(seconds: 10));
    return r.statusCode == 200 && r.body.startsWith('BEGIN:VCALENDAR');
  } catch (_) {
    return false;
  }
}
