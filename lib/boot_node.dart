import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync_flutter/atomic_sync_flutter.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'account.dart';
import 'data/council.dart';
import 'data/file_text.dart';
import 'data/join.dart';
import 'data/meldingen.dart';
import 'data/migration_source.dart';
import 'data/ns.dart';
import 'data/obv.dart';
import 'data/ocr.dart';
import 'data/ods_feed.dart';
import 'data/own_calendar.dart';
import 'data/recent_docs.dart';
import 'data/recent_searches.dart';
import 'data/seed.dart';
import 'push.dart';
import 'ui/app.dart';
import 'ui/calendar_view.dart';
import 'ui/migration_screen.dart' show MigrationAccess;
import 'ui/role.dart';
import 'ui/theme.dart';

/// A phone, tablet or desktop: OpenMeeting on a local Atomic node. Who is
/// signed in is managed by the shared Atomic account panel
/// ([AtomicAccountButton]); each agent picks a municipality (the offline demo
/// Eemdal, or one from openbesluitvorming.nl) and gets its own council.
Future<void> boot([List<String> args = const []]) async {
  // Started by Android for a push message: show it, nothing else.
  if (args.contains('--unifiedpush-bg')) {
    await Push.init();
    return;
  }
  await Push.init();
  await AtomicFlutter.init();
  final dir = await getApplicationSupportDirectory();
  final node = await AtomicFlutter.open(
      path: '${dir.path}/openmeeting.db', agentName: 'Raadslid');
  const server = String.fromEnvironment('OM_SERVER');
  if (server.isNotEmpty) {
    try {
      await node.connect(server);
    } catch (e) {
      debugPrint('[openmeeting] no server $server: $e');
    }
  }
  runApp(NodeApp(node: node, dir: dir));
}

/// JSON from openbesluitvorming.nl. A `429` waits as long as the server asks
/// and tries again; anything else that fails throws.
Future<Object?> fetchObv(String path) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    for (var attempt = 0;; attempt++) {
      final req = await client
          .getUrl(Uri.parse('${ObvLoader.site}$path'))
          .timeout(const Duration(seconds: 20));
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final res = await req.close().timeout(const Duration(seconds: 30));
      final body = await res
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 60));
      if (res.statusCode == 429 && attempt < 6) {
        final wait = int.tryParse(res.headers.value('retry-after') ?? '') ?? 5;
        await Future<void>.delayed(Duration(seconds: wait.clamp(1, 30)));
        continue;
      }
      if (res.statusCode == 404) throw ObvMissing(path);
      if (res.statusCode != 200) {
        throw HttpException('openbesluitvorming.nl gaf ${res.statusCode}',
            uri: req.uri);
      }
      return jsonDecode(body);
    }
  } finally {
    client.close();
  }
}

/// A file from openbesluitvorming.nl or a supplier, for a migration.
Future<({Uint8List bytes, String type})> fetchFile(Uri url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    for (var attempt = 0;; attempt++) {
      final req = await client.getUrl(url).timeout(const Duration(seconds: 20));
      final res = await req.close().timeout(const Duration(seconds: 90));
      final out = BytesBuilder(copy: false);
      await for (final part in res.timeout(const Duration(seconds: 60))) {
        out.add(part);
      }
      final code = res.statusCode;
      if ((code == 429 || code >= 500) && attempt < 3) {
        final wait = int.tryParse(res.headers.value('retry-after') ?? '') ??
            2 << attempt;
        await Future<void>.delayed(Duration(seconds: wait.clamp(1, 30)));
        continue;
      }
      if (code != 200) {
        throw NoFile('${url.host} geeft het bestand niet ($code)');
      }
      return (
        bytes: out.takeBytes(),
        type: '${res.headers.contentType?.mimeType}'
      );
    }
  } finally {
    client.close(force: true);
  }
}

/// Where an agent's council is: its drives and where the data came from.
class _Saved {
  const _Saved(this.drives, this.source, {this.server});
  final CouncilDrives drives;

