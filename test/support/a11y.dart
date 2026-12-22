// What a widget test can check of WCAG 2.2 AA, shared by the a11y tests.
import 'dart:io';
import 'dart:ui' show CheckedState, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

const guidelines = <String, AccessibilityGuideline>{
  '1.4.3 contrast': textContrastGuideline,
  '2.5.8 tap size (48dp)': androidTapTargetGuideline,
  '4.1.2 labelled tap target': labeledTapTargetGuideline,
};

/// Real letters instead of the test font, whose every letter is a square as
/// wide as it is high: with that nothing fits at 200%.
Future<void> loadRoboto() async {
  final fonts =
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  final loader = FontLoader('Roboto');
  for (final weight in ['Regular', 'Medium', 'Bold', 'Black']) {
    final bytes = File('$fonts/Roboto-$weight.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

/// Everything found wrong on the screen now, as readable lines.
Future<List<String>> audit(WidgetTester tester, String where,
    {bool heading = true, bool dense = false}) async {
  final found = <String>[];
  for (final MapEntry(:key, :value) in {
    ...guidelines,
    // What WCAG 2.2 AA itself asks, for a week on a phone.
    if (dense)
      '2.5.8 tap size (48dp)': const MinimumTapTargetGuideline(
          size: Size(24, 24),
          link: 'https://www.w3.org/TR/WCAG22/#target-size-minimum'),
  }.entries) {
    final r = await value.evaluate(tester);
    if (!r.passed) found.add('[$where] $key:\n${r.reason}');
  }
  final nodes = semanticsNodes(tester);
  // 1.3.1 and 2.4.6: a screen reader user jumps from heading to heading.
  // A dialog has its title as its name, which is read when it opens.
  if (heading &&
      !nodes.any((n) =>
          n.flagsCollection.isHeader ||
          (n.flagsCollection.namesRoute && n.label.isNotEmpty))) {
    found.add('[$where] 1.3.1 no heading');
  }
  for (final n in nodes) {
    // With what is merged into it, as a screen reader gets it.
    final data = n.getSemanticsData();
    final f = data.flagsCollection;
    // 3.3.2 and 4.1.2: a field keeps its name when something is typed.
    if ((f.isTextField || f.isSlider) && data.label.trim().isEmpty) {
      found.add('[$where] 4.1.2 field without a name '
          '(hint "${data.hint}", value "${data.value}")');
    }
    // 4.1.2: something to tap says what it is. The dark area behind a sheet
    // or dialog is Flutter's own, and has a name.
    if (data.hasAction(SemanticsAction.tap) &&
        !data.label.startsWith('Scrim') &&
        data.label != 'Sluiten' &&
        !f.isButton &&
        !f.isTextField &&
        !f.isLink &&
        !f.isSlider &&
        // A tab of the side bar: its label says "Tabblad 1 van 4".
        !data.label.contains('Tabblad ') &&
        f.isChecked == CheckedState.none &&
        f.isToggled == Tristate.none) {
      found.add('[$where] 4.1.2 tap without a role: '
          '"${data.label.replaceAll('\n', ' / ')}" ${data.tooltip}');
    }
  }
  return found;
}

/// The semantics nodes on screen, merged as a screen reader gets them.
List<SemanticsNode> semanticsNodes(WidgetTester tester) {
  final out = <SemanticsNode>[];
  void visit(SemanticsNode n) {
    if (n.isInvisible || n.flagsCollection.isHidden) return;
    out.add(n);
    if (n.mergeAllDescendantsIntoThisNode) return;
    n.visitChildren((c) {
      visit(c);
      return true;
    });
  }

  for (final view in tester.binding.renderViews) {
    final root = view.owner?.semanticsOwner?.rootSemanticsNode;
    if (root != null) visit(root);
  }
  return out;
}

/// The texts on screen that are cut off with an ellipsis, and that do not
/// stand in full somewhere else on it.
Set<String> cutOff() {
  final cut = <String>{}, whole = <String>{};
  for (final e in find.byType(RichText).evaluate()) {
    if (e.renderObject case final RenderParagraph p when p.hasSize) {
      (p.didExceedMaxLines ? cut : whole).add(p.text.toPlainText());
    }
  }
  return cut.difference(whole);
}

/// A player that "plays" a ten minute video of 16:9, without a platform.
class FakeVideo extends VideoPlayerPlatform {
  final sought = <Duration>[];
  Duration position = Duration.zero;

  static FakeVideo install() {
    final fake = FakeVideo();
    VideoPlayerPlatform.instance = fake;
    return fake;
  }

  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async => 1;
  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => Stream.value(VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(minutes: 10),
      size: const Size(1600, 900)));
  @override
  Future<void> dispose(int playerId) async {}
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> play(int playerId) async {}
  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> seekTo(int playerId, Duration position) async {
    sought.add(position);
    this.position = position;
  }

  @override
  Future<Duration> getPosition(int playerId) async => position;
  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const ColoredBox(color: Colors.black);
}

/// Opens any PDF as [pages] blank A4 pages, without PDFium.
class FakePdf implements PdfrxEntryFunctions {
  FakePdf({this.pages = 5});
  final int pages;

  static void install({int pages = 5}) =>
      PdfrxEntryFunctions.instance = FakePdf(pages: pages);

  @override
  Future<void> init() async {}
  @override
  dynamic noSuchMethod(Invocation i) => '${i.memberName}'.contains('"open')
      ? Future<PdfDocument>.value(_FakeDocument(pages))
      : super.noSuchMethod(i);
}

class _FakeDocument extends PdfDocument {
  _FakeDocument(int count) : super(sourceName: 'fake $count') {
    pages = [for (var i = 1; i <= count; i++) _FakePage(this, i)];
  }
  @override
  late List<PdfPage> pages;
  @override
  PdfPermissions? get permissions => null;
  @override
  bool get isEncrypted => false;
  @override
  Stream<PdfDocumentEvent> get events => const Stream.empty();
  @override
  Future<void> dispose() async {}
  @override
  Future<void> loadPagesProgressively<T>(
      {PdfPageLoadingCallback<T>? onPageLoadProgress,
      T? data,
      Duration loadUnitDuration = Duration.zero}) async {}
  @override
  Future<List<PdfOutlineNode>> loadOutline() async => const [];
  @override
  bool isIdenticalDocumentHandle(Object? other) => identical(this, other);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _FakePage implements PdfPage {
  _FakePage(this.document, this.pageNumber);
  @override
  final PdfDocument document;
  @override
  final int pageNumber;
  @override
  double get width => 595;
  @override
  double get height => 842;
  @override
  PdfPageRotation get rotation => PdfPageRotation.none;
  @override
  bool get isLoaded => true;
  @override
  PdfPageRenderCancellationToken createCancellationToken() => _Token();
  @override
  Future<PdfPageRawText?> loadText() async => null;
  @override
  Future<List<PdfLink>> loadLinks(
          {bool compact = false, bool enableAutoLinkDetection = true}) async =>
      const [];
  @override
  dynamic noSuchMethod(Invocation i) => i.memberName == #render
      ? Future<PdfImage?>.value()
      : super.noSuchMethod(i);
}

class _Token implements PdfPageRenderCancellationToken {
  @override
  void cancel() {}
  @override
  bool get isCanceled => false;
}
