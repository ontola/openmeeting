import 'dart:typed_data';

import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/ui/app.dart';
import 'package:openmeeting/ui/common.dart';
import 'package:openmeeting/ui/document_screen.dart';
import 'package:openmeeting/ui/pdf_screen.dart';
import 'package:openmeeting/ui/remarks.dart';
import 'package:openmeeting/ui/role.dart';
import 'package:openmeeting/ui/theme.dart';

void main() {
  late InMemoryBackend backend;
  late Council c;
  late String item;

  setUpAll(() => initializeDateFormatting('nl'));

  setUp(() async {
    backend = InMemoryBackend();
    final store = Store(backend: backend);
    final drives = await seedDemo(store, now: DateTime(2026, 10, 30, 15));
    backend.agent = drives.me;
    c = Council(store, drives);
    await c.load();
    final raad = c.gremia.firstWhere((g) => g.name == 'Gemeenteraad');
    final m = await c.createMeeting(
        gremium: raad.subject, name: 'X', start: DateTime(2026, 12, 1, 20));
    item = await c.addItem(m, name: 'Begroting');
  });

  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  Future<void> open(WidgetTester tester, String doc, Size size) async {
    tester.view.physicalSize = size;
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
            home: DocumentScreen(doc: doc),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('a PDF opens in the reader, votes and comments beside it',
      (tester) async {
    final d = await tester.runAsync(() => c.addDoc(item,
        name: '',
        file: PickedFile(
            'Raadsvoorstel.pdf', Uint8List.fromList('%PDF-1.4'.codeUnits))));
    await tester.runAsync(() => c.openVote(d!));
    await open(tester, d!, const Size(1280, 800));
    expect(find.byType(PdfScreen), findsOneWidget);
    expect(find.text('Raadsvoorstel'), findsWidgets);
    expect(find.text('STEMMING'), findsOneWidget);
    // On a wide screen the comments sit in the same panel, so no button.
    expect(find.byType(RemarksThread), findsOneWidget);
    expect(find.byType(RemarksButton), findsNothing);
  });

  testWidgets('the clerk\'s tools show only when viewing as the clerk',
      (tester) async {
    final d = await tester.runAsync(() => c.addDoc(item,
        name: '',
        file: PickedFile(
            'Raadsvoorstel.pdf', Uint8List.fromList('%PDF-1.4'.codeUnits))));
    await open(tester, d!, const Size(1280, 800));
    expect(find.byTooltip('Stuk verwijderen'), findsNothing);
    viewAsClerk.value = true;
    addTearDown(() => viewAsClerk.value = false);
    await tester.pump();
    expect(find.byTooltip('Stuk verwijderen'), findsOneWidget);
  });

  testWidgets('on a phone the details slide up from the reader',
      (tester) async {
    final d = await tester.runAsync(() => c.addDoc(item,
        name: '',
        file: PickedFile(
            'Raadsvoorstel.pdf', Uint8List.fromList('%PDF-1.4'.codeUnits))));
    await tester.runAsync(() => c.openVote(d!));
    await open(tester, d!, const Size(400, 800));
    expect(find.text('STEMMING'), findsNothing);
    await tester.tap(find.byTooltip('Over dit stuk en de stemming'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('STEMMING'), findsOneWidget);
  });

  testWidgets('another file opens as a page with the file on it',
      (tester) async {
    final d = await tester.runAsync(() => c.addDoc(item,
        name: '',
        file: PickedFile('Planning.docx', Uint8List.fromList([1, 2, 3]))));
    await open(tester, d!, const Size(1280, 800));
    expect(find.byType(PdfScreen), findsNothing);
    expect(find.byType(FileCard), findsOneWidget);
    expect(find.text('Planning.docx'), findsOneWidget);
    expect(find.textContaining('Word-document'), findsOneWidget);
    expect(find.text('Geen tekst beschikbaar.'), findsNothing);
    // A broken file says so.
    await tester.tap(find.text('Lezen'));
    await tester.pumpAndSettle();
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pumpAndSettle();
    expect(find.textContaining('kan de app niet lezen'), findsOneWidget);
  });
}
