import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/ns.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/ui/app.dart';
import 'package:openmeeting/ui/doc_thumb.dart';
import 'package:openmeeting/ui/manage.dart';
import 'package:openmeeting/ui/role.dart';

void main() {
  late InMemoryBackend backend;
  late Store store;
  late Council c;

  setUpAll(() {
    DocThumb.renderPdfs = false;
    return initializeDateFormatting('nl');
  });

  setUp(() async {
    backend = InMemoryBackend();
    store = Store(backend: backend);
    final drives = await seedDemo(store, now: DateTime(2026, 10, 30, 15));
    backend.agent = drives.me;
    c = Council(store, drives);
    await c.load();
  });

  tearDown(() {
    viewAsClerk.value = false;
    c.dispose();
    backend.dispose();
  });

  Resource named(String name) =>
      c.all.firstWhere((r) => r.getString(Props.name) == name);
  Dossier dossier(String name) => Dossier(named(name));
  List<String> names(String dossier, [String q = '']) => [
        for (final l in c.timeline(dossier, q))
          l.target?.getString(Props.name) ?? l.entry.name
      ];

  group('data', () {
    test('a timeline spans meetings and events, newest first', () async {
      expect(names(dossier('Groen en spelen in Eemdorp').subject), [
        startsWith('Omgevingsvisie'),
        'Motie: speeltuin Eemdorp blijft',
        'Inloopavond met bewoners',
      ]);
    });

    test('a concept goes in its dossier when it is published', () async {
      final d = dossier('Jeugdzorg').subject;
      final raad = c.gremia.firstWhere((g) => g.kind == GremiumKind.raad);
      final m = await c.createMeeting(
          gremium: raad.subject,
          name: 'Raad',
          start: DateTime(2026, 11, 20),
          concept: true);
      final i = await c.addItem(m, name: 'Wachtlijsten');
      final doc = await c.addDoc(i, name: 'Notitie', url: 'https://x.nl/a');
      final later = await c.addDoc(i, name: 'Bijlage', heldBack: true);
      final closed = await c.addDoc(i, name: 'Casus', secrecy: Secrecy.geheim);
      for (final s in [i, doc, later, closed]) {
        await c.fileInDossier(s, d);
      }
      expect(c.plannedDossier(doc), d);
      expect(c.dossiersOf(doc), isEmpty);
      await c.publish(m);
      expect(c.dossiersOf(i).single.subject, d);
      expect(c.dossiersOf(doc).single.subject, d);
      expect(c.plannedDossier(doc), isNull);
      expect(c.dossiersOf(later), isEmpty);
      expect(c.dossiersOf(closed), isEmpty);
      await c.setHeldBack(later, false);
      expect(c.dossiersOf(later).single.subject, d);
      expect(c.dossiersOf(m), isEmpty);
    });

    test('sub-themes are under their dossier, not in the list', () async {
      expect(c.dossiers().map((d) => d.name),
          ['Energietransitie', 'Groen en spelen in Eemdorp', 'Jeugdzorg']);
      expect(
          c
              .dossiers(parent: dossier('Energietransitie').subject)
              .map((d) => d.name),
          ['Zonnepark De Hooge Weide']);
    });

    test('make, link once, find back, unlink', () async {
      final d = await c.addDossier(name: ' Fietsen ');
      expect(c.dossier(d)!.name, 'Fietsen');
      expect(c.dossier(d)!.parent, dossier('Jeugdzorg').parent);
      final item = named('Krediet fietsparkeren stationsgebied').subject;
      await c.addToDossier(d, item);
      await c.addToDossier(d, item);
      expect(c.timeline(d), hasLength(1));
      expect(c.dossiersOf(item).map((d) => d.name), ['Fietsen']);

      // It is there after a restart too.
      final again = Council(store, c.drives);
      await again.load();
      expect(again.timeline(d), hasLength(1));
      again.dispose();

      await c.removeFromDossier(d, item);
      expect(c.timeline(d), isEmpty);
      expect(c.item(item), isNotNull);
      expect(() => c.addDossier(name: ' '), throwsArgumentError);
    });

    test('an event needs a real web address', () async {
      final d = dossier('Jeugdzorg').subject;
      final day = DateTime(2025, 3, 1);
      expect(
          () => c.addDossierEvent(d,
              name: 'X', date: day, url: 'javascript:alert(1)'),
          throwsArgumentError);
      await c.addDossierEvent(d,
          name: 'Onderzoek', date: day, url: 'https://example.org/rapport');
      final last = c.timeline(d).last;
      expect(last.entry.url, 'https://example.org/rapport');
      expect(last.when, day);
    });

    test('search inside: documents, decision and what was said', () async {
      final d = dossier('Jeugdzorg').subject;
      expect(names(d, 'budgetplafond'), ['Inkoop jeugdzorg 2027 tot 2031']);
      expect(names(d, 'OZB'), ['Programmabegroting 2027']);
      expect(names(d, 'bespreekstuk'), ['Inkoop jeugdzorg 2027 tot 2031']);
      final (rec, ch) = c.recordingOf(
          c.item(named('Inkoop jeugdzorg 2027 tot 2031').subject)!)!;
      final said = rec.segments.firstWhere((s) => s.start >= ch.start);
      expect(names(d, '"${said.text}"'), ['Inkoop jeugdzorg 2027 tot 2031']);
    });

    test('the general search finds dossiers, first', () async {
      final hits = await c.search('jeugdzorg');
      expect(hits.first.getString(Props.name), 'Jeugdzorg');
      expect(
          await c.search('jeugdzorg',
              filter: const SearchFilter(types: {SearchType.dossier})),
          hasLength(1));
      // By its search terms, too.
      expect((await c.search('windmolen')).map((r) => r.getString(Props.name)),
          ['Energietransitie']);
    });

    test('suggests what matches and is not in it yet', () async {
      final d = dossier('Energietransitie').subject;
      final zon = named('Zonnepark De Hooge Weide');
      final item = c.all.firstWhere((r) =>
          r.isA(OmClass.agendaItem) &&
          r.getString(Props.name) == 'Zonnepark De Hooge Weide');
      expect(zon, isNotNull);
      expect(c.dossierSuggestions(d).map((r) => r.subject),
          contains(item.subject));
      await c.addToDossier(d, item.subject);
      final left = c.dossierSuggestions(d);
      expect(left.map((r) => r.subject), isNot(contains(item.subject)));
      // Nor the documents of an item that is in it.
      final docs = c.docs(item.subject).map((x) => x.subject).toSet();
      expect(left.where((r) => docs.contains(r.subject)), isEmpty);
    });

    test('nothing geheim or of a fractie goes in', () async {
      final d = dossier('Jeugdzorg').subject;
      final secret = named('Vertrouwelijke grondaankoop Eemoever').subject;
      final caucus = named('Standpunt begroting 2027').subject;
      for (final s in [secret, caucus, c.drives.me]) {
        expect(c.canBeInDossier(s), isFalse);
        await expectLater(c.addToDossier(d, s), throwsStateError);
      }
      final e =
          await c.addDossier(name: 'Eemoever', searchTerms: 'grondaankoop');
      expect(c.dossierSuggestions(e), isEmpty);
    });

    test('a besloten document leaves only its id; unreadable is hidden',
        () async {
      final d = dossier('Jeugdzorg').subject;
      final doc = named('Technische vragen en antwoorden').subject;
      await c.addToDossier(d, doc);
      await c.setDocSecrecy(doc, Secrecy.besloten);
      expect(names(d), contains('Technische vragen en antwoorden'));
      final entry = c.timeline(d).firstWhere((l) => l.target?.subject == doc);
      expect(entry.entry.name, isEmpty);

      // Someone without the besloten drive.
      final council = await store.getResource(c.drives.council);
      council.remove(OmProp.confidentialDrive);
      await council.save();
      final other = Council(store, c.drives);
      await other.load();
      expect(other.timeline(d).map((l) => l.target?.subject),
          isNot(contains(doc)));
      expect(other.timeline(d), hasLength(2));
      other.dispose();
    });

    test('deleting a dossier keeps its items, deleting an item its dossier',
        () async {
      final d = dossier('Jeugdzorg').subject;
      final item = named('Inkoop jeugdzorg 2027 tot 2031').subject;
      final entries = c.all.where((r) => r.isA(OmClass.dossierEntry)).length;
      await c.deleteTree(c.meetingOf(c.item(item)!)!.subject);
      expect(names(d), ['Programmabegroting 2027']);
      expect(c.all.where((r) => r.isA(OmClass.dossierEntry)),
          hasLength(entries - 1));
      final energie = dossier('Energietransitie').subject;
      await c.deleteTree(energie);
      expect(
          c.dossiers().map((d) => d.name), isNot(contains('Energietransitie')));
      expect(
          c.all.where((r) =>
              r.isA(OmClass.dossier) &&
              r.getString(Props.name) == 'Zonnepark De Hooge Weide'),
          isEmpty);
      expect(named('Zonnepark De Hooge Weide').isA(OmClass.agendaItem), isTrue);
    });
  });

  group('screens', () {
    Future<void> settle(WidgetTester t) =>
        t.pumpAndSettle(const Duration(milliseconds: 100));
    Future<void> tap(WidgetTester t, Finder f) async {
      await t.ensureVisible(f.first);
      await settle(t);
      await t.tap(f.first);
      await settle(t);
    }

    Future<void> open(WidgetTester t, Size size, {double scale = 1}) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      await t.pumpWidget(OpenMeetingApp(council: c));
      await settle(t);
      await tap(t, find.text('Zoeken'));
    }

    for (final (name, size) in [
      ('phone', const Size(400, 860)),
      ('desktop', const Size(1280, 800)),
    ]) {
      testWidgets('meets the guidelines and fits at 200%: $name', (t) async {
        final handle = t.ensureSemantics();
        viewAsClerk.value = true;
        await open(t, size);
        await tap(t, find.text('Groen en spelen in Eemdorp'));
        await expectLater(t, meetsGuideline(textContrastGuideline));
        await expectLater(t, meetsGuideline(androidTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
        t.platformDispatcher.textScaleFactorTestValue = 2;
        await settle(t);
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('a member reads, without the tools', (t) async {
      await open(t, const Size(400, 860));
      expect(find.text('Nieuw dossier'), findsNothing);
      await tap(t, find.text('Groen en spelen in Eemdorp'));
      expect(find.byTooltip('Dossier beheren'), findsNothing);
      expect(find.text('Gebeurtenis of link toevoegen'), findsNothing);
      await t.enterText(find.byType(TextField), 'inloopavond');
      await settle(t);
      expect(find.text('Motie: speeltuin Eemdorp blijft'), findsNothing);
      expect(find.text('Inloopavond met bewoners'), findsOneWidget);
    });

    testWidgets('the clerk picks a dossier for a new document', (t) async {
      viewAsClerk.value = true;
      final item = c
          .agenda(c.meetings
              .firstWhere((m) =>
                  c.gremium(m.gremium)?.kind == GremiumKind.raad &&
                  c.agenda(m.subject).isNotEmpty)
              .subject)
          .first;
      await t.pumpWidget(OpenMeetingApp(council: c));
      await t.pumpAndSettle();
      showDocEditor(t.element(find.byType(Scaffold).first), item: item.subject)
          .ignore();
      await t.pumpAndSettle();
      await t.enterText(find.widgetWithText(TextField, 'Titel'), 'Memo');
      await t.ensureVisible(find.byType(DossierField));
      await t.tap(find.byType(DossierField));
      await t.pumpAndSettle();
      await t.tap(find.text('Jeugdzorg').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Toevoegen'));
      await t.pumpAndSettle();
      final made = c.docs(item.subject).firstWhere((d) => d.name == 'Memo');
      expect(c.dossiersOf(made.subject).single.name, 'Jeugdzorg');
    });

    testWidgets('the clerk makes a dossier and fills it', (t) async {
      viewAsClerk.value = true;
      await open(t, const Size(1280, 800));
      await tap(t, find.text('Nieuw dossier'));
      await t.enterText(find.widgetWithText(TextField, 'Naam'), 'Fietsen');
      await t.enterText(
          find.widgetWithText(TextField, 'Zoekwoorden voor suggesties'),
          'fietsparkeren');
      await settle(t);
      await tap(t, find.text('Bewaren'));
      await tap(t, find.text('Fietsen'));
      const item = 'Krediet fietsparkeren stationsgebied';
      await tap(t, find.byTooltip('Aan dossier toevoegen: $item'));
      expect(names(dossier('Fietsen').subject), [item]);

      // From the agenda item: the link back, and another dossier.
      await tap(t, find.text(item));
      expect(find.text('Dossier: Fietsen'), findsOneWidget);
      await tap(t, find.text('In dossier zetten'));
      await tap(t, find.text('Energietransitie'));
      await tap(t, find.text('Nieuw dossier'));
      await t.enterText(find.widgetWithText(TextField, 'Naam'), 'Station');
      await settle(t);
      await tap(t, find.text('Bewaren'));
      await tap(t, find.text('Klaar'));
      expect(c.dossiersOf(named(item).subject).map((d) => d.name),
          ['Energietransitie', 'Fietsen', 'Station']);
    });
  });
}