  /// Where the agenda is loaded from: `null` for the demo Eemdal and for a
  /// council joined with a link.
  final ObvSource? source;

  /// The Atomic server the council lives on: joined with a link from the
  /// clerk, or put there by the clerk ([_NodeAppState._putOnServer]); `null`
  /// for a council on this device only.
  final String? server;
}

enum _Phase { opening, waiting, choose, loading, party, ready, error }

/// On the agent's own drive: which council OpenMeeting opens, as JSON
/// `{council, caucus, me, source?, label?, type?, server?}`. It syncs with the drive,
/// so a device signed in with the same secret opens the same council instead
/// of asking again (and seeding a second one).
const _choiceProp = 'https://openmeeting.nl/ns/properties/openmeetingChoice';

/// The agent's own drive: the initial drive its secret names (the drive a
/// new device gets), else its `personalDrive`.
Future<String?> homeDriveOf(Store store, String? secret, String? agent) async {
  if (secret != null && secret.isNotEmpty) {
    try {
      final t = secret.trim();
      final padded = t.padRight((t.length + 3) ~/ 4 * 4, '=');
      final j = jsonDecode(utf8.decode(base64.decode(padded)));
      // The web app writes `initialDrive`, atomic_lib `initial_drive`.
      final d = j is Map ? (j['initialDrive'] ?? j['initial_drive']) : null;
      if (d is String && d.isNotEmpty) return d;
    } catch (_) {}
  }
  if (agent == null) return null;
  final a = await store.getResourceOrNull(agent);
  return a?.getLink('https://atomicdata.dev/properties/personalDrive');
}

/// Follows who is signed in on [node] and shows their council, the choice of
/// municipality, the loading of one, or the signed-out screen.
class NodeApp extends StatefulWidget {
  const NodeApp({super.key, required this.node, required this.dir});
  final AtomicNode node;
  final Directory dir;

  @override
  State<NodeApp> createState() => _NodeAppState();
}

class _NodeAppState extends State<NodeApp> {
  late String? _agent = widget.node.identity.subject;
  Timer? _poll;
  _Phase _phase = _Phase.opening;
  Council? _council;
  _Saved? _saved;
  ObvProgress _progress = const ObvProgress();
  String _error = '';
  List<String> _parties = const [];
  final _loader = ObvLoader(fetchObv);

