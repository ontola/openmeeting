import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/ns.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/ui/app.dart';
import 'package:openmeeting/ui/doc_thumb.dart';

/// Searching on the server for what the device does not hold.
void main() {
  late InMemoryBackend backend;
  late CouncilDrives drives;
  late Council c;

  setUpAll(() {
    DocThumb.renderPdfs = false;
    return initializeDateFormatting('nl');
  });

  /// A device that lacks a document, its file and a stranger's document.
  setUp(() async {
    backend = InMemoryBackend();
    final store = Store(backend: backend);
    drives = await seedDemo(store, now: DateTime.now());
    backend.agent = drives.me;
    c = Council(store, drives);
    await c.load();
    final item = c.all.firstWhere((r) => r.isA(OmClass.agendaItem));
    Map<String, Value> doc(String name, String parent) => {
          Props.name: StringValue(name),
          Props.isA: const ArrayValue([LinkValue(OmClass.document)]),
          Props.parent: LinkValue(parent),
        };
    backend.server = {
      'did:ad:test:far': doc('Nota zeegrasherstel', item.subject),
      'did:ad:test:sub': doc('Kaart kwelders', 'did:ad:test:far'),
      'did:ad:test:strange': doc('Zeegras elders', 'did:ad:test:nowhere'),
    };
  });

  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  Future<List<String>> found(String q,
          [SearchFilter f = const SearchFilter()]) async =>
      [for (final r in await c.search(q, filter: f)) r.subject];

  test('what only the server has is found here afterwards', () async {
    expect(await found('zeegras'), isEmpty);
    await c.searchServer('zeegras');
    expect(await found('zeegras'), ['did:ad:test:far']);
    expect(await found('zeegras -nota'), isEmpty);
    expect(
        await found(
            'zeegras', const SearchFilter(types: {SearchType.vergadering})),
        isEmpty);
  });

  test('what the find is in comes along', () async {
    // The bridge fetches the ancestors; here they are on the device.
    backend.resources['did:ad:test:far'] =
        backend.server!.remove('did:ad:test:far')!;
    await c.searchServer('kwelders OR jip');
    expect(await found('kwelders'), ['did:ad:test:sub']);
    expect(c.resource('did:ad:test:far'), isNotNull);
  });

  test('without a connection the device is searched as before', () async {
    backend.server = null;
    await c.searchServer('zeegras');
    expect(await found('zeegras'), isEmpty);
    expect(await found('jeugdzorg'), isNotEmpty);
  });

  test('no request for a filter alone, a word to leave out or two letters',
      () async {
    expect(c.canAskServer(''), isFalse);
    expect(c.canAskServer('-nota'), isFalse);
    expect(c.canAskServer('jo'), isFalse);
    expect(c.canAskServer('wmo'), isTrue);
  });

  testWidgets('the search screen asks once you pause', (t) async {
    await t.pumpWidget(OpenMeetingApp(council: c));
    await t.pumpAndSettle();
    await t.tap(find.text('Zoeken').first);
    await t.pumpAndSettle();
    backend.calls.clear();
    final field = find.byType(TextField).first;
    await t.enterText(field, 'zeeg');
    await t.pump(const Duration(milliseconds: 100));
    await t.enterText(field, 'zeegras');
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Niets gevonden.'), findsNothing);
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(backend.calls.where((c) => c.startsWith('searchServer')),
        ['searchServer zeegras']);
    expect(find.text('Ook op de server wordt gezocht.'), findsNothing);
    expect(find.textContaining('Nota', findRichText: true), findsWidgets);
    expect(
        find.textContaining('1 resultaat', findRichText: true), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
  });
}
