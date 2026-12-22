// Annotations and comments on a new version of a document.
import 'dart:io';

import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:openmeeting/data/annotations.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/ns.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/data/version_map.dart';
import 'package:openmeeting/ui/save_pdf.dart';
import 'package:pdfrx/pdfrx.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late InMemoryBackend backend;
  late Store store;
  late CouncilDrives drives;
  late Council c;
  late String doc;

  Uint8List bytes(String name) => File('test/fixtures/$name').readAsBytesSync();
  PickedFile pdf(String name) => PickedFile(name, bytes(name));

  setUpAll(() {
    final lib = File('build/native_assets/linux/libpdfium.so');
    if (lib.existsSync()) Pdfrx.pdfiumModulePath = lib.absolute.path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => Directory.systemTemp.path);
    return initializeDateFormatting('nl');
  });

  setUp(() async {
    backend = InMemoryBackend();
    store = Store(backend: backend);
    drives = await seedDemo(store, now: DateTime.now());
    backend.agent = drives.me;
    c = Council(store, drives);
    await c.load();
    final item = c.all.firstWhere(
        (r) => r.isA(OmClass.agendaItem) && !c.isConcept(r.subject));
    doc =
        await c.addDoc(item.subject, name: 'Zwembad', file: pdf('versie1.pdf'));
  });

  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  // The lines of versie1.pdf: 12 points high, their base at 80, 100 and 120.
  CanvasStroke line(double base) => CanvasStroke(
      color: 0x66FFE600,
      width: 14,
      path: [Offset(72, base - 4), Offset(300, base - 4)]);
  Future<void> newVersion() => c.updateDoc(doc,
      name: 'Zwembad', kind: DocKind.voorstel, file: pdf('versie2.pdf'));

  test('ink and pins go with their words, and not to changed ones', () async {
    final map = VersionMap(await readPageTexts(bytes('versie1.pdf')),
        await readPageTexts(bytes('versie2.pdf')));
    final (page, by) = map.ink(1, line(80).bounds)!;
    expect(page, 1);
    expect(by.dy, closeTo(40, 1));
    expect(by.dx, closeTo(0, 1));
    // The amount changed.
    expect(map.ink(1, line(100).bounds), isNull);
    final (next, up) = map.ink(2, line(100).bounds)!;
    expect(next, 3);
    expect(up.dy, closeTo(-20, 1));
    // A pin in the margin beside a line.
    final (n, at) = map.pin(1, const Offset(50, 116))!;
    expect(n, 1);
    expect(at.dy, closeTo(156, 1));
    expect(map.ink(1, const Rect.fromLTWH(100, 600, 50, 50)), isNull);
  });

  test('my strokes come along when I ask, what has no place stays', () async {
    await c.setStrokes(doc, 1, [line(80), line(100)], to: Audience.prive);
    await c.setStrokes(doc, 2, [line(100)], to: Audience.fractie);
    final first = c.doc(doc)!.file!;
    expect(c.hasOldMarks(c.doc(doc)!), isFalse);
    await newVersion();
    final d = c.doc(doc)!;
    expect(c.annotationsOn(doc), isEmpty);
    expect(c.annotationsOn(doc, first), hasLength(2));

    final marks = (await c.carriedMarks(d))!;
    expect(marks.mine, hasLength(2));
    expect(marks.lost, {first: 1});
    expect(await c.carryOver(d, marks), 2);
    final prive = c.myAnnotations(doc, 1, to: Audience.prive)!;
    expect(prive.strokes.single.path.first.dy, closeTo(116, 1));
    expect(prive.file, d.file);
    expect(
        c.myAnnotations(doc, 3, to: Audience.fractie)!.strokes, hasLength(1));
    // Asked again, there is nothing left to bring.
    final again = (await c.carriedMarks(d))!;
    expect(again.mine, isEmpty);
    expect(again.lost, {first: 1});
    expect(c.annotationsOn(doc, first).expand((a) => a.strokes), hasLength(1));
  });

  test('strokes of others show at their place, without changing them',
      () async {
    await c.setStrokes(doc, 1, [line(80)], to: Audience.fractie);
    final theirs = c.annotations(doc).single;
    theirs.r.set(OmProp.author,
        LinkValue(c.members.firstWhere((m) => m.subject != drives.me).subject));
    await theirs.r.save();
    await newVersion();
    final marks = (await c.carriedMarks(c.doc(doc)!))!;
    expect(marks.mine, isEmpty);
    final (_, page, strokes) = marks.others.single;
    expect(page, 1);
    expect(strokes.single.path.first.dy, closeTo(116, 1));
    expect(theirs.strokes.single.path.first.dy, closeTo(76, 1));
    final (ink, _) = pdfMarks(c, doc, {Audience.fractie}, carried: marks);
    expect(ink.single.stroke.path.first.dy, closeTo(116, 1));
  });

  test('a comment on the PDF finds its new place', () async {
    await c.postRemark(doc, 'Goed', spot: const PdfSpot(1, 80, 76));
    await c.postRemark(doc, 'Te duur', spot: const PdfSpot(1, 160, 96));
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await newVersion();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await c.postRemark(doc, 'Nieuw', spot: const PdfSpot(1, 80, 76));
    final d = c.doc(doc)!;
    Remark said(String t) => c.remarks(doc).firstWhere((r) => r.plain == t);
    expect(c.isOnOldVersion(d, said('Goed')), isTrue);
    expect(c.isOnOldVersion(d, said('Nieuw')), isFalse);
    final marks = (await c.carriedMarks(d))!;
    expect(marks.spots.keys, [said('Goed').id]);
    expect(marks.spots.values.single.y, closeTo(116, 1));
  });

  test('a file that cannot be read keeps everything on the old version',
      () async {
    await c.setStrokes(doc, 1, [line(80)], to: Audience.prive);
    await c.updateDoc(doc,
        name: 'Zwembad',
        kind: DocKind.voorstel,
        file: PickedFile('kapot.pdf', Uint8List.fromList([1, 2, 3])));
    final marks = (await c.carriedMarks(c.doc(doc)!))!;
    expect(marks.mine, isEmpty);
    expect(marks.lost.values, [1]);
  });
}
