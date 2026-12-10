import 'package:atomic_embed/atomic_embed.dart';
import 'package:atomic_store/atomic_store.dart';
import 'package:atomic_store/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/ui/app.dart';
import 'package:openmeeting/ui/common.dart';
import 'package:openmeeting/ui/call/call.dart';
import 'package:openmeeting/ui/meeting_screen.dart';
import 'package:openmeeting/ui/role.dart';
import 'package:openmeeting/ui/theme.dart';

class _Writing implements CoWriting {
  final calls = <String>[];
  @override
  Future<String> createDocument(String p, String n, String t) =>
      throw UnimplementedError();
  @override
  Future<String> createDocumentFrom(String p, String n, String s) =>
      throw UnimplementedError();
  @override
  Future<String> embedCall(String method, String argsJson) async {
    calls.add(method);
    return 'null';
  }
}

/// A call page that needs no web view.
class _Page implements WarmPage {
  _Page(this.url);
  final Uri url;
  bool released = false;
  @override
  bool get isReady => true;
  @override
  Future<void> get whenReady async {}
  @override
  set onMessage(void Function(String)? handler) {}
  @override
  set onLoaded(VoidCallback? handler) {}
  @override
  Future<void> runJavaScript(String script) async {}
  @override
  Future<Object> runJavaScriptReturningResult(String script) async => false;
  @override
  Widget build() => const Center(child: Text('het gesprek'));
  @override
  void release() => released = true;
}

void main() {
  late InMemoryBackend backend;
  late Council c;
  final pages = <_Page>[];

  setUpAll(() => initializeDateFormatting('nl'));

  setUp(() async {
    backend = InMemoryBackend();
    final store = Store(backend: backend);
    final drives = await seedDemo(store, now: DateTime(2026, 10, 30, 15));
    backend.agent = drives.me;
    c = Council(store, drives, writing: _Writing());
    await c.load();
    pages.clear();
    MeetingCall.pageFactory = (url, send) async {
      final p = _Page(url);
      pages.add(p);
      return p;
    };
  });

  tearDown(() {
    MeetingCall.pageFactory = null;
    c.dispose();
    backend.dispose();
  });

  Future<void> open(WidgetTester tester, String meeting) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(CouncilScope(
      council: c,
      child: AppConfig(
        demo: true,
        child: RoleScope(
          child: MaterialApp(
            theme: omTheme(Brightness.light),
            locale: const Locale('nl'),
            supportedLocales: const [Locale('nl')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) =>
                CallScope(writing: c.writing, child: child!),
            home: MeetingScreen(meeting: meeting),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('Deelnemen opens the meeting\'s call over the app',
      (tester) async {
    final m = c.myMeetings.firstWhere((m) => m.name == 'Commissie Ruimte');
    await open(tester, m.subject);

    await tester.tap(find.text('Deelnemen'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(pages, hasLength(1));
    expect(pages.single.url.queryParameters['call'], m.subject);
    expect(find.text('het gesprek'), findsOneWidget);

    // Leaving drops the page.
    await tester.tap(find.byKey(const ValueKey('meeting-call-leave')));
    await tester.pump();
    expect(pages.single.released, isTrue);
    expect(find.text('het gesprek'), findsNothing);
    // The screens behind it are not disturbed (the overlay's own frames
    // settle).
    await tester.pumpAndSettle();
  });

  testWidgets('a geheim gremium has no call yet', (tester) async {
    final m = c.myMeetings.firstWhere((m) => m.name == 'Commissie Stiekem');
    await open(tester, m.subject);
    expect(find.text('Deelnemen'), findsNothing);
  });

  testWidgets('a besloten fractievergadering has no call yet',
      (tester) async {
    final m = c.myMeetings.firstWhere(
        (m) => c.gremium(m.gremium)?.kind == GremiumKind.fractie);
    await open(tester, m.subject);
    expect(find.text('Deelnemen'), findsNothing);
  });
}