  Store get _store => widget.node.store;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
    _poll = Timer.periodic(const Duration(seconds: 1), (_) {
      final now = widget.node.identity.subject;
      if (now != _agent) {
        _agent = now;
        unawaited(_open());
      }
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _waitTimer?.cancel();
    _council?.dispose();
    super.dispose();
  }

  File _file(String agent) {
    final key = agent.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    return File(
        '${widget.dir.path}/openmeeting-${key.substring(key.length > 32 ? key.length - 32 : 0)}.json');
  }

  void _set(_Phase phase, {Council? council}) {
    if (!mounted) return;
    setState(() {
      if (council != null && council != _council) {
        _council?.dispose();
        _council = council;
      }
      _phase = phase;
    });
  }

  static _Saved _savedFrom(Map j) => _Saved(
      CouncilDrives(
          council: j['council'] as String,
          caucus: j['caucus'] as String,
          me: j['me'] as String),
      server: j['server'] as String?,
      j['source'] == null
          ? null
          : ObvSource(
              key: j['source'] as String,
              label: j['label'] as String? ?? '',
              type: j['type'] as String? ?? 'gemeente'));

  Map<String, Object?> _json(String agent, _Saved saved) => {
        'agent': agent,
        'council': saved.drives.council,
        'caucus': saved.drives.caucus,
        'me': saved.drives.me,
        if (saved.server case final s?) 'server': s,
        if (saved.source case final s?) ...{
          'source': s.key,
          'label': s.label,
          'type': s.type
        },
      };

  /// The choice kept on the agent's own drive, if that drive is here.
  Future<(bool, _Saved?)> _synced(String agent) async {
    final home = await homeDriveOf(_store, widget.node.identity.secret, agent);
    if (home == null) return (false, null);
    final d = await _store.getResourceOrNull(home, fresh: true);
    if (d == null) return (false, null);
    final j = d.getJson(_choiceProp);
    return (true, j is Map && j['council'] is String ? _savedFrom(j) : null);
  }

  /// Opens the council remembered for the signed-in agent: on this device,
  /// else on the agent's own drive (chosen on another device). While that
  /// drive or the council is still coming from another device, waits.
  /// Otherwise asks which.
  Future<void> _open() async {
    final agent = _agent;
    _set(_Phase.opening);
    if (agent == null) return;
    try {
      final file = _file(agent);
      _Saved? saved;
      if (file.existsSync()) {
        saved = _savedFrom(
            jsonDecode(file.readAsStringSync()) as Map<String, dynamic>);
      }
      var homeHere = false;
      if (saved == null) {
        final (here, fromHome) = await _synced(agent);
        homeHere = here;
        saved = fromHome;
      }
      if (saved != null) {
        if (saved.server != null) await _follow(saved);
        if (await _store.getResourceOrNull(saved.drives.council) != null) {
          await _remember(agent, saved);
          await _show();
          return;
        }
        // Chosen elsewhere, not synced yet.
        _wait(agent);
        return;
      }
      if (!homeHere && widget.node.driveNeedsSync) {
        _wait(agent);
        return;
      }
      _set(_Phase.choose);
    } catch (e) {
      _fail(e);
    }
  }

  Timer? _waitTimer;

  /// Checks every two seconds whether the choice and the council arrived
  /// from another device.
  void _wait(String agent) {
    _set(_Phase.waiting);
    _waitTimer?.cancel();
    _waitTimer = Timer.periodic(const Duration(seconds: 2), (t) async {
      if (agent != _agent || _phase != _Phase.waiting) {
        t.cancel();
        return;
      }
      final (here, synced) = await _synced(agent);
      final saved = synced ?? _saved;
      if (saved?.server != null) await _follow(saved!);
      if (saved != null &&
          await _store.getResourceOrNull(saved.drives.council) != null) {
        t.cancel();
        await _remember(agent, saved);
        await _show();
      } else if (here && saved == null && !widget.node.driveNeedsSync) {
        t.cancel();
        _set(_Phase.choose);
      }
    });
  }

  void _fail(Object e) {
    debugPrint('[openmeeting] $e');
    _error = '$e';
    _set(_Phase.error);
  }

  /// Keeps [saved] on this device and on the agent's own drive, so other
  /// devices with the same secret open the same council.
  Future<void> _remember(String agent, _Saved saved) async {
    _saved = saved;
    final json = _json(agent, saved);
    _file(agent).writeAsStringSync(jsonEncode(json));
    try {
      final home =
          await homeDriveOf(_store, widget.node.identity.secret, agent);
      if (home == null) return;
      final d = await _store.getResourceOrNull(home);
      if (d == null) return;
      final had = d.getJson(_choiceProp);
      if (had is Map && jsonEncode(had) == jsonEncode(json)) return;
      d.setJson(_choiceProp, json);
      await d.save();
    } catch (e) {
      debugPrint('[openmeeting] keeping the choice on the drive: $e');
    }
  }

  /// Loads the council of [_saved] and shows it, my card linked to my agent.
  Future<void> _show() async {
    final agent = _agent;
    final saved = _saved;
    if (agent == null || saved == null) return;
    _waitTimer?.cancel();
    final me = await _store.getResourceOrNull(saved.drives.me);
    // On this device the card is mine to link; on a server the clerk links
    // it (from the claim of my join link), and my write is refused.
    if (saved.server == null &&
        me != null &&
        me.getLink(OmProp.agent) != agent) {
      me.set(OmProp.agent, LinkValue(agent));
      await me.save();
    }
    final council = Council(_store, saved.drives,
        writing: NodeWriting(widget.node),
        readText: readFileText,
        readsScans: canRecognizeText);
    await council.load();
    // Notifications live in the Inbox of my own drive, which the server
    // writes into (and reads my choices from).
    final home = await homeDriveOf(_store, widget.node.identity.secret, agent);
    if (home != null) {
      final m = Meldingen(_store, home, drives: () => council.followDrives);
      council.meldingen = m;
      unawaited(m
          .load()
          .then((_) => _linkPush(m))
          .catchError((Object e) => debugPrint('[openmeeting] meldingen: $e')));
      if (saved.server case final server?) {
        final calendar =
            OwnCalendar(council, home, origin: server, agent: agent);
        council.ownCalendar = calendar;
        unawaited(calendar.load().catchError(
            (Object e) => debugPrint('[openmeeting] eigen agenda: $e')));
      }
    }
    if (agent != _agent) {
      council.dispose();
      return;
    }
    if (saved.server != null) {
      council.followDrive = _followOne;
      for (final d in council.myDrives) {
        await _followOne(d);
      }
    }
    _loadHistory(agent);
    _loadCalendar(agent);
    viewAsClerk.value = council.isClerk;
    council.server = saved.server;
    if (saved.server != null && council.isClerk) {
      council.publication =
          PublicationKeeper(Publication(council, ping: pingOpenBesluitvorming));
    }
    _set(_Phase.ready, council: council);
    // On a server the documents are the clerk's to write to.
    if (saved.source != null && (saved.server == null || council.isClerk)) {
      unawaited(council.loadImportedText(_loader.text));
    }
  }

  /// The searches of [agent] and the documents they opened, in files of this
  /// device: another account on it has its own.
  void _loadHistory(String agent) {
    final (searches, saveSearches) = _keptList('searches', agent);
    recentSearches.value =
        RecentSearches(initial: searches, save: saveSearches);
    final (docs, saveDocs) = _keptList('recent-docs', agent);
    recentDocs.value = RecentDocs(initial: docs, save: saveDocs);
  }

  /// The list [what] of [agent] as it was, and how to keep a new one.
  (List<String>, void Function(List<String>)) _keptList(
      String what, String agent) {
    final name = agent.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
    final file = File('${widget.dir.path}/$what-$name.json');
    var before = const <String>[];
    try {
      if (file.existsSync()) {
        before = (jsonDecode(file.readAsStringSync()) as List).cast<String>();
      }
    } catch (e) {
      debugPrint('[openmeeting] $what: $e');
    }
    return (
      before,
      (list) {
        try {
          file.writeAsStringSync(jsonEncode(list));
        } catch (e) {
          debugPrint('[openmeeting] $what: $e');
        }
      }
    );
  }

  /// How [agent] looked at the calendar last, as with the searches.
  void _loadCalendar(String agent) {
    final name = agent.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
    final file = File('${widget.dir.path}/calendar-$name.txt');
    CalendarMode? before;
    try {
      if (file.existsSync()) {
        before = CalendarMode.values.asNameMap()[file.readAsStringSync()];
      }
    } catch (e) {
      debugPrint('[openmeeting] calendar: $e');
    }
    calendarMode.value = CalendarChoice(before, (mode) {
      try {
        file.writeAsStringSync(mode?.name ?? '');
      } catch (e) {
        debugPrint('[openmeeting] calendar: $e');
      }
    });
  }

  /// Puts this device's push endpoint in my Inbox, now and when the
  /// distributor gives a new one; the previous one of this device goes.
  Future<void> _linkPush(Meldingen m) async {
    if (!Push.supported) return;
    final file = File('${widget.dir.path}/push-endpoint.txt');
    Future<void> link() async {
      final url = Push.endpoint.value;
      if (url == null || m.isDisposed) return;
      final before = file.existsSync() ? file.readAsStringSync().trim() : '';
      await m.setPushEndpoint(url,
          previous: before.isEmpty || before == url ? null : before,
          device: Platform.operatingSystem);
      file.writeAsStringSync(url);
    }

    void info() {
      if (m.isDisposed) return;
      m.pushInfo.value = switch (Push.state.value) {
        PushState.unsupported => null,
        PushState.off ||
        PushState.registering =>
          'Pushberichten worden aangezet…',
        PushState.on =>
          'Pushberichten staan aan${Push.distributor == null ? '' : ', via ${Push.distributor}'}.',
        PushState.noDistributor =>
          'Voor pushberichten als de app dicht is: installeer ntfy (Play Store of F-Droid) en open OpenMeeting opnieuw.',
        PushState.failed => 'Pushberichten aanzetten lukte niet.',
      };
    }

    Push.state.addListener(info);
    info();
    Push.endpoint.addListener(() => unawaited(link()));
    await Push.start();
    await link();
  }

  Future<String> _myName() async {
    try {
      final name = (await widget.node.identity.profile()).name.trim();
      return name.isEmpty || name == 'Raadslid' ? 'Ik' : name;
    } catch (_) {
      return 'Ik';
    }
  }

  /// Connects to [saved]'s server and follows the council's drives there.
  /// Before the clerk gave this agent access, the server refuses them; the
  /// wait loop asks again.
  Future<void> _follow(_Saved saved) async {
    final server = saved.server!;
    final sync = widget.node.sync;
    if (!sync.status.connected || sync.status.origin != server) {
      try {
        await sync.connect(server);
      } catch (e) {
        debugPrint('[openmeeting] server $server: $e');
        return;
      }
    }
    await _followOne(saved.drives.council);
    await _followOne(saved.drives.caucus);
    await _followOne(saved.drives.me);
  }

  Future<void> _followOne(String drive) async {
    try {
      await widget.node.sync.follow(drive);
    } catch (e) {
      debugPrint('[openmeeting] follow $drive: $e');
    }
  }

  /// A join link from the clerk: connect to its server, accept its invite
  /// there (which puts this agent on the claim under my card), remember the
  /// council and wait until the clerk's app gave me access.
  Future<void> _join(JoinLink link) async {
    final agent = _agent;
    if (agent == null) return;
    _set(_Phase.opening);
    try {
      await widget.node.sync.connect(link.server);
      await widget.node.sharing.acceptInvite(link.invite);
      final saved = _Saved(
          CouncilDrives(
              council: link.council, caucus: link.caucus, me: link.member),
          null,
          server: link.server);
      await _remember(agent, saved);
      await _follow(saved);
      if (await _store.getResourceOrNull(saved.drives.council) != null) {
        await _show();
      } else {
        _wait(agent);
      }
    } catch (e) {
      _fail(e);
    }
  }

  /// A one-use invite for [claim] on the council's server, for two weeks.
  Future<({String server, String invite})?> _invite(String claim) async {
    final server = _saved?.server;
    if (server == null) return null;
    try {
      return (
        server: server,
        invite: widget.node.sharing.inviteLink(server, claim,
            role: ShareRole.write,
            maxUsages: 1,
            expiresAt: DateTime.now().add(const Duration(days: 14))),
      );
    } catch (e) {
      debugPrint('[openmeeting] invite: $e');
      return null;
    }
  }

  /// The clerk puts the council that is on this device only on the server
  /// the node is connected to (the municipality's atomic.place Cloud
  /// Server), so members can be invited. Everything made here waits in the
  /// node's outbox; this sends it, then follows the council's drives there.
  /// Returns what to tell the clerk when it did not work out.
  Future<String?> _putOnServer() async {
    final agent = _agent;
    final saved = _saved;
    if (agent == null || saved == null) return null;
    final sync = widget.node.sync;
    final origin = sync.status.origin;
    if (!sync.status.connected || origin == null) {
      return 'Verbind eerst met de server van je gemeente: open de accountknop, '
          'log in met $omAccountLabelOrHost en kies bij Devices '
          '"Connect by address" met het adres van de server.';
    }
    // A child can reach the server before its parent's genesis is
    // acknowledged; the outbox retries those with backoff.
    var sent = false;
    for (var i = 0; i < 60 && !sent; i++) {
      sent = await sync.pushPending();
      if (!sent) await Future<void>.delayed(const Duration(seconds: 2));
    }
    if (!sent) {
      return 'Nog niet alles staat op ${Uri.parse(origin).host}. Probeer het zo '
          'opnieuw. Lukt het blijvend niet: een Cloud Server neemt alleen nieuwe '
          'drives aan van het account dat eigenaar is. Log dan eerst in met dat '
          'account en laad de gemeente daarna opnieuw.';
    }
    final moved = _Saved(saved.drives, saved.source, server: origin);
    await _remember(agent, moved);
    await _follow(moved);
    _council?.followDrive = _followOne;
    for (final d in _council?.myDrives ?? const <String>[]) {
      await _followOne(d);
    }
    _set(_phase);
    return null;
  }

  /// [source] chosen: the demo when `null`.
  Future<void> _choose(ObvSource? source) async {
    final agent = _agent;
    if (agent == null) return;
    if (source == null) {
      try {
        _set(_Phase.opening);
        final drives = await seedDemo(_store);
        await _remember(agent, _Saved(drives, null));
        await _show();
      } catch (e) {
        _fail(e);
      }
      return;
    }
    await _load(source, into: null);
  }

  Future<void> _load(ObvSource source, {_Saved? into}) async {
    final agent = _agent;
    if (agent == null) return;
    _progress = const ObvProgress();
    _set(_Phase.loading);
    try {
      final result = await _loader.load(
        _store,
        source,
        me: await _myName(),
        into: into?.drives,
        existing: into == null ? null : oriIndex(_council!),
        progress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      await _remember(agent, _Saved(result.drives, source));
      await _show();
      if (into == null) {
        _parties = result.parties;
        _set(_Phase.party);
      }
    } catch (e) {
      _fail(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = AtomicAccountButton(
        node: widget.node,
        accountProvider: Uri.parse(omAccountPortal),
        accountProviderLabel: omAccountLabel,
        accountSession: omAccountSession);
    if (_agent == null) {
      return _Plain(
          child: _Message(text: 'Je bent uitgelogd', account: account));
    }
    final council = _council;
    final saved = _saved;
    switch (_phase) {
      case _Phase.ready when council != null && saved != null:
        return OpenMeetingApp(
          key: ValueKey('$_agent ${saved.drives.council}'),
          council: council,
          account: account,
          source: saved.server != null
              ? 'Op ${Uri.parse(saved.server!).host}'
              : saved.source == null
                  ? 'Demogemeente, offline'
                  : '${saved.source!.label}, van openbesluitvorming.nl',
          invite: saved.server == null ? null : _invite,
          putOnServer: saved.server == null ? _putOnServer : null,
          migration: MigrationAccess(_loader, fetchFile),
          onSwitch: () => _set(_Phase.choose),
          onReload: saved.source == null
              ? null
              : () => _load(saved.source!, into: saved),
          loadText: saved.source == null ? null : _loader.text,
        );
      case _Phase.choose:
        return _Plain(
          child: _Choose(
            loader: _loader,
            account: account,
            onChoose: _choose,
            onJoin: _join,
            onCancel: council == null ? null : () => _set(_Phase.ready),
          ),
        );
      case _Phase.waiting:
        return _Plain(
          child: _Message(
            text: _saved?.server != null
                ? 'Je bent aangemeld bij ${Uri.parse(_saved!.server!).host}. Zodra de griffie je toegang geeft, verschijnt hier je gemeente.'
                : 'Je gegevens komen van je andere apparaat. Zet OpenMeeting daar open, of verbind met de server.',
            account: account,
            actions: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: CircularProgressIndicator(),
              ),
              TextButton(
                  onPressed: () => _set(_Phase.choose),
                  child: const Text('Toch een gemeente kiezen')),
            ],
          ),
        );
      case _Phase.loading:
        return _Plain(child: _Loading(progress: _progress));
      case _Phase.party when council != null:
        return _Plain(
          child: _Party(
            parties: _parties,
            onChoose: (party) async {
              await council.setMyParty(party);
              _set(_Phase.ready);
            },
          ),
        );
      case _Phase.error:
        return _Plain(
          child: _Message(
            text: 'Dat lukte niet. Controleer de verbinding.\n$_error',
            account: account,
            actions: [
              FilledButton(
                  onPressed: () => _set(_Phase.choose),
                  child: const Text('Terug')),
            ],
          ),
        );
      default:
        return const _Plain(child: Center(child: CircularProgressIndicator()));
    }
  }
}

/// A bare app around the screens shown before a council is open.
class _Plain extends StatelessWidget {
  const _Plain({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'OpenMeeting',
        debugShowCheckedModeBanner: false,
        theme: omTheme(Brightness.light),
        darkTheme: omTheme(Brightness.dark),
        home: Scaffold(body: SafeArea(child: child)),
      );
}

class _Message extends StatelessWidget {
  const _Message(
      {required this.text, required this.account, this.actions = const []});
  final String text;
  final Widget account;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const OmMark(size: 64),
            const SizedBox(height: 16),
            Text(text,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            account,
            ...actions,
          ]),
        ),
      );
}

