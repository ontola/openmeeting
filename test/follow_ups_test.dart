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
import 'package:openmeeting/ui/follow_ups.dart';
import 'package:openmeeting/ui/role.dart';

const speeltuinen =
    'De raad krijgt een overzicht van het onderhoud aan alle speeltuinen';
const wachttijden =
    'De raad ontvangt de cijfers over de wachttijden per aanbieder';
const bezoek =
    'De bezoekcijfers van de bibliotheek komen als bijlage bij het verslag';
const verkeer = 'Verkeersveiligheid rond de basisschool';
const tuinen = 'Wachtlijst volkstuinen';
const motie = 'Motie Speeltuin Eemdorp blijft';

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
    final drives = await seedDemo(store, now: DateTime.now());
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

  group('data', () {
    test('open first by term, settled last', () async {
      expect(c.followUps.map((f) => f.name),
          [speeltuinen, verkeer, wachttijden, motie, bezoek, tuinen]);
      final now = DateTime.now();
      expect(c.followUps.where((f) => f.overdue(now)).map((f) => f.name),
          [speeltuinen]);
    });

    test('the last day itself is not late', () async {
      final item = named('Inkoop jeugdzorg 2027 tot 2031').subject;
      final day = DateTime(2026, 5, 10);
      final f = c.followUp(await c.addCommitment(item, name: 'X', due: day))!;
      expect(f.overdue(DateTime(2026, 5, 10, 23)), isFalse);
      expect(f.overdue(DateTime(2026, 5, 11)), isTrue);
    });

    test('record, settle, open again', () async {
      final item = named('Inkoop jeugdzorg 2027 tot 2031').subject;
      final koen = named('Koen van Leeuwen').subject;
      await expectLater(c.addCommitment(item, name: ' '), throwsArgumentError);
      final s = await c.addCommitment(item,
          name: 'Brief over tarieven', responsible: koen);
      expect(c.commitments(item).map((f) => f.name),
          [wachttijden, 'Brief over tarieven']);
      expect(c.meetingAbout(s)!.name, 'Commissie Samenleving');

      await c.updateFollowUp(s,
          status: FollowUpStatus.afgedaan, note: 'Brief van 3 maart');
      expect(c.followUp(s)!.settledAt, isNotNull);
      expect(c.followUp(s)!.responsible, isNull);

      final again = Council(store, c.drives);
      await again.load();
      expect(again.followUp(s)!.settled, isTrue);
      expect(again.followUp(s)!.note, 'Brief van 3 maart');
      again.dispose();

      await c.updateFollowUp(s, status: FollowUpStatus.loopt);
      expect(c.followUp(s)!.settledAt, isNull);
      expect(c.followUp(s)!.note, isEmpty);
    });

    test('a motion is followed once carried, not when rejected', () async {
      final item = named('Zonnepark De Hooge Weide');
      final agenda = c.all.firstWhere((r) =>
          r.isA(OmClass.agendaItem) &&
          r.getString(Props.name) == item.getString(Props.name));
      Future<String> vote(String name, Choice choice) async {
        final d =
            await c.addDoc(agenda.subject, name: name, kind: DocKind.motie);
        expect(c.followUp(d), isNull);
        await c.recordVote(
            d, {for (final m in c.members.take(5)) m.subject: choice});
        return d;
      }

      final yes = await vote('Motie A', Choice.voor);
      final no = await vote('Motie B', Choice.tegen);
      expect(c.followUp(yes)!.status, FollowUpStatus.open);
      expect(c.followUp(no), isNull);
      // The title of a motion is the document's own.
      await c.updateFollowUp(yes, name: 'Anders', status: FollowUpStatus.loopt);
      expect(c.doc(yes)!.name, 'Motie A');
      // An amendment is worked into the proposal: nothing to follow.
      final a = await c.addDoc(agenda.subject,
          name: 'Amendement', kind: DocKind.amendement);
      await c.recordVote(a, {c.drives.me: Choice.voor});
      expect(c.followUp(a), isNull);
    });

    test('submitters', () async {
      final d = c.doc(named(motie).subject)!;
      expect(c.submittersOf(d).map((m) => m.name),
          ['Sanne de Vries', 'Ayşe Yilmaz']);
      await c.setSubmitters(d.subject, [c.drives.me]);
      expect(c.submittersOf(c.doc(d.subject)!), hasLength(1));
      await c.setSubmitters(d.subject, []);
      expect(c.submittersOf(c.doc(d.subject)!), isEmpty);
    });

    test('goes along when a concept meeting is published', () async {
      final m = await c.createMeeting(
          gremium: c.gremia.first.subject,
          name: 'Extra raad',
          concept: true,
          start: DateTime.now().add(const Duration(days: 5)));
      final item = await c.addItem(m, name: 'Vragenuur');
      final s = await c.addCommitment(item, name: 'Cijfers volgen');
      expect(c.isConcept(m), isTrue);
      expect(c.driveOf(s), isNot(c.drives.council));
      // Not in a dossier the council reads while it is a concept.
      expect(c.canBeInDossier(item), isFalse);
      await c.publish(m);
      expect(c.driveOf(s), c.drives.council);
      expect(c.canBeInDossier(item), isTrue);
    });

    test('found in search; gone with its meeting', () async {
      final hits = await c.search('wachttijden',
          filter: const SearchFilter(types: {SearchType.toezegging}));
      expect(hits.single.getString(Props.name), wachttijden);
      final item = c.item(hits.single.getLink(Props.parent))!;
      await c.deleteTree(c.meetingOf(item)!.subject);
      expect(c.followUps.map((f) => f.name),
          [speeltuinen, verkeer, motie, tuinen]);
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

    Future<void> open(WidgetTester t, Size size) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      await t.pumpWidget(OpenMeetingApp(council: c));
      await settle(t);
      await tap(t, find.text('Zoeken'));
      await tap(t, find.text('Afhandeling'));
    }

    for (final (name, size) in [
      ('phone', const Size(400, 860)),
      ('desktop', const Size(1280, 800)),
    ]) {
      testWidgets('meets the guidelines and fits at 200%: $name', (t) async {
        final handle = t.ensureSemantics();
        viewAsClerk.value = true;
        await open(t, size);
        for (final dialog in [false, true]) {
          if (dialog) {
            await tap(t, find.byTooltip('Afhandeling bijwerken: $speeltuinen'));
          }
          await expectLater(t, meetsGuideline(textContrastGuideline));
          await expectLater(t, meetsGuideline(androidTapTargetGuideline));
          await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
          t.platformDispatcher.textScaleFactorTestValue = 2;
          await settle(t);
          expect(t.takeException(), isNull);
          t.platformDispatcher.textScaleFactorTestValue = 1;
          await settle(t);
        }
        handle.dispose();
      });
    }

    testWidgets('filters by status and groups per meeting', (t) async {
      await open(t, const Size(1280, 800));
      Finder tile(String s) => find.descendant(
          of: find.byType(FollowUpTile), matching: find.text(s));
      expect(tile(bezoek), findsNothing);
      expect(find.byIcon(Icons.edit_outlined), findsNothing);
      await tap(t, find.text('Niet afgedaan'));
      await tap(t, find.text('Afgedaan').last);
      expect(tile(bezoek), findsOneWidget);
      expect(tile(speeltuinen), findsNothing);
      await tap(t, find.text('Op termijn'));
      await tap(t, find.text('Per vergadering').last);
      expect(find.textContaining('COMMISSIE SAMENLEVING'), findsOneWidget);
      // Opens the agenda item where it was said.
      await tap(t, tile(bezoek));
      expect(find.text('Evaluatie bibliotheekvoorziening'), findsWidgets);
    });

    testWidgets('the clerk settles one and records one', (t) async {
      viewAsClerk.value = true;
      await open(t, const Size(1280, 1000));
      await tap(t, find.byTooltip('Afhandeling bijwerken: $speeltuinen'));
      await tap(t, find.byType(DropdownButtonFormField<FollowUpStatus>));
      await tap(t, find.text('Afgedaan').last);
      await t.enterText(
          find.widgetWithText(TextField, 'Hoe is het afgedaan?'), 'Per brief');
      await settle(t);
      await tap(t, find.text('Bewaren'));
      final f = c.followUp(named(speeltuinen).subject)!;
      expect(f.settled, isTrue);
      expect(f.note, 'Per brief');
      expect(f.responsible, named('Koen van Leeuwen').subject);

      await tap(t, find.text(motie));
      expect(
          find.textContaining('Sanne de Vries (Groen Eemdal)'), findsOneWidget);
      expect(find.text('AFHANDELING'), findsOneWidget);
    });
  });
}
