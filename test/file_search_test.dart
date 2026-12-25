import 'dart:io';

import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/file_text.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/ns.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/ui/app.dart';
import 'package:openmeeting/ui/doc_thumb.dart';
import 'package:openmeeting/ui/pdf_screen.dart';

import 'package:pdfrx/pdfrx.dart';

import 'support/a11y.dart';

/// Searching in the text of uploaded files: PDF and Word.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late InMemoryBackend backend;
  late Store store;
  late CouncilDrives drives;
  late Council c;

  PickedFile fixture(String name) =>
      PickedFile(name, File('test/fixtures/$name').readAsBytesSync());
  // Text files, so these tests need no PDF engine.
  PickedFile text(String s, [String name = 'stuk.txt']) =>
      PickedFile(name, Uint8List.fromList(s.codeUnits));

  setUpAll(() {
    DocThumb.renderPdfs = false;
    // Where `flutter test` puts the engine for this machine.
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
    c = Council(store, drives, readText: readFileText);
    await c.load();
  });

  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  AgendaItem item(String name) => AgendaItem(c.all.firstWhere(
      (r) => r.isA(OmClass.agendaItem) && r.getString(Props.name) == name));
  String jeugd() => item('Inkoop jeugdzorg 2027 tot 2031').subject;
  Future<List<String>> found(String q) async =>
      [for (final r in await c.search(q)) r.subject];

  Future<String> add(String on, PickedFile file) async {
    final d = await c.addDoc(on, name: 'Bijlage', file: file);
    await pumpEventQueue();
    return d;
  }

  group('reading', () {
    test('a PDF: every page, also an empty one, and split words', () async {
      final t = (await readFileText(fixture('warmte.pdf')))!;
      final pages = t.split('\f');
      expect(pages, hasLength(3));
      expect(pages[0], contains('Raadsvoorstel Warmteplan'));
      expect(pages[2], contains('voor de energietransitie in Eemdorp'));
    });

    test('a Word document', () async {
      expect(await readFileText(fixture('advies.docx')),
          contains('welstandscommissie\nKleur & materiaal passen'));
    });

    test('a spreadsheet: its sheets, texts and numbers', () async {
      final t = (await readFileText(fixture('begroting.xlsx')))!;
      expect(t, contains('Meerjarenraming'));
      expect(t, contains('Jeugd & zorg 1250000 inclusief wachtlijstaanpak'));
      expect(t, contains('Egalisatiereserve 42.5'));
    });

    test('a presentation: each slide a page, without the notes', () async {
      final pages =
          (await readFileText(fixture('presentatie.pptx')))!.split('\f');
      expect(pages, hasLength(2));
      expect(pages[1], contains('Start aanleg in de Bloemenbuurt'));
      expect(pages.join(), isNot(contains('niet voor de zaal')));
    });

    test('nothing in an image, and an unreadable file throws', () async {
      expect(await readFileText(text('x', 'foto.png')), isNull);
      await expectLater(
          readFileText(text('geen pdf', 'kapot.pdf')), throwsA(anything));
    });

    test('tidy', () async {
      expect(tidyText('energie-\r\ntransitie  en sociaal-economisch'),
          'energietransitie en sociaal-economisch');
      expect(tidyText('jeugd-\nen gezin, 2026-\n2027'),
          'jeugd-\nen gezin, 2026-\n2027');
      expect(tidyText('\f \f\n'), '');
      expect(tidyText('a' * (maxFileText + 9)), hasLength(maxFileText));
    });
  });

  group('searching', () {
    test('finds a document by a word in its PDF, with the page', () async {
      final d = await c.addDoc(jeugd(),
          name: 'Voorstel', file: fixture('warmte.pdf'));
      // PDFium answers from its own isolate.
      for (var i = 0; i < 100 && !(await found('warmtenet')).contains(d); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(await found('warmtenet'), contains(d));
      expect(await found('voorstel warmtenet'), contains(d));
      expect(await found('"bijdrage aan het warmtenet is geraamd in de"'), [d]);
      expect(await found('warmtenet -krediet'), isNot(contains(d)));
      final m = c.fileMatch(c.doc(d)!, 'voorstel WARMTENET')!;
      expect((m.page, m.found), (3, 'warmtenet'));
      expect(m.before, endsWith('De bijdrage aan het '));
      expect(m.after, startsWith(' is geraamd in de'));
    });

    test('the best first, or the newest', () async {
      final d = await add(jeugd(), text('over kikkers'));
      final later = c.meetings.last;
      final item = await c.addItem(later.subject, name: 'Kikkers en padden');
      final asked = store.backend as InMemoryBackend;
      asked.calls.clear();
      expect(await found('kikkers'), unorderedEquals([d, item]));
      expect(asked.calls, ['search kikkers']);
      final byDate = await c.search('kikkers', newest: true);
      expect(byDate.map((r) => r.subject), [item, d]);
    });

    test('a new file replaces the text of the old one', () async {
      final d = await add(jeugd(), text('over kikkers'));
      expect(await found('kikkers'), [d]);
      await c.updateDoc(d,
          name: 'Bijlage', kind: DocKind.bijlage, file: text('over padden'));
      await pumpEventQueue();
      expect(await found('kikkers'), isEmpty);
      expect(await found('padden'), [d]);
    });

    test('in a dossier, but a mention alone is no suggestion', () async {
      final d = c.dossiers().firstWhere((d) => d.name == 'Jeugdzorg');
      await add(jeugd(), text('over kikkers'));
      expect(c.timeline(d.subject, 'kikkers').single.entry.about, jeugd());
      final other = await c.addDossier(name: 'Kikkers');
      expect(c.dossierSuggestions(other), isEmpty);
    });

    test('the clerk\'s app reads files from before, once', () async {
      c.dispose();
      c = Council(store, drives);
      await c.load();
      final d = await add(jeugd(), text('over kikkers'));
      final scan = await add(jeugd(), text(' '));
      expect(await found('kikkers'), isEmpty);
      c.dispose();
      var reads = 0;
      c = Council(store, drives, readText: (f) {
        reads++;
        return readFileText(f);
      });
      await c.load();
      await c.readMissingText();
      await pumpEventQueue();
      expect(await found('kikkers'), [d]);
      expect(c.fileOf(c.doc(scan)!)!.r.getString(AtomicNs.textContent), '');
      reads = 0;
      await c.readMissingText();
      expect(reads, 0);
    });
  });

  group('scans', () {
    test('every page without text is read from its picture', () async {
      final seen = <int>[];
      final t = await readFileText(fixture('scan.pdf'), ocr: (picture) async {
        // The width in a PNG's header: A4 at 200 dots per inch.
        seen.add(ByteData.sublistView(picture).getUint32(16));
        return seen.length == 1 ? 'Raadsvoorstel rio-\nlering' : 'de polder';
      });
      expect(t, 'Raadsvoorstel riolering\fde polder');
      expect(seen, hasLength(2));
      expect(seen.first, closeTo(1654, 2));
      // A PDF with text is not looked at.
      await readFileText(fixture('warmte.pdf'),
          ocr: (_) async => fail('not a scan'));
      expect(
          await readFileText(text('x', 'foto.png'),
              ocr: (_) async => 'Raadhuis'),
          'Raadhuis');
    });

    test('nothing seen, nothing to look with, and a failure differ', () async {
      final scan = fixture('scan.pdf');
      expect(await readFileText(scan, ocr: (_) async => ''), noTextSeen);
      expect(await readFileText(scan, ocr: (_) async => null), '');
      expect(readFileText(scan, ocr: (_) async => throw StateError('ocr')),
          throwsStateError);
    });

    test('added where scans are not read, found once the clerk\'s app can',
        () async {
      final d = await add(jeugd(), fixture('scan.pdf'));
      expect(await found('riolering'), isEmpty);
      c.dispose();
      var reads = 0;
      c = Council(store, drives,
          readsScans: () async => true,
          readText: (f) {
            reads++;
            return readFileText(f,
                ocr: (_) async => reads == 1 ? 'over de riolering' : '');
          });
      await c.load();
      await c.readMissingText();
      expect(await found('riolering'), [d]);
      expect(c.fileMatch(c.doc(d)!, 'riolering')!.page, 1);
      final blank = await add(jeugd(), fixture('scan.pdf'));
      String? kept() =>
          c.fileOf(c.doc(blank)!)?.r.getString(AtomicNs.textContent);
      for (var i = 0; i < 100 && kept() == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(kept(), noTextSeen);
      reads = 0;
      await c.readMissingText();
      expect(reads, 0, reason: 'a scan without words is looked at once');
    });
  });

  group('rights', () {
    /// The drives the text of [doc]'s file is in, on every File under it.
    Set<String?> drivesOf(String doc) => {
          for (final r in c.all)
            if (r.getString(AtomicNs.textContent) != null &&
                r.getLink(Props.parent) == doc)
              c.driveOf(r.subject)
        };

    test('besloten and geheim: the text is in the drive of the document only',
        () async {
      final d = await add(jeugd(), text('over kikkers'));
      expect(drivesOf(d), {drives.council});
      for (final level in [Secrecy.besloten, Secrecy.geheim]) {
        await c.setDocSecrecy(d, level);
        final home = c.driveOf(d);
        expect(home, isNot(drives.council));
        expect(drivesOf(d), {home});
        final f = c.fileOf(c.doc(d)!)!.r;
        expect(f.getLink(AtomicNs.drive), home, reason: level.name);
        expect(c.exportable(c.resource(d)!), isFalse);
      }
      // No copy of the text anywhere else.
      final copies = [
        for (final r in c.all)
          for (final p in [
            AtomicNs.textContent, Props.name, Props.description, OmProp.body //
          ])
            if (r.getString(p)?.contains('kikkers') ?? false) (r.subject, p)
      ];
      expect(copies, [(c.doc(d)!.file, AtomicNs.textContent)]);
    });

    test('added to a geheim item it never was in the open drive', () async {
      final on = jeugd();
      await c.setItemSecrecy(on, Secrecy.geheim);
      final d = await add(on, text('over kikkers'));
      expect(drivesOf(d), {c.driveOf(d)});
      expect(c.driveOf(d), isNot(drives.council));
    });

    test('a member who may not read a geheim document finds nothing', () async {
      final d = await add(jeugd(), text('over kikkers'));
      await c.setDocSecrecy(d, Secrecy.geheim, readers: const []);
      expect(await found('kikkers'), [d]);
      final other = c.members.firstWhere((m) =>
          m.subject != drives.me && m.r.getLinks(OmProp.secretDrives).isEmpty);
      final theirs = Council(
          store,
          CouncilDrives(
              council: drives.council,
              caucus: drives.caucus,
              me: other.subject),
          readText: readFileText);
      addTearDown(theirs.dispose);
      await theirs.load();
      expect(await theirs.search('kikkers'), isEmpty);
      expect(await theirs.search('jeugdzorg'), isNotEmpty);
    });

    test('a concept is not found until it is published', () async {
      final raad = c.gremia.firstWhere((g) => g.name == 'Gemeenteraad');
      final m = await c.createMeeting(
          gremium: raad.subject,
          name: 'Raad',
          concept: true,
          start: DateTime.now().add(const Duration(days: 3)));
      final d =
          await add(await c.addItem(m, name: 'Natuur'), text('over kikkers'));
      expect(await found('kikkers'), isEmpty);
      await c.publish(m);
      expect(await found('kikkers'), [d]);
      expect(drivesOf(d), {drives.council});
    });
  });

  testWidgets('a hit shows the words around it and opens that page', (t) async {
    FakePdf.install();
    final d = (await t.runAsync(() async {
      final d = await c.addDoc(jeugd(),
          name: 'Voorstel',
          file: PickedFile('a.pdf', Uint8List.fromList('%PDF'.codeUnits)));
      final f = c.fileOf(c.doc(d)!)!.r;
      f.set(AtomicNs.textContent, 'een\fover groene kikkers in de vijver');
      await f.save();
      return d;
    }))!;
    await t.pumpWidget(OpenMeetingApp(council: c));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.tap(find.text('Zoeken').first);
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    c.textsToLoad = 12;
    await t.enterText(find.byType(TextField).first, 'kikkers');
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('De tekst van 12 stukken wordt nog opgehaald.'),
        findsOneWidget);
    final hit = find.textContaining('Blz. 2: over groene kikkers in de vijver',
        findRichText: true);
    expect(hit, findsOneWidget);
    await t.ensureVisible(hit);
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.tap(hit);
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    final screen = t.widget<PdfScreen>(find.byType(PdfScreen));
    expect((screen.doc, screen.page), (d, 2));
  });
}
