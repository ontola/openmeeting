import 'dart:async';

import 'package:atomic_store/atomic_store.dart';
import 'package:flutter/foundation.dart';

import 'council.dart';
import 'ns.dart';

/// What a member can ask to be told about. Each is a [Follow] on every
/// council drive the member reads (the council's, the confidential one and
/// the geheime gremia), so a besloten stuk only reaches who may read it; the
/// server checks that again before it tells anyone.
///
/// Tender requirements: Renkum R 2.3.1.6 and Heemstede H 54 (new or moved
/// meetings), R 2.3.1.7 and H 55 (changed documents), Alkmaar E050
/// (decisions, documents, agenda items, "actie nodig") and W11 (mail and push
/// preferences in the app).
enum Topic {
  vergaderingen(
      'Vergaderingen',
      'Nieuwe vergaderingen, en een andere tijd, plek of afgelast',
      'om-vergaderingen'),
  stukken('Stukken', 'Nieuwe stukken, en een nieuwe versie', 'om-stukken'),
  besluiten(
      'Besluiten en uitslagen',
      'Een besluit bij een agendapunt, de uitslag van een stemming',
      'om-besluiten');

  const Topic(this.label, this.explain, this.key);
  final String label;
  final String explain;

  /// The name of its follows, so several can follow one drive.
  final String key;

  /// The follows that make up this topic: (key, level, classes, properties).
  List<(String, FollowLevel, List<String>, List<String>)> get follows =>
      switch (this) {
        Topic.vergaderingen => [
            (
              key,
              FollowLevel.everything,
              [AtomicNs.meeting],
              [
                OmProp.startsAt,
                OmProp.endsAt,
                OmProp.location,
                OmProp.meetingStatus,
              ]
            ),
          ],
        Topic.stukken => [
            (
              key,
              FollowLevel.everything,
              [OmClass.document],
              [OmProp.file, OmProp.documentUrl, Props.name, OmProp.docKind]
            ),
          ],
        Topic.besluiten => [
            (key, FollowLevel.changes, [OmClass.agendaItem], [OmProp.decision]),
            (
              '$key-uitslag',
              FollowLevel.changes,
              [OmClass.vote],
              [OmProp.voteOutcome]
            ),
          ],
      };
}

/// A member's notifications: the Inbox of their own drive (which syncs to
/// the server, where the notifier writes into it), what they follow and how
/// they want to be reached. The rules and the delivery are Atomic's
/// (`atomic_store`'s [Inbox], the server's notifier); this only says what a
/// council member can choose.
class Meldingen extends ChangeNotifier {
  Meldingen(this.store, this.homeDrive, {required this.drives});

  final Store store;

  /// The member's own drive (only they read and write it).
  final String homeDrive;

  /// The council drives to follow, read when a topic is turned on.
  final List<String> Function() drives;

  Inbox? _inbox;
  List<InboxItem> _items = const [];
  Set<Topic> _topics = {};
  final _seen = <String>{};
  final _fresh = StreamController<InboxItem>.broadcast();
  StreamSubscription<List<Resource>>? _sub;
  bool _disposed = false;

  bool get ready => _inbox != null;
  List<InboxItem> get items => _items;
  int get unread => _items.where((i) => !i.read).length;
  Set<Topic> get topics => _topics;
  String? get email => _inbox?.email;
  EmailFrequency get frequency =>
      _inbox?.emailFrequency ?? EmailFrequency.instant;

  /// Notifications that arrived while the app runs, for a banner.
  Stream<InboxItem> get arrivals => _fresh.stream;

  /// Opens the Inbox; the first time with every topic on.
  Future<void> load() async {
    final inbox = await Inbox.open(store, homeDrive);
    _inbox = inbox;
    await inbox.setLanguage('nl');
    final follows = await inbox.follows();
    if (follows.isEmpty) {
      for (final t in Topic.values) {
        await _apply(t, true);
      }
    }
    await _readTopics();
    await _refresh(announce: false);
    _sub = store.watchChildren(inbox.subject).listen((_) => _refresh());
    _changed();
  }

  Future<void> _readTopics() async {
    final keys = {
      for (final f in await _inbox!.follows())
        if (f.level != FollowLevel.muted) f.resource.name
    };
    _topics = {
      for (final t in Topic.values)
        if (keys.contains(t.key)) t
    };
  }

  Future<void> _refresh({bool announce = true}) async {
    final inbox = _inbox;
    if (inbox == null || _disposed) return;
    final items = await inbox.items();
    for (final i in items) {
      if (_seen.add(i.subject) && announce && !i.read) _fresh.add(i);
    }
    _items = items;
    _changed();
  }

