// Accessibility checks (WCAG 2.2 AA, as far as a widget test can see):
// text contrast, tap target sizes and labelled tap targets, on the main
// screens at phone and desktop width, light and dark.
import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/ui/app.dart';
import 'package:openmeeting/ui/doc_thumb.dart';
import 'package:openmeeting/ui/focus_ring.dart';
import 'package:openmeeting/ui/meeting_screen.dart';

const _guidelines = <String, AccessibilityGuideline>{
  'contrast': textContrastGuideline,
  'tap size (Android 48dp)': androidTapTargetGuideline,
  'labelled tap target': labeledTapTargetGuideline,
};

void main() {
  late InMemoryBackend backend;
  late Council c;

  setUpAll(() {
    DocThumb.renderPdfs = false;
    return initializeDateFormatting('nl');
  });

  setUp(() async {
    backend = InMemoryBackend();
    final store = Store(backend: backend);
    final drives = await seedDemo(store, now: DateTime.now());
    backend.agent = drives.me;
    c = Council(store, drives);
    await c.load();
  });

  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  Future<List<String>> check(WidgetTester tester, String where) async {
    final found = <String>[];
    for (final MapEntry(:key, :value) in _guidelines.entries) {
      final r = await value.evaluate(tester);
      if (!r.passed) found.add('[$where] $key:\n${r.reason}');
    }
    return found;
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
  }

  Future<void> pumpApp(WidgetTester tester, Size size,
      {Brightness brightness = Brightness.light, double textScale = 1}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(OpenMeetingApp(council: c));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
  }

  /// The main screens, calling [visit] on each.
  Future<void> walk(
      WidgetTester tester, Future<void> Function(String where) visit) async {
    await visit('Vergaderingen');
    await tapText(tester, 'Commissie Ruimte');
    await visit('Vergadering');
    // An agenda item: its own screen on a phone, the pane beside on desktop.
    await tester.tap(find.byType(AgendaRow).at(1));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await visit('Agendapunt');
    while (find.byTooltip('Terug').evaluate().isNotEmpty) {
      await tester.tap(find.byTooltip('Terug').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
    }
    for (final tab in ['Zoeken', 'Documenten', 'Voor jou']) {
      await tapText(tester, tab);
      await visit(tab);
    }
  }

  /// The texts under the focused control, to tell where focus is.
  String focused() {
    final texts = <String>[];
    void visit(Element e) {
      if (e.widget case Text(:final data?)) texts.add(data);
      e.visitChildElements(visit);
    }

    FocusManager.instance.primaryFocus?.context?.visitChildElements(visit);
    return texts.join(' ');
  }

  // WCAG 2.4.3 and 2.4.7: the keyboard goes through the navigation first,
  // then the page from the top, and focus is always visible on screen.
  testWidgets('Tab goes navigation, header, then today', (tester) async {
    await pumpApp(tester, const Size(1280, 800));
    final screen = Offset.zero & const Size(1280, 800);
    final seen = <String>[];
    for (var i = 0; i < 9; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      seen.add(focused());
      final box = FocusManager.instance.primaryFocus!.context!
          .findRenderObject()! as RenderBox;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      expect(screen.intersect(rect).size, rect.size,
          reason: 'step $i (${seen.last}) is off screen: $rect');
      // The ring is drawn around it.
      expect(find.byKey(FocusRing.ring), findsOneWidget);
    }
    expect(seen.take(4).toList(),
        ['Vergaderingen', 'Zoeken', 'Documenten', contains('Voor jou')]);
    // The next meeting and Feedback geven in the side bar, then the header
    // of the meetings, before the list.
    expect(seen[4], contains(c.nextMeeting(DateTime.now())!.name));
    expect(seen[5], 'Feedback geven');
    expect(seen.sublist(7, 9), ['Alles', 'Lijst']);

    // Back to Zoeken; Enter opens it with focus in the search field.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    for (var i = 0; i < 7; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(focused(), 'Zoeken');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(
        find.ancestor(
            of: find.byWidgetPredicate(
                (w) => w is EditableText && w.focusNode.hasPrimaryFocus),
            matching: find.byType(TextField)),
        findsOneWidget);
    // The field shows focus with its own border, not a second ring.
    expect(find.byKey(FocusRing.ring), findsNothing);
    expect(
        tester
            .widget<InputDecorator>(find.ancestor(
                of: find.byWidgetPredicate(
                    (w) => w is EditableText && w.focusNode.hasPrimaryFocus),
                matching: find.byType(InputDecorator)))
            .isFocused,
        isTrue);
    // A button inside the field does get the ring.
    await tester.enterText(find.byType(TextField), 'raad');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byKey(FocusRing.ring), findsOneWidget);
  });

  for (final (name, size) in [
    ('phone', Size(400, 860)),
    ('desktop', Size(1280, 800)),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('main screens meet the guidelines: $name, ${brightness.name}',
          (tester) async {
        final handle = tester.ensureSemantics();
        await pumpApp(tester, size, brightness: brightness);
        final found = <String>[];
        await walk(tester, (where) async {
          found.addAll(await check(tester, where));
        });
        handle.dispose();
        expect(found, isEmpty, reason: found.join('\n\n'));
      });
    }

    // WCAG 1.4.4: text at 200% without losing content (no overflow).
    testWidgets('text at 200% fits: $name', (tester) async {
      await pumpApp(tester, size, textScale: 2);
      final found = <String>[];
      await walk(tester, (where) async {
        final e = tester.takeException();
        if (e != null) found.add('[$where] ${e.toString().split('\n').first}');
      });
      expect(found, isEmpty, reason: found.join('\n'));
    });
  }
}
