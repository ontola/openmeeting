// The PDF reader and the recording with a keyboard and a screen reader:
// what only shows in use, on top of the checks in a11y_screens_test.dart.
import 'dart:ui' show SemanticsActionEvent, Tristate;

import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/ui/app.dart';
import 'package:openmeeting/ui/doc_thumb.dart';
import 'package:openmeeting/ui/document_screen.dart';
import 'package:openmeeting/ui/focus_ring.dart';
import 'package:openmeeting/ui/pdf_screen.dart';
import 'package:openmeeting/ui/recording.dart';
import 'package:pdfrx/pdfrx.dart';

import 'support/a11y.dart';

const _step = Duration(milliseconds: 100);

void main() {
  late InMemoryBackend backend;
  late Council c;
  late FakeVideo video;
  late String pdf;

  setUpAll(() {
    DocThumb.renderPdfs = false;
    return initializeDateFormatting('nl');
  });

  setUp(() async {
    FakePdf.install();
    video = FakeVideo.install();
    TestWidgetsFlutterBinding.ensureInitialized()
        .defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => '/tmp');
    backend = InMemoryBackend();
    final store = Store(backend: backend);
    final drives = await seedDemo(store, now: DateTime.now());
    backend.agent = drives.me;
    c = Council(store, drives);
    await c.load();
    final raad = c.gremia.firstWhere((g) => g.name == 'Gemeenteraad');
    final m = await c.createMeeting(
        gremium: raad.subject, name: 'Raad', start: DateTime.now());
    final item = await c.addItem(m, name: 'Begroting');
    pdf = await c.addDoc(item,
        name: '',
        file: PickedFile(
            'Voorstel.pdf', Uint8List.fromList('%PDF-1.4'.codeUnits)));
    await c.postRemark(pdf, 'Klopt dit bedrag?',
        to: Audience(Channel.prive), spot: const PdfSpot(1, 200, 100));
  });

  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  Future<void> open(WidgetTester tester, Route<Object?> route,
      {Size size = const Size(1280, 800)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(OpenMeetingApp(council: c));
    await tester.pumpAndSettle(_step);
    Navigator.of(tester.element(find.byType(Scaffold).last))
        .push(route)
        .ignore();
    await tester.pumpAndSettle(_step);
  }

  PdfViewerController viewer(WidgetTester tester) =>
      tester.widget<PdfViewer>(find.byType(PdfViewer)).controller!;

  SemanticsNode button(WidgetTester tester, Pattern label) =>
      semanticsNodes(tester).singleWhere((n) =>
          n.label.contains(label) &&
          n.getSemanticsData().flagsCollection.isButton);

  void act(WidgetTester tester, SemanticsNode n, SemanticsAction action) =>
      tester.binding.performSemanticsAction(SemanticsActionEvent(
          type: action, nodeId: n.id, viewId: tester.view.viewId));

  testWidgets('a comment pinned on the page is a button with its text',
      (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester, DocumentScreen.route(pdf), size: const Size(400, 860));
    final pin = button(tester, 'Reactie van jou, privé: Klopt dit bedrag?');
    // On a phone it opens the comments.
    expect(find.text('Reacties'), findsNothing);
    act(tester, pin, SemanticsAction.tap);
    await tester.pumpAndSettle(_step);
    expect(find.text('Reacties'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the keyboard reaches the pin and Enter opens it',
      (tester) async {
    await open(tester, DocumentScreen.route(pdf), size: const Size(400, 860));
    final pin = find.byType(PinButton);
    bool onPin() =>
        FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<PinButton>() !=
        null;
    for (var i = 0; i < 30 && !onPin(); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle(_step);
    }
    expect(pin, findsOneWidget);
    expect(onPin(), isTrue);
    expect(find.byKey(FocusRing.ring), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle(_step);
    expect(find.text('Reacties'), findsOneWidget);
  });

  testWidgets('a comment on this page without pointing at a spot',
      (tester) async {
    await open(tester, DocumentScreen.route(pdf));
    await tester.tap(find.byTooltip('Reactie op een plek'));
    await tester.pumpAndSettle(_step);
    await tester.tap(find.text('Tik op een plek, of kies deze pagina'));
    await tester.pumpAndSettle(_step);
    await tester.enterText(
        find.descendant(
            of: find.byType(AlertDialog), matching: find.byType(TextField)),
        'Bladzijde klopt niet');
    await tester.tap(find.text('Plaatsen'));
    await tester.pumpAndSettle(_step);
    final r = c.remarks(pdf).firstWhere((r) => r.text.startsWith('Bladzijde'));
    expect(r.spot?.page, 1);
  });

  testWidgets('zooming needs no pinch', (tester) async {
    await open(tester, DocumentScreen.route(pdf));
    final before = viewer(tester).currentZoom;
    await tester.tap(find.byTooltip('Inzoomen'));
    await tester.pumpAndSettle(_step);
    final zoomed = viewer(tester).currentZoom;
    expect(zoomed, greaterThan(before));
    await tester.tap(find.byTooltip('Uitzoomen'));
    await tester.pumpAndSettle(_step);
    expect(viewer(tester).currentZoom, lessThan(zoomed));
  });

  testWidgets('with a screen reader the page button stays and goes to a page',
      (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester, DocumentScreen.route(pdf));
    await tester.pump(const Duration(seconds: 5));
    act(tester, button(tester, 'Pagina 1 van 5, kies een pagina'),
        SemanticsAction.tap);
    await tester.pumpAndSettle(_step);
    await tester.enterText(
        find.descendant(
            of: find.byType(AlertDialog), matching: find.byType(TextField)),
        '4');
    await tester.tap(find.text('Ga'));
    await tester.pumpAndSettle(_step);
    expect(viewer(tester).pageNumber, 4);
    handle.dispose();
  });

  testWidgets('pen colours have a name and say which is chosen',
      (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester, DocumentScreen.route(pdf));
    await tester.tap(find.byTooltip('Pen'));
    await tester.pumpAndSettle(_step);
    Tristate chosen(String name) =>
        button(tester, name).getSemanticsData().flagsCollection.isSelected;
    expect(chosen('Blauw'), Tristate.isTrue);
    act(tester, button(tester, 'Rood'), SemanticsAction.tap);
    await tester.pumpAndSettle(_step);
    expect(chosen('Rood'), Tristate.isTrue);
    expect(chosen('Blauw'), Tristate.isFalse);
    handle.dispose();
  });

  testWidgets('the recording: the slider says where it is, and arrows move it',
      (tester) async {
    final handle = tester.ensureSemantics();
    final rec = c.meetings
        .expand((m) => c.recordings(m.subject))
        .firstWhere((r) => r.chapters.isNotEmpty);
    await open(tester, RecordingScreen.route(rec.subject, at: 100),
        size: const Size(400, 860));
    final slider = semanticsNodes(tester)
        .map((n) => n.getSemanticsData())
        .singleWhere((d) => d.flagsCollection.isSlider);
    expect(slider.label, 'Plek in de opname');
    expect(slider.value, '1 minuut 40 seconden van 10 minuten');
    video.sought.clear();
    bool onSlider() =>
        FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<Slider>() !=
        null;
    for (var i = 0; i < 30 && !onSlider(); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle(_step);
    }
    expect(onSlider(), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle(_step);
    expect(video.sought.single, greaterThan(const Duration(seconds: 100)));
    handle.dispose();
  });

  testWidgets('captions show under the video and can go off', (tester) async {
    final rec = c.meetings
        .expand((m) => c.recordings(m.subject))
        .firstWhere((r) => r.chapters.isNotEmpty);
    await open(tester, RecordingScreen.route(rec.subject, at: 112));
    // On the video, not in the transcript beside it.
    final said = find.byWidgetPredicate((w) =>
        w is Text &&
        w.style?.color == Colors.white &&
        (w.data ?? '').contains('wachtlijsten'));
    expect(said, findsOneWidget);
    await tester.tap(find.byTooltip('Ondertiteling uit'));
    await tester.pumpAndSettle(_step);
    expect(said, findsNothing);
  });

  // 2.4.7 on a tablet in split view or a phone with a keyboard: rows there
  // are as wide as the screen, and got no ring.
  testWidgets('a row as wide as the screen gets the focus ring',
      (tester) async {
    await open(
        tester,
        MaterialPageRoute<void>(
            builder: (_) => Scaffold(
                body: ListTile(
                    autofocus: true, title: const Text('Rij'), onTap: () {}))),
        size: const Size(400, 860));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle(_step);
    expect(find.byKey(FocusRing.ring), findsOneWidget);
    final ring = tester.getRect(find.byKey(FocusRing.ring));
    expect(ring.left, greaterThanOrEqualTo(0));
    expect(ring.right, lessThanOrEqualTo(400));
  });
}
