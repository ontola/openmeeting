// A PDF with its annotations, written as PDF annotations.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/annotations.dart';
import 'package:openmeeting/data/pdf_export.dart';
import 'package:pdfrx/pdfrx.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final lib = File('build/native_assets/linux/libpdfium.so');
    if (lib.existsSync()) Pdfrx.pdfiumModulePath = lib.absolute.path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => Directory.systemTemp.path);
    await pdfrxFlutterInitialize();
  });

  Future<Uint8List> plain(String path) async {
    final d = await PdfDocument.openData(File(path).readAsBytesSync());
    final out = await d.encodePdf(removeSecurity: true);
    await d.dispose();
    return out;
  }

  const red = CanvasStroke(
      color: 0xFFFF0000,
      width: 6,
      path: [Offset(100, 200), Offset(200, 200), Offset(300, 200)]);

  /// The colour at [at] (points from the top left) of [page].
  Future<Color> colour(Uint8List pdf, int page, Offset at) async {
    final d = await PdfDocument.openData(pdf);
    final p = d.pages[page - 1];
    final image = (await p.render(
        fullWidth: p.width,
        fullHeight: p.height,
        annotationRenderingMode: PdfAnnotationRenderingMode.annotation))!;
    final i = (at.dy.round() * image.width + at.dx.round()) * 4;
    final b = image.pixels;
    final c = Color.fromARGB(255, b[i + 2], b[i + 1], b[i]);
    image.dispose();
    await d.dispose();
    return c;
  }

  test('a line lands where it was drawn, also on a page that is turned',
      () async {
    final pdf = await plain('test/fixtures/gedraaid.pdf');
    final out = annotatePdf(pdf,
        ink: const [PdfInk(1, red, 'Sanne'), PdfInk(2, red, 'Sanne')]);
    for (final page in [1, 2]) {
      final on = await colour(out, page, const Offset(200, 200));
      expect((on.r, on.g, on.b), (1, 0, 0), reason: 'page $page');
      final off = await colour(out, page, const Offset(200, 220));
      expect((off.r, off.g, off.b), (1, 1, 1), reason: 'page $page');
    }
  });

  test('comments: a number on the page, and a list at the end', () async {
    final pdf = await plain('test/fixtures/warmte.pdf');
    final before = await PdfDocument.openData(pdf);
    final count = before.pages.length;
    await before.dispose();
    final out = annotatePdf(pdf, title: 'Warmteplan', notes: [
      PdfNote(
          page: 1,
          at: const Offset(300, 300),
          author: 'Ayşe Yılmaz (fractie)',
          text: 'Klopt dit (€ 3 miljoen)?',
          when: DateTime(2026, 12, 22)),
      const PdfNote(page: 1, author: 'Jij', text: 'Vóór stemmen'),
    ]);
    final d = await PdfDocument.openData(out);
    expect(d.pages, hasLength(count + 1));
    final list = (await d.pages.last.loadText())!.fullText;
    expect(list, contains('1. Blz. 1, Ayse Yilmaz (fractie)'));
    expect(list, contains('Klopt dit (€ 3 miljoen)?'));
    expect(list, contains('2. Bij het hele stuk, Jij'));
    expect(list, contains('Vóór stemmen'));
    // The document's own text is still text.
    expect((await d.pages.first.loadText())!.fullText, contains('Warmteplan'));
    await d.dispose();
    // The full name is in the annotation itself.
    final name = [
      for (final u in 'Ayşe'.codeUnits) u.toRadixString(16).padLeft(4, '0')
    ].join();
    expect(latin1.decode(out), contains(name));
  });

  test('many long comments take more pages', () async {
    final pdf = await plain('test/fixtures/warmte.pdf');
    final out = annotatePdf(pdf, notes: [
      for (var i = 0; i < 40; i++)
        PdfNote(page: 1, author: 'Jij', text: 'woord ' * 60),
    ]);
    final d = await PdfDocument.openData(out);
    expect(d.pages.length, greaterThan(3));
    await d.dispose();
  });

  test('nothing to add: the document as it is; no PDF: an error', () async {
    final pdf = await plain('test/fixtures/warmte.pdf');
    expect(annotatePdf(pdf), pdf);
    expect(
        () => annotatePdf(Uint8List.fromList('geen pdf'.codeUnits),
            ink: const [PdfInk(1, red, 'x')]),
        throwsFormatException);
  });
}
