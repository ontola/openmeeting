import 'dart:async';
import 'dart:convert';

import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync_flutter/atomic_sync_flutter.dart';
import 'package:atomic_sync_web/atomic_sync_web.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:web/web.dart' as web;

import 'account.dart';
import 'boot_demo.dart' as demo;
import 'data/choice.dart';
import 'data/council.dart';
import 'data/file_text.dart';
import 'data/join.dart';
import 'data/ns.dart';
import 'data/meldingen.dart';
import 'data/recent_docs.dart';
import 'data/recent_searches.dart';
import 'data/rights.dart';
import 'data/seed.dart';
import 'ui/app.dart';
import 'ui/calendar_view.dart';
import 'ui/role.dart';
import 'ui/sign_in.dart';
import 'ui/start.dart';

/// Whether this web build is the app you sign in to, not the demo.
const _signedInApp = bool.fromEnvironment('OM_WEB');

/// The council's server, for a web app of one municipality: members then only
/// sign in. Without it they open the link of the clerk or of their app.
const _server = String.fromEnvironment('OM_SERVER');

/// A browser: the demo municipality in memory, or with
/// `--dart-define=OM_WEB=true` the council on its server. Nothing of the
/// council is kept in the browser, only who is signed in and which council.
Future<void> boot([List<String> args = const []]) async {
  if (!_signedInApp) return demo.boot(args);
  // Flutter waits for a screen reader to find a hidden button before it makes
  // the page readable. Always on, it is there at once.
  SemanticsBinding.instance.ensureSemantics();
  // Read before the app's own navigation replaces it.
  final link = JoinLink.parse(Uri.base.toString());
  final node = await AtomicWeb.open(script: 'atomic/atomic_web.js');
  // How the account's page names who asks to sign in.
  node.peers.deviceName = 'OpenMeeting';
  runApp(WebApp(node: node, link: link));
}

/// Per agent, in this browser. Signing out removes it.
class _Kept {
  _Kept(this.agent);
  final String agent;

  String _key(String what) => 'openmeeting:$agent:$what';

  Object? read(String what) {
    try {
      final text = web.window.localStorage.getItem(_key(what));
      return text == null ? null : jsonDecode(text);
    } catch (e) {
      debugPrint('[openmeeting] $what: $e');
      return null;
    }
  }

  void write(String what, Object? value) {
    try {
      web.window.localStorage.setItem(_key(what), jsonEncode(value));
    } catch (e) {
      debugPrint('[openmeeting] $what: $e');
    }
  }

  void clear() {
    for (final what in ['choice', 'searches', 'recent-docs', 'calendar']) {
      web.window.localStorage.removeItem(_key(what));
    }
  }
}

enum _Phase { busy, signIn, find, empty, making, made, trying, waiting, ready, error }

/// Signs in, finds the council of who signed in and shows it.
class WebApp extends StatefulWidget {
  const WebApp({super.key, required this.node, this.link});
  final WebNode node;

  /// The council the page was opened for.
  final JoinLink? link;

  @override
  State<WebApp> createState() => _WebAppState();
}

class _WebAppState extends State<WebApp> {
  late String? _agent = widget.node.identity.subject;
  late JoinLink? _link = widget.link;
  late final Timer _poll;
  Timer? _again;
  _Phase _phase = _Phase.busy;
  CouncilChoice? _choice;
  Council? _council;
  String _error = '';

  /// The server without a council for me, where I can start a test one.
  String? _emptyServer;

