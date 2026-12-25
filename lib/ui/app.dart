import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'package:atomic_sync/atomic_sync.dart' show InboxItem;

import '../data/council.dart';
import '../data/meldingen.dart';
import 'call/call.dart';
import 'common.dart';
import 'document_screen.dart';
import 'drafts_screen.dart';
import 'feedback.dart';
import 'focus_ring.dart';
import 'role.dart';
import 'remarks.dart';
import 'search_screen.dart';
import 'meeting_screen.dart';
import 'picture.dart';
import 'side_bar.dart';
import 'theme.dart';
import 'migration_screen.dart' show MigrationAccess;
import 'week_screen.dart';

class OpenMeetingApp extends StatelessWidget {
  const OpenMeetingApp(
      {super.key,
      required this.council,
      this.demo = true,
      this.account,
      this.source,
      this.onSwitch,
      this.onReload,
      this.loadText,
      this.invite,
      this.webApp,
      this.putOnServer,
      this.migration});

  final Council council;

  /// The demo municipality: shows the clerk (griffie) controls for votes.
  final bool demo;

  /// The account button of the Atomic node (sign in, sign out, workspaces,
  /// devices, server), shown in the header; none on the web demo.
  final Widget? account;

  /// Where the data comes from, such as "Houten, van openbesluitvorming.nl".
  final String? source;

  /// Choose another municipality, and load this one again from its source.
  final VoidCallback? onSwitch;
  final VoidCallback? onReload;

  /// Fetches the text of a document by its ORI id.
  final Future<String> Function(String oriId)? loadText;

  /// Makes a one-use invite for a claim on the council's server; none when
  /// the council is not on a server.
  final InviteMaker? invite;

  /// Where the web app is, for an invite that opens in a browser; without it
  /// the link opens the app on a device.
  final String? webApp;

  /// Puts a council that is on this device only on the connected server;
  /// returns what to tell the clerk when that did not work out. None when
  /// the council is on a server already, and on the web demo.
  final Future<String?> Function()? putOnServer;

  /// Reaches the web and the disk for a migration out of another system; none
  /// on the web demo.
  final MigrationAccess? migration;

  @override
  Widget build(BuildContext context) {
    return CouncilScope(
      council: council,
      child: AppConfig(
        demo: demo,
        account: account,
        source: source,
        onSwitch: onSwitch,
        onReload: onReload,
        loadText: loadText,
        invite: invite,
        webApp: webApp,
        putOnServer: putOnServer,
        migration: migration,
        child: RoleScope(
          child: _Branded(
              council: council,
              builder: (light, dark) => MaterialApp(
                    title: 'OpenMeeting',
                    debugShowCheckedModeBanner: false,
                    theme: light,
                    darkTheme: dark,
                    locale: const Locale('nl'),
                    supportedLocales: const [Locale('nl')],
                    localizationsDelegates:
                        GlobalMaterialLocalizations.delegates,
                    builder: (context, child) =>
                        AnnotatedRegion<SystemUiOverlayStyle>(
                      value: systemBars(Theme.of(context).brightness),
                      child: CallScope(
                          writing: council.writing,
                          child:
                              FocusRing(color: context.om.seal, child: child!)),
                    ),
                    home: const HomeShell(),
                  )),
        ),
      ),
    );
  }
}

/// Builds with the themes in the council's colour, again when that changes.
class _Branded extends StatefulWidget {
  const _Branded({required this.council, required this.builder});
  final Council council;
  final Widget Function(ThemeData light, ThemeData dark) builder;

  @override
  State<_Branded> createState() => _BrandedState();
}

class _BrandedState extends State<_Branded> {
  int? _brand;
  late ThemeData _light, _dark;

  @override
  void initState() {
    super.initState();
    widget.council.addListener(_look);
    _make();
  }

  @override
  void didUpdateWidget(_Branded old) {
    super.didUpdateWidget(old);
    if (old.council == widget.council) return;
    old.council.removeListener(_look);
    widget.council.addListener(_look);
    _make();
  }

  @override
  void dispose() {
    widget.council.removeListener(_look);
    super.dispose();
  }

  void _look() {
    if (widget.council.brandColor != _brand) setState(_make);
  }

  void _make() {
    _brand = widget.council.brandColor;
    _light = omTheme(Brightness.light, brand: _brand);
    _dark = omTheme(Brightness.dark, brand: _brand);
  }

  @override
  Widget build(BuildContext context) => widget.builder(_light, _dark);
}

/// Makes an invite link for [claim] on the council's server, or null when
/// that did not work out.
typedef InviteMaker = Future<({String server, String invite})?> Function(
    String claim);