  Future<void> _apply(Topic t, bool on) async {
    final inbox = _inbox!;
    for (final drive in drives()) {
      for (final (key, level, classes, props) in t.follows) {
        if (on) {
          await inbox.follow(drive, level,
              key: key, classes: classes, properties: props);
        } else {
          await inbox.unfollow(drive, key: key);
        }
      }
    }
  }

  Future<void> setTopic(Topic t, bool on) async {
    if (_inbox == null) return;
    await _apply(t, on);
    await _readTopics();
    _changed();
  }

  /// Follows the drives a member was given later (a geheim gremium).
  Future<void> followNewDrives() async {
    for (final t in _topics) {
      await _apply(t, true);
    }
  }

  Future<void> setEmail(String? email, EmailFrequency frequency) async {
    await _inbox?.setEmail(email, frequency);
    _changed();
  }

  bool get isDisposed => _disposed;

  /// How push on this device stands, in words for the settings screen; null
  /// where there is no push (the web).
  final pushInfo = ValueNotifier<String?>(null);

  /// This device's push endpoint, in place of its [previous] one.
  Future<void> setPushEndpoint(String url,
      {String? previous, String device = 'Apparaat'}) async {
    final inbox = _inbox;
    if (inbox == null) return;
    if (previous != null) await inbox.unregisterPush(previous);
    await inbox.registerPush(url, device: device);
  }

  Future<void> markRead(InboxItem item) async {
    if (item.read) return;
    await _inbox?.markRead(item.subject);
    await _refresh(announce: false);
  }

  Future<void> markAllRead() async {
    for (final i in _items.where((i) => !i.read)) {
      await _inbox?.markRead(i.subject);
    }
    await _refresh(announce: false);
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_sub?.cancel());
    unawaited(_fresh.close());
    pushInfo.dispose();
    super.dispose();
  }
}

/// What changed, in the member's words, from a notification's
/// `changedProperties`: "verplaatst", "afgelast", "nieuwe versie".
String? changeLabel(InboxItem item) {
  final p = item.changedProperties.toSet();
  if (item.kind != 'changed') return null;
  if (p.contains(OmProp.meetingStatus)) return 'Status gewijzigd';
  if (p.contains(OmProp.startsAt) || p.contains(OmProp.endsAt)) {
    return 'Verplaatst';
  }
  if (p.contains(OmProp.location)) return 'Andere locatie';
  if (p.contains(OmProp.file) || p.contains(OmProp.documentUrl)) {
    return 'Nieuwe versie';
  }
  if (p.contains(OmProp.decision)) return 'Besluit';
  if (p.contains(OmProp.voteOutcome)) return 'Uitslag';
  return 'Gewijzigd';
}

/// For the demo: notifications as the server would have written them into
/// [m]'s Inbox: a moved meeting, a new document, an attendering with
/// "actie nodig".
Future<void> seedNotifications(Store store, Meldingen m, Council c) async {
  final inbox = await Inbox.open(store, m.homeDrive);
  final meetings = c.myMeetings;
  final docs = [
    for (final x in meetings)
      for (final i in c.agenda(x.subject)) ...c.docs(i.subject)
  ];
  if (meetings.isEmpty || docs.isEmpty) return;
  final clerk = c.members.where((x) => x.role.contains('griff')).firstOrNull ??
      c.members.first;
  final now = DateTime.now();
  Future<void> add(String title, String about, String kind,
      {List<String> changed = const [],
      String? body,
      bool action = false,
      required Duration ago}) async {
    await store.newResource(parent: inbox.subject, isA: [
      NotifyNs.notification
    ], props: {
      Props.name: title,
      NotifyNs.about: LinkValue(about),
      NotifyNs.notificationKind: StringValue(kind),
      NotifyNs.notificationSource: LinkValue('$about#$kind'),
      NotifyNs.actor: LinkValue(clerk.agent),
      NotifyNs.occurredAt:
          TimestampValue(now.subtract(ago).millisecondsSinceEpoch),
      if (changed.isNotEmpty)
        NotifyNs.changedProperties:
            ArrayValue([for (final p in changed) LinkValue(p)]),
      if (body != null) Props.description: StringValue(body),
      if (action) NotifyNs.actionRequired: const BooleanValue(true),
    }).save();
  }

  await add(
      'Gewijzigd: ${meetings.first.name}', meetings.first.subject, 'changed',
      changed: [OmProp.startsAt], ago: const Duration(minutes: 20));
  await add('Nieuw: ${docs.first.name}', docs.first.subject, 'created',
      ago: const Duration(hours: 3));
  await add('Actie nodig: Reageren op ${docs.last.name}', docs.last.subject,
      'announcement',
      body: 'Graag voor donderdag je vragen aan de griffie.',
      action: true,
      ago: const Duration(days: 1));
  await m.markRead((await inbox.items()).last);
}
