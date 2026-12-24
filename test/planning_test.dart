import 'dart:convert';

import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/csv.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/ui/app.dart';
import 'package:openmeeting/ui/doc_thumb.dart';
import 'package:openmeeting/ui/role.dart';

const verkeer = 'Verkeersveiligheid rond de basisschool';
const tuinen = 'Wachtlijst volkstuinen';
const motie = 'Motie Speeltuin Eemdorp blijft';
const warmte = 'Warmteprogramma Eemdal';

/// Written questions, the list of what was submitted, and the long-term
/// agenda.
void main() {
  late InMemoryBackend backend;
  late Store store;
  late Council c;
  final now = DateTime.now();

  setUpAll(() {
    DocThumb.renderPdfs = false;
    return initializeDateFormatting('nl');
  });

  setUp(() async {
    backend = InMemoryBackend();
    store = Store(backend: backend);
    final drives = await seedDemo(store, now: now);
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
  Gremium raad() => c.gremia.firstWhere((g) => g.name == 'Gemeenteraad');
  List<String> agenda() => [for (final l in c.longTermAgenda(now)) l.view.name];

  group('schriftelijke vragen', () {
    test('ask, add the letter, answer', () async {
      await expectLater(
          c.addQuestion(name: '', submittedAt: now), throwsArgumentError);
      final s = await c.addQuestion(
          name: 'Zwerfafval',
          submittedAt: DateTime(2026, 3, 1),
          submitters: [c.drives.me],
          due: DateTime(2026, 3, 31));
      final q = c.question(s)!;
      expect(q.overdue(DateTime(2026, 4, 1)), isTrue);
      expect(q.parent, named(verkeer).getLink(Props.parent));
      final d = await c.addDoc(s, name: 'Brief', url: 'https://example.org');
      expect(c.docs(s).single.subject, d);
      expect(c.driveOf(d), c.drives.council);
      await c.updateFollowUp(s,
          status: FollowUpStatus.afgedaan, note: 'Er komen bakken bij.');
      expect(c.question(s)!.settled, isTrue);
      expect((await c.search('bakken')).single.subject, s);
      await c.deleteTree(s);
      expect(c.doc(d), isNull);
    });

    test('a besloten answer moves out of the open drive', () async {
      final s = named(verkeer).subject;
      final d = await c.addDoc(s, name: 'Antwoord');
      await c.setDocSecrecy(d, Secrecy.besloten);
      expect(c.driveOf(c.doc(d)!.parent), isNot(c.drives.council));
      expect(c.docs(s).single.subject, d);
      expect(c.exportable(c.resource(d)!), isFalse);
    });
  });

  group('ingediend', () {
    test('motions, amendments and questions, newest first', () async {
      final all = c.submissions;
      expect(all.map((s) => s.view.name),
          containsAll([motie, verkeer, tuinen, startsWith('Amendement: ')]));
      for (var i = 1; i < all.length; i++) {
        expect(all[i].when!.isAfter(all[i - 1].when!), isFalse);
      }
    });

    test('also a rejected one, but not of a fractie or in a draft', () async {
      Future<String> add(Iterable<AgendaItem> items) =>
          c.addDoc(items.first.subject, name: 'Motie Z', kind: DocKind.motie);
      Iterable<AgendaItem> of(String meeting) =>
          c.agenda(c.meetings.firstWhere((m) => m.name == meeting).subject);
      final d = await add(of('Commissie Ruimte'));
      await c.recordVote(d, {c.drives.me: Choice.tegen});
      final fractie = await add(of('Fractievergadering Groen Eemdal'));
      final geheim = await add(of('Commissie Stiekem'));
      final subjects = c.submissions.map((s) => s.view.subject);
      expect(subjects, contains(d));
      expect(subjects, isNot(contains(fractie)));
      expect(subjects, isNot(contains(geheim)));
      expect(c.exportable(c.resource(fractie)!), isFalse);
      expect(c.exportable(c.resource(geheim)!), isFalse);
    });
  });

  group('langetermijnagenda', () {
    test('meetings, plans and terms in order; nothing of a closed circle',
        () async {
      final lines = c.longTermAgenda(now);
      final names = agenda();
      expect(names, containsAllInOrder([warmte, 'Kadernota']));
      expect(names, containsAll(['Programmabegroting 2027', verkeer, motie]));
      expect(names, isNot(contains('Evaluatie bibliotheekvoorziening')));
      expect(names, isNot(contains(tuinen)));
      expect(names, isNot(contains('Standpunt begroting 2027')));
      expect(names, isNot(contains('Vertrouwelijke grondaankoop Eemoever')));
      for (var i = 1; i < lines.length; i++) {
        expect(lines[i].when.isBefore(lines[i - 1].when), isFalse);
      }
      expect(
          lines.firstWhere((l) => l.view.name == warmte).dossiers.single.name,
          'Energietransitie');
    });

    test('an old promise that is open stays, an old meeting does not',
        () async {
      final later = DateTime(now.year + 1, now.month + 6);
      final names = [for (final l in c.longTermAgenda(later)) l.view.name];
      expect(names, contains(verkeer));
      expect(names, isNot(contains('Programmabegroting 2027')));
    });

    test('on a concept agenda the plan stays, published it makes way',
        () async {
      final t = named(warmte).subject;
      final m = await c.createMeeting(
          gremium: raad().subject,
          name: 'Raad',
          concept: true,
          start: now.add(const Duration(days: 60)));
      final item = await c.scheduleTopic(t, m);
      expect(c.item(item)!.name, warmte);
      PlanLine line() =>
          c.longTermAgenda(now).singleWhere((l) => l.view.name == warmte);
      expect(line().kind, PlanLineKind.onderwerp);
      await c.publish(m);
      expect(line().kind, PlanLineKind.agendapunt);
      // Off the agenda again: the plan is back.
      await c.deleteItem(item);
      expect(line().kind, PlanLineKind.onderwerp);
    });

    test('plan and change', () async {
      final s = await c.addPlanTopic(
          name: 'Afvalplan',
          month: DateTime(2029, 4, 17),
          gremium: raad().subject);
      expect(c.planTopic(s)!.month, DateTime(2029, 4));
      await c.updatePlanTopic(s,
          name: 'Afvalplan 2030',
          month: DateTime(2030, 1),
          kind: PlanKind.besluit);
      final t = c.planTopic(s)!;
      expect((t.name, t.month, t.kind, t.gremium),
          ('Afvalplan 2030', DateTime(2030), PlanKind.besluit, null));
    });
  });

  test('csv: columns for Excel, no formulas', () async {
    final bytes = csvBytes([
      ['a', 'b;c', 'zeg "ja"'],
      ['=1+1', '', 'é'],
    ]);
    expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
    expect(utf8.decode(bytes.skip(3).toList()),
        'a;"b;c";"zeg ""ja"""\r\n\'=1+1;;é');
  });

  test('a toezegging on a besloten item is not exported', () async {
    final item = named('Inkoop jeugdzorg 2027 tot 2031').subject;
    final s = c.commitments(item).first;
    expect(c.exportable(s.r), isTrue);
    await c.setItemSecrecy(item, Secrecy.besloten);
    expect(c.exportable(c.resource(s.subject)!), isFalse);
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

    Future<void> open(WidgetTester t, Size size, String list) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearAllTestValues);
      await t.pumpWidget(OpenMeetingApp(council: c));
      await settle(t);
      await tap(t, find.text('Zoeken'));
      await tap(t, find.text(list));
    }

    Future<void> check(WidgetTester t) async {
      await expectLater(t, meetsGuideline(textContrastGuideline));
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      t.platformDispatcher.textScaleFactorTestValue = 2;
      await settle(t);
      expect(t.takeException(), isNull);
      t.platformDispatcher.textScaleFactorTestValue = 1;
      await settle(t);
    }

    for (final (name, size) in [
      ('phone', const Size(400, 860)),
      ('desktop', const Size(1280, 800)),
    ]) {
      testWidgets('the guidelines, and 200%: $name', (t) async {
        final handle = t.ensureSemantics();
        viewAsClerk.value = true;
        await open(t, size, 'Langetermijnagenda');
        await check(t);
        await tap(t, find.text('Onderwerp plannen'));
        await check(t);
        await tap(t, find.text('Annuleren'));
        await tap(t, find.byTooltip('Terug'));
        await tap(t, find.text('Ingediend'));
        await check(t);
        await tap(t, find.text('Schriftelijke vragen vastleggen'));
        await check(t);
        await tap(t, find.text('Annuleren'));
        await tap(t, find.text(verkeer));
        await check(t);
        handle.dispose();
      });
    }

    testWidgets('the clerk plans a subject and puts it on an agenda',
        (t) async {
      viewAsClerk.value = true;
      await open(t, const Size(1280, 1000), 'Langetermijnagenda');
      await tap(t, find.text('Onderwerp plannen'));
      await t.enterText(
          find.widgetWithText(TextField, 'Onderwerp'), 'Afvalplan');
      await settle(t);
      await tap(t, find.text('Bewaren'));
      expect(find.text('Afvalplan'), findsOneWidget);
      await tap(t, find.byTooltip('Onderwerp beheren: Afvalplan'));
      await tap(t, find.text('Op een agenda zetten'));
      expect(find.text('Fractievergadering Groen Eemdal'), findsNothing);
      await tap(
          t,
          find.descendant(
              of: find.byType(SimpleDialog),
              matching: find.text('Gemeenteraad')));
      expect(
          c
              .longTermAgenda(now)
              .singleWhere((l) => l.view.name == 'Afvalplan')
              .kind,
          PlanLineKind.agendapunt);
    });

    testWidgets('a member finds submissions per submitter', (t) async {
      await open(t, const Size(1280, 1600), 'Ingediend');
      expect(find.text('Schriftelijke vragen vastleggen'), findsNothing);
      await tap(t, find.text('Op datum'));
      await tap(t, find.text('Op indiener').last);
      expect(find.textContaining('NOOR EL AMRANI'), findsOneWidget);
      expect(find.text('INDIENER NIET INGEVULD'), findsOneWidget);
      await tap(t, find.text(tuinen));
      expect(find.textContaining('Er staan 64 inwoners'), findsOneWidget);
      expect(find.text('Beantwoord'), findsOneWidget);
    });
  });
}