class AppConfig extends InheritedWidget {
  const AppConfig(
      {super.key,
      required this.demo,
      this.account,
      this.source,
      this.onSwitch,
      this.onReload,
      this.loadText,
      this.invite,
      this.webApp,
      this.putOnServer,
      this.migration,
      required super.child});
  final bool demo;
  final Widget? account;
  final String? source;
  final VoidCallback? onSwitch;
  final VoidCallback? onReload;
  final Future<String> Function(String oriId)? loadText;
  final InviteMaker? invite;
  final String? webApp;
  final Future<String?> Function()? putOnServer;
  final MigrationAccess? migration;

  static AppConfig of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppConfig>()!;

  @override
  bool updateShouldNotify(AppConfig old) =>
      demo != old.demo ||
      account != old.account ||
      source != old.source ||
      onSwitch != old.onSwitch ||
      (invite == null) != (old.invite == null) ||
      (putOnServer == null) != (old.putOnServer == null);
}

/// True while a screen fills the whole window (a video in full screen): the
/// navigation on the left steps aside.
final immersive = ValueNotifier<bool>(false);

/// The tabs: the meetings, search, the caucus's documents and what is for me.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  /// A new one each time search is left, so it opens fresh.
  int _searchRun = 0;

  /// On a wide screen every tab has its own navigator, so what opens from a
  /// tab (a meeting, a document, a recording) opens beside the navigation,
  /// and each tab keeps its place when you switch.
  final _navs = List.generate(4, (_) => GlobalKey<NavigatorState>());
  late final _observers = List.generate(4, (_) => _Changes(_changed));

  /// The navigation on a wide screen: while nothing in particular has
  /// focus (at the start, or after a click on empty space), Tab begins
  /// here and not somewhere inside the page.
  final _rail = FocusNode(debugLabel: 'rail', skipTraversal: true);

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    final first = _rail.traversalDescendants.firstOrNull;
    if (e is KeyDownEvent &&
        e.logicalKey == LogicalKeyboardKey.tab &&
        !HardwareKeyboard.instance.isShiftPressed &&
        FocusManager.instance.primaryFocus is FocusScopeNode &&
        first != null) {
      first.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _rail.dispose();
    _meldingen?.removeListener(_changed);
    unawaited(_arrivals?.cancel());
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  bool get _deeper => _navs[_tab].currentState?.canPop() ?? false;

  /// The notifications of the member signed in, followed for the badge and
  /// for a message when one arrives while the app is open.
  Meldingen? _meldingen;
  StreamSubscription<InboxItem>? _arrivals;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final m = context.council.meldingen;
    if (m == _meldingen) return;
    _meldingen?.removeListener(_changed);
    unawaited(_arrivals?.cancel());
    _meldingen = m;
    m?.addListener(_changed);
    _arrivals = m?.arrivals.listen(_arrived);
  }

  void _arrived(InboxItem item) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      content: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      action: SnackBarAction(label: 'Bekijken', onPressed: () => _select(3)),
    ));
  }

  /// The tabs; Voor jou carries the number of unread notifications plus the
  /// mentions and answers of the last week.
  List<NavigationDestination> _tabs(int forMe) => [
        const NavigationDestination(
            icon: Icon(Icons.view_agenda_outlined),
            selectedIcon: Icon(Icons.view_agenda),
            label: 'Vergaderingen'),
        const NavigationDestination(icon: Icon(Icons.search), label: 'Zoeken'),
        const NavigationDestination(
            icon: Icon(Icons.edit_document),
            selectedIcon: Icon(Icons.edit_document),
            label: 'Documenten'),
        NavigationDestination(
            icon: Badge(
                isLabelVisible: forMe > 0,
                label: Text('$forMe'),
                child: const Icon(Icons.notifications_outlined)),
            selectedIcon: Badge(
                isLabelVisible: forMe > 0,
                label: Text('$forMe'),
                child: const Icon(Icons.notifications)),
            label: 'Voor jou'),
      ];

  void _select(int i) {
    // The current tab again goes back to its start.
    if (i == _tab) _navs[i].currentState?.popUntil((r) => r.isFirst);
    setState(() {
      // Leaving search clears it: the next visit starts with an empty bar.
      if (_tab == 1 && i != 1) _searchRun++;
      _tab = i;
    });
    if (i == 1) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => searchFocus.requestFocus());
    } else {
      searchFocus.unfocus();
    }
  }

  /// Opens [page] of [subject] from the side bar, on top of the current tab.
  /// One opened from there before makes place, so going back leads to where
  /// you were and not through every shortcut.
  void _shortcut(String subject, Widget page) {
    final nav = _navs[_tab].currentState;
    if (nav == null) return;
    late RouteSettings top;
    nav.popUntil((r) {
      top = r.settings;
      return true;
    });
    if (top.name == 'shortcut' && top.arguments == subject) return;
    final route = MaterialPageRoute<void>(
        settings: RouteSettings(name: 'shortcut', arguments: subject),
        builder: (_) => page);
    top.name == 'shortcut'
        ? unawaited(nav.pushReplacement(route))
        : unawaited(nav.push(route));
  }

  void _openMeeting(String meeting) {
    if (_tab != 0) _select(0);
    _shortcut(meeting, MeetingScreen(meeting: meeting));
  }

  void _openDoc(String doc) =>
      _shortcut(doc, RememberOpened(doc: doc, child: DocumentScreen(doc: doc)));

  @override
  Widget build(BuildContext context) {
    final council = context.council;
    if (!council.loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 900;
    final account = AppConfig.of(context).account;
    final week = DateTime.now().subtract(const Duration(days: 7));
    final tabs = _tabs(council.forMe.where((r) => r.at.isAfter(week)).length +
        (council.meldingen?.unread ?? 0));
    final screens = <Widget>[
      const WeekScreen(),
      SearchScreen(key: ValueKey(_searchRun)),
      const DraftsScreen(),
      const ForMeScreen(),
    ];
    final body = PopScope(
      // Back goes up in the tab first, then on another tab to the meetings.
      canPop: _tab == 0 && !(wide && _deeper),
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        if (wide && _deeper) {
          unawaited(_navs[_tab].currentState!.maybePop());
        } else {
          _select(0);
        }
      },
      child: IndexedStack(index: _tab, children: [
        for (var i = 0; i < screens.length; i++)
          wide
              // A container of its own, so a pushed page hides only the
              // pages under it from screen readers, not the navigation.
              ? Semantics(
                  container: true,
                  explicitChildNodes: true,
                  child: Navigator(
                    key: _navs[i],
                    observers: [_observers[i]],
                    onGenerateRoute: (_) =>
                        MaterialPageRoute<void>(builder: (_) => screens[i]),
                  ),
                )
              : screens[i],
      ]),
    );
    if (wide) {
      // Tab goes through the navigation first, then the page.
      return Scaffold(
        body: Focus(
          skipTraversal: true,
          onKeyEvent: _key,
          child: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: Row(children: [
              FocusTraversalOrder(
                order: const NumericFocusOrder(1),
                child: ValueListenableBuilder(
                  valueListenable: immersive,
                  builder: (context, full, rail) => full
                      ? const SizedBox.shrink()
                      : Row(children: [
                          rail!,
                          VerticalDivider(width: 1, color: context.om.line),
                        ]),
                  // Top to bottom, as the destinations stand.
                  child: FocusTraversalGroup(
                    policy: ReadingOrderTraversalPolicy(),
                    child: Focus(
                      focusNode: _rail,
                      child: width >= SideBar.minWindow
                          ? SideBar(
                              tabs: tabs,
                              selected: _tab,
                              onSelect: _select,
                              onMeeting: _openMeeting,
                              onDoc: _openDoc,
                              account: account)
                          : NavigationRail(
                              selectedIndex: _tab,
                              onDestinationSelected: _select,
                              labelType: NavigationRailLabelType.all,
                              backgroundColor: context.om.card,
                              trailing: Expanded(
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: Padding(
                                    padding: const EdgeInsets.only(bottom: 16),
                                    child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          FeedbackButton(
                                              screen: tabs[_tab].label),
                                          if (account != null) ...[
                                            const SizedBox(height: 8),
                                            account,
                                          ],
                                        ]),
                                  ),
                                ),
                              ),
                              leading: const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 16),
                                  child: CouncilMark()),
                              destinations: [
                                for (final t in tabs)
                                  NavigationRailDestination(
                                      icon: t.icon,
                                      selectedIcon: t.selectedIcon,
                                      label: Text(t.label)),
                              ],
                            ),
                    ),
                  ),
                ),
              ),
              Expanded(
                  child: FocusTraversalOrder(
                      order: const NumericFocusOrder(2),
                      child: FocusTraversalGroup(child: body))),
            ]),
          ),
        ),
      );
    }
    return Scaffold(
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: _select,
        destinations: tabs,
      ),
    );
  }
}

/// Tells the shell when a tab's navigator goes deeper or back up.
class _Changes extends NavigatorObserver {
  _Changes(this.onChange);
  final VoidCallback onChange;
  void _later() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => onChange());
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _later();
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _later();
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _later();
}

/// The app's mark: a speech bubble cut from a seal.
class OmMark extends StatelessWidget {
  const OmMark({super.key, this.size = 36});
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
            color: context.om.seal,
            borderRadius: BorderRadius.circular(size * 0.3)),
        child:
            Icon(Icons.forum_rounded, color: Colors.white, size: size * 0.58),
      );
}