/// Which municipality: the offline demo first, then everything
/// openbesluitvorming.nl has, searchable.
class _Choose extends StatefulWidget {
  const _Choose(
      {required this.loader,
      required this.account,
      required this.onChoose,
      required this.onJoin,
      this.onCancel});
  final ObvLoader loader;
  final Widget account;
  final void Function(ObvSource?) onChoose;
  final void Function(JoinLink) onJoin;
  final VoidCallback? onCancel;
  @override
  State<_Choose> createState() => _ChooseState();
}

class _ChooseState extends State<_Choose> {
  late Future<List<ObvSource>> _sources = widget.loader.sources();
  final _q = TextEditingController();

  /// Asks for the link the clerk sent, pasted as is.
  Future<void> _askLink() async {
    final text = TextEditingController();
    String? error;
    final link = await showDialog<JoinLink>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Uitnodiging openen'),
          content: TextField(
            controller: text,
            autofocus: true,
            minLines: 2,
            maxLines: 5,
            decoration: InputDecoration(
                hintText: 'Plak hier de link uit het bericht van de griffie',
                errorText: error),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Annuleren')),
            FilledButton(
              onPressed: () {
                final l = JoinLink.parse(text.text);
                if (l == null) {
                  setState(() => error =
                      'Dat is geen OpenMeeting-uitnodiging. Plak de hele link.');
                  return;
                }
                Navigator.pop(context, l);
              },
              child: const Text('Openen'),
            ),
          ],
        ),
      ),
    );
    text.dispose();
    if (link != null) widget.onJoin(link);
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
        child: Row(children: [
          if (widget.onCancel != null)
            IconButton(
                onPressed: widget.onCancel, icon: const Icon(Icons.arrow_back)),
          Expanded(
              child: Text('Kies je gemeente',
                  style: Theme.of(context).textTheme.headlineSmall)),
          widget.account,
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: TextField(
          controller: _q,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Gemeente, provincie of waterschap'),
        ),
      ),
      Expanded(
        child: FutureBuilder<List<ObvSource>>(
          future: _sources,
          builder: (context, snap) {
            final q = _q.text.trim().toLowerCase();
            final list = (snap.data ?? const <ObvSource>[])
                .where((s) => q.isEmpty || s.label.toLowerCase().contains(q))
                .toList();
            return ListView(children: [
              if (q.isEmpty)
                ListTile(
                  leading: Icon(Icons.link, color: om.seal),
                  title: const Text('Uitnodiging van de griffie openen'),
                  subtitle: const Text('Je gemeente staat op een server'),
                  onTap: _askLink,
                ),
              if (q.isEmpty || 'eemdal demo'.contains(q))
                ListTile(
                  leading: Icon(Icons.offline_bolt_outlined, color: om.seal),
                  title: const Text('Demogemeente Eemdal (offline)'),
                  subtitle: const Text('Fictief, werkt zonder netwerk'),
                  onTap: () => widget.onChoose(null),
                ),
              const Divider(),
              if (snap.connectionState != ConnectionState.done)
                const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator())),
              if (snap.hasError)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(children: [
                    Text(
                        'De lijst van openbesluitvorming.nl ophalen lukte niet. Controleer de verbinding.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: om.muted)),
                    TextButton(
                      onPressed: () =>
                          setState(() => _sources = widget.loader.sources()),
                      child: const Text('Opnieuw proberen'),
                    ),
                  ]),
                ),
              for (final s in list)
                ListTile(
                  title: Text(s.label),
                  subtitle: Text(s.type),
                  trailing: const Icon(Icons.download_outlined),
                  onTap: () => widget.onChoose(s),
                ),
            ]);
          },
        ),
      ),
      Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
            'Data van openbesluitvorming.nl: vergaderingen van de afgelopen vier weken en alles wat komt.',
            textAlign: TextAlign.center,
            style: TextStyle(color: om.muted, fontSize: 12)),
      ),
    ]);
  }
}