  WebNode get _node => widget.node;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
    // The account panel signs in and out by itself.
    _poll = Timer.periodic(const Duration(seconds: 1), (_) {
      final now = _node.identity.subject;
      if (now == _agent) return;
      if (_agent case final before? when now == null) _Kept(before).clear();
      _agent = now;
      _choice = null;
      unawaited(_open());
    });
  }

  @override
  void dispose() {
    _poll.cancel();
    _again?.cancel();
    _council?.dispose();
    super.dispose();
  }

  void _set(_Phase phase, {Council? council}) {
    if (!mounted) return;
    setState(() {
      _phase = phase;
      if (council != _council) _council?.dispose();
      _council = council;
    });
  }

  void _fail(Object e) {
    debugPrint('[openmeeting] $e');
    _error = e is StoreException ? e.message : '$e';
    _set(_Phase.error);
  }

  Future<void> _open() async {
    _again?.cancel();
    final agent = _agent;
    if (agent == null) return _set(_Phase.signIn);
    _set(_Phase.busy);
    try {
      if (_link case final link?) return await _join(agent, link);
      final kept = CouncilChoice.fromJson(_Kept(agent).read('choice'));
      if (kept?.server != null) return await _enter(agent, kept!);
      if (_server.isNotEmpty) return await _find(agent, _server);
      _set(_Phase.find);
    } catch (e) {
      if (agent == _agent) _fail(e);
    }
  }

  /// Opens the link of the clerk, or one that only says where the council is.
  Future<void> _join(String agent, JoinLink link) async {
    final choice = CouncilChoice(
        CouncilDrives(
            council: link.council, caucus: link.caucus, me: link.member),
        null,
        server: link.server);
    await _node.sync.connect(link.server);
    // An invite works once: who opens the link again has access by now.
    if (link.invite case final invite? when !await _follow(link.council)) {
      await _node.sharing.acceptInvite(invite);
    }
    _link = null;
    await _enter(agent, choice);
  }

  /// The council that the agent's own drive on [server] names.
  Future<void> _find(String agent, String server) async {
    await _node.sync.connect(server);
    final home = await _home();
    final choice = home == null ? null : CouncilChoice.of(home);
    if (agent != _agent) return;
    if (choice == null) {
      _emptyServer = server;
      return _set(_Phase.empty);
    }
    await _enter(
        agent, CouncilChoice(choice.drives, choice.source, server: server));
  }

  /// The agent's own drive, when this server has it.
  Future<Resource?> _home() async {
    final home = _node.identity.homeDrive;
    if (home == null || !await _follow(home)) return null;
    return _node.store.getResourceOrNull(home);
  }

  Future<bool> _follow(String drive) async {
    try {
      await _node.sync.follow(drive);
      return true;
    } on StoreException catch (e) {
      if (e.kind == StoreErrorKind.network) rethrow;
      return false;
    }
  }

  /// Follows the council's drives and shows it, or waits until the clerk
  /// gave access.
  Future<void> _enter(String agent, CouncilChoice choice) async {
    _choice = choice;
    _Kept(agent).write('choice', choice.toJson(agent));
    final sync = _node.sync;
    if (!sync.status.connected || sync.status.origin != choice.server) {
      await sync.connect(choice.server!);
    }
    if (!await _follow(choice.drives.council)) {
      if (agent != _agent) return;
      _set(_Phase.waiting);
      _again = Timer(const Duration(seconds: 5), () async {
        try {
          if (agent == _agent) await _enter(agent, choice);
        } catch (e) {
          if (agent == _agent) _fail(e);
        }
      });
      return;
    }
    await _follow(choice.drives.caucus);

    final council = Council(_node.store, choice.drives, readText: readFileText);
    await council.load();
    council.followDrive = _follow;
    for (final d in council.myDrives) {
      await _follow(d);
    }
    if (agent != _agent) return council.dispose();

    final home = await _home();
    if (home != null) {
      final m = Meldingen(_node.store, home.subject,
          drives: () => council.followDrives);
      council.meldingen = m;
      unawaited(m
          .load()
          .catchError((Object e) => debugPrint('[openmeeting] meldingen: $e')));
      unawaited(choice
          .keepOn(home, agent)
          .catchError((Object e) => debugPrint('[openmeeting] choice: $e')));
    }
    if (agent != _agent) return council.dispose();
    _history(agent);
    viewAsClerk.value = council.isClerk;
    _set(_Phase.ready, council: council);
  }

  void _history(String agent) {
    final kept = _Kept(agent);
    List<String> list(String what) => switch (kept.read(what)) {
          final List l => l.whereType<String>().toList(),
          _ => const [],
        };
    recentSearches.value = RecentSearches(
        initial: list('searches'), save: (l) => kept.write('searches', l));
    recentDocs.value = RecentDocs(
        initial: list('recent-docs'),
        save: (l) => kept.write('recent-docs', l));
    calendarMode.value = CalendarChoice(
        CalendarMode.values.asNameMap()[kept.read('calendar')],
        (mode) => kept.write('calendar', mode?.name));
  }

  Future<({String server, String invite})?> _invite(String claim) async {
    final server = _choice?.server;
    if (server == null) return null;
    try {
      return (
        server: server,
        invite: await _node.sharing.createInviteLink(server, claim,
            role: ShareRole.write,
            maxUsages: 1,
            expiresAt: DateTime.now().add(const Duration(days: 14))),
      );
    } on StoreException catch (e) {
      debugPrint('[openmeeting] invite: $e');
      return null;
    }
  }

  /// What the clerk or the person's own app gave: a link, or the address of
  /// the server.
  void _given(String text) {
    final link = JoinLink.parse(text);
    if (link != null) {
      _link = link;
      unawaited(_open());
      return;
    }
    final agent = _agent;
    if (agent == null) return;
    _set(_Phase.busy);
    final address = text.trim();
    unawaited(_find(agent, address.contains('://') ? address : 'https://$address')
        .catchError((Object e) => _fail(e)));
  }

  /// The demo municipality in memory, for a look around without a server.
  Future<void> _try() async {
    final agent = _agent;
    _set(_Phase.busy);
    try {
      final council = await demo.demoCouncil();
      if (agent != _agent) return council.dispose();
      viewAsClerk.value = false;
      _set(_Phase.trying, council: council);
    } catch (e) {
      if (agent == _agent) _fail(e);
    }
  }

  /// Puts the demo municipality on [server], with me as its clerk. Refused by
  /// a server that takes no drives from me.
  Future<void> _start(String server) async {
    final agent = _agent;
    if (agent == null) return;
    _set(_Phase.making);
    try {
      final store = _node.store;
      final drives = await seedDemo(store);
      final me = await store.getResource(drives.me);
      me.set(OmProp.agent, LinkValue(agent));
      me.set(OmProp.access,
          storedAccess({MemberAccess.griffie, MemberAccess.raadslid}));
      await me.save();
      if (agent != _agent) return;
      _choice = CouncilChoice(drives, null, server: server);
      _Kept(agent).write('choice', _choice!.toJson(agent));
      _set(_Phase.made);
    } catch (e) {
      if (agent == _agent) _fail(e);
    }
  }

  /// Opens the council in another browser, for who has access already.
  String _address(CouncilChoice choice) => JoinLink(
          server: choice.server!,
          council: choice.drives.council,
          caucus: choice.drives.caucus,
          member: choice.drives.me)
      .encodeWeb(Uri.base.removeFragment().toString());

  void _forget() {
    if (_agent case final agent?) _Kept(agent).clear();
    _again?.cancel();
    _choice = null;
    _link = null;
    _set(_Phase.find);
  }

  AtomicNodeSettings get _settings => AtomicNodeSettings(_node,
      accountProvider: Uri.parse(omAccountPortal),
      accountProviderLabel: omAccountLabel,
      accountSession: omAccountSession,
      openUrl: (url) async =>
          _approval = web.window.open(url.toString(), '_blank'));

  /// The tab where the account approves the sign-in.
  web.Window? _approval;

  /// Signs in with the account, and closes its tab when that is done: the
  /// person is then back here. A page that cut itself loose stays open and
  /// says to go back.
  Future<String?> _withAccount(BuildContext context) async {
    try {
      return await _settings.signInWithAccount!(context);
    } finally {
      _approval?.close();
      _approval = null;
      web.window.focus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = AtomicAccountButton(
        node: _node,
        accountProvider: Uri.parse(omAccountPortal),
        accountProviderLabel: omAccountLabel,
        accountSession: omAccountSession);
    final council = _council;
    final host = switch (_choice?.server ?? _link?.server) {
      final s? => Uri.parse(s).host,
      null => null,
    };
    return switch (_phase) {
      _Phase.ready when council != null => OpenMeetingApp(
          key: ValueKey('$_agent ${council.drives.council}'),
          council: council,
          account: account,
          source: 'Op $host',
          invite: _invite,
          webApp: Uri.base.removeFragment().toString(),
          onSwitch: _forget),
      _Phase.signIn => StartPage(
          child: SignInPage(
              account: omAccountLabelOrHost,
              withAccount: _withAccount,
              withSecret: _settings.signInWithSecret!,
              host: host,
              onDone: () {
                _agent = _node.identity.subject;
                unawaited(_open());
              })),
      _Phase.find =>
        StartPage(
            child: FindCouncil(
                account: account,
                onGiven: _given,
                onTry: () => unawaited(_try()))),
      _Phase.trying when council != null => OpenMeetingApp(
          key: ValueKey('demo ${council.drives.council}'),
          council: council,
          account: account,
          source: 'Testgemeente, wordt niet bewaard',
          onSwitch: _forget),
      _Phase.empty => StartPage(
          child: StartMessage(
              text: 'Op ${Uri.parse(_emptyServer!).host} is nog geen gemeente '
                  'voor jou.',
              account: account,
              actions: [
              const SizedBox(height: 8),
              // The server of one municipality is no place for a test.
              if (_server.isEmpty) ...[
                const Text(
                    'Beheer je deze server? Dan kun je er een testgemeente met '
                    'fictieve gegevens op zetten. Jij wordt de griffie.',
                    textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(
                    onPressed: () => unawaited(_start(_emptyServer!)),
                    child: const Text('Testgemeente aanmaken')),
                const SizedBox(height: 8),
              ],
              TextButton(onPressed: _forget, child: const Text('Terug')),
            ])),
      _Phase.making => StartPage(
          child: StartMessage(
              text: 'De testgemeente wordt aangemaakt. Laat deze pagina open.',
              account: account,
              actions: const [
              Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(
                      semanticsLabel: 'Bezig met aanmaken')),
            ])),
      _Phase.made => StartPage(
          child: CouncilMade(
              address: _address(_choice!), onOpen: () => unawaited(_open()))),
      _Phase.waiting => StartPage(
          child: StartMessage(
              text: 'Je bent aangemeld bij $host. Zodra de griffie je toegang '
                  'geeft, verschijnt hier je gemeente.',
              account: account,
              actions: [
              const Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator()),
              TextButton(
                  onPressed: _forget,
                  child: const Text('Een andere gemeente openen')),
            ])),
      _Phase.error => StartPage(
          child: StartMessage(
              text: 'Dat lukte niet.\n$_error',
              account: account,
              actions: [
              FilledButton(
                  onPressed: () => unawaited(_open()),
                  child: const Text('Opnieuw proberen')),
              TextButton(
                  onPressed: _forget,
                  child: const Text('Een andere gemeente openen')),
            ])),
      _ => const StartPage(
          child: Center(
              child:
                  CircularProgressIndicator(semanticsLabel: 'Bezig met laden'))),
    };
  }
}