class _Loading extends StatelessWidget {
  const _Loading({required this.progress});
  final ObvProgress progress;
  @override
  Widget build(BuildContext context) {
    final p = progress;
    final done = p.meetingsTotal == 0 ? null : p.meetings / p.meetingsTotal;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const OmMark(size: 56),
          const SizedBox(height: 24),
          LinearProgressIndicator(value: done),
          const SizedBox(height: 16),
          Text(
            p.meetingsTotal == 0
                ? 'Vergaderingen zoeken…'
                : '${p.meetings} van ${p.meetingsTotal} vergaderingen geladen',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text('${p.documents} stukken, ${p.motions} moties met stemmingen',
              style: TextStyle(color: context.om.muted)),
        ]),
      ),
    );
  }
}

/// My caucus, from the parties in the votes.
class _Party extends StatelessWidget {
  const _Party({required this.parties, required this.onChoose});
  final List<String> parties;
  final void Function(String) onChoose;
  @override
  Widget build(BuildContext context) =>
      ListView(padding: const EdgeInsets.all(16), children: [
        Text('Van welke fractie ben je?',
            style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 4),
        Text('Opmerkingen bij stukken deel je alleen met je fractie.',
            style: TextStyle(color: context.om.muted)),
        const SizedBox(height: 12),
        for (final p in parties)
          ListTile(title: Text(p), onTap: () => onChoose(p)),
        ListTile(
            title: const Text('Mijn fractie'),
            subtitle: const Text('Geen van deze'),
            onTap: () => onChoose('Mijn fractie')),
      ]);
}

/// Documents written together on this node's own store: made with their
/// template text, and edited in the web editor through `embedCall`.
class NodeWriting implements CoWriting {
  NodeWriting(this.node);
  final AtomicNode node;

  @override
  Future<String> createDocument(String parent, String name, String text) =>
      node.createDocument(parent: parent, name: name, text: text);

  @override
  Future<String> createDocumentFrom(
          String parent, String name, String source) =>
      node.createDocumentFrom(parent: parent, name: name, source: source);

  @override
  Future<String> embedCall(String method, String argsJson) =>
      node.embedCall(method, argsJson);
}
