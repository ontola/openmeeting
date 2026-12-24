// One document on more than one agenda, without a copy.
import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/ui/agenda_item_screen.dart';
import 'package:openmeeting/ui/app.dart';
import 'package:openmeeting/ui/decisions_screen.dart';
import 'package:openmeeting/ui/doc_thumb.dart';
import 'package:openmeeting/ui/role.dart';

void main() {
  late InMemoryBackend backend;
  late Store store;
  late Council c;
  // A document of a committee, and an item of the council a week later.
  late String committee, item, doc, council, target;

  setUpAll(() {
    DocThumb.renderPdfs = false;
    return initializeDateFormatting('nl');
  });

  Gremium gremium(GremiumKind kind) =>
      c.gremia.firstWhere((g) => g.kind == kind && !g.secret);

  Future<String> meeting(GremiumKind kind, int days, {bool concept = false}) =>
      c.createMeeting(
          gremium: gremium(kind).subject,
          name: kind == GremiumKind.raad ? 'Raad' : 'Commissie',
          start: DateTime.now().add(Duration(days: days)),
          concept: concept);

  setUp(() async {
    backend = InMemoryBackend();
    store = Store(backend: backend);
    final drives = await seedDemo(store, now: DateTime.now());
    backend.agent = drives.me;
    c = Council(store, drives);
    await c.load();
    committee = await meeting(GremiumKind.commissie, 20);
    item = await c.addItem(committee, name: 'Zwembad');
    doc = await c.addDoc(item, name: 'Voorstel zwembad', url: 'https://x.nl/a');
    council = await meeting(GremiumKind.raad, 27);
    target = await c.addItem(council, name: 'Zwembad vaststellen');
  });

  tearDown(() {
    viewAsClerk.value = false;
    c.dispose();
    backend.dispose();
  });

  test('is on both agendas and can be taken off one', () async {
    await c.linkDoc(doc, target);
    expect(c.docs(item).single.subject, doc);
    expect(c.docs(target).single.subject, doc);
    expect(c.meetingOfDoc(c.doc(doc)!)!.subject, committee);
    expect([for (final p in c.placesOf(c.doc(doc)!)) p.$1], [item, target]);
    expect(c.allDocs.where((d) => d.subject == doc), hasLength(1));
    await expectLater(c.linkDoc(doc, target), throwsStateError);
    await c.unlinkDoc(doc, target);
    expect(c.docs(target), isEmpty);
    expect(c.docs(item), hasLength(1));
  });

  test('each meeting has its own vote with its own voters', () async {
    await c.linkDoc(doc, target);
    final first = await c.openVote(doc);
    expect(c.votersOf(first.subject), gremium(GremiumKind.commissie).members);
    await c.closeVote(first.subject);
    await c.setMeetingEnded(committee, true);
    final second = await c.openVote(doc);
    expect(c.meetingAbout(second.subject)!.subject, council);
    expect(c.votersOf(second.subject),
        isNot(gremium(GremiumKind.commissie).members));
    await c.closeVote(second.subject);
    final d = c.doc(doc)!;
    expect(c.votesAt(item, d).map((v) => v.subject), [first.subject]);
    expect(c.votesAt(target, d).map((v) => v.subject), [second.subject]);
    for (final m in [committee, council]) {
      expect('Stemming over'.allMatches(decisionsText(c, c.meeting(m)!)),
          hasLength(1));
    }
  });

  test('stays when its own agenda item goes, and leaves no dead link',
      () async {
    await c.linkDoc(doc, target);
    await c.deleteItem(item);
    expect(c.docs(target).single.subject, doc);
    expect(c.item(target)!.linkedDocs, isEmpty);
    expect(c.meetingOfDoc(c.doc(doc)!)!.subject, council);

    final other = await c.addItem(committee, name: 'Terugblik');
    await c.linkDoc(doc, other);
    await c.deleteTree(doc);
    expect(c.item(other)!.linkedDocs, isEmpty);
  });

  test('what is concept, geheim or of a closed group stays where it is',
      () async {
    final concept = await c.addDoc(item, name: 'Later', heldBack: true);
    expect(c.linkBlocked(concept, target), isNotNull);
    await c.setDocSecrecy(doc, Secrecy.geheim);
    expect(c.linkBlocked(doc, target), isNotNull);
    expect([for (final d in c.linkableDocs(target)) d.subject],
        isNot(contains(doc)));
    final closed = await meeting(GremiumKind.fractie, 10);
    final own = await c.addDoc(closed, name: 'Fractiestuk');
    expect(c.linkBlocked(own, target), isNotNull);
  });

  test('cannot go back to concept while it is on another agenda', () async {
    await c.linkDoc(doc, target);
    expect(c.holdBlocked(doc), contains('andere agenda'));
    expect(c.unpublishBlocked(committee), contains('andere agenda'));
    expect(c.unpublishBlocked(council), isNull);
    await c.unpublish(council);
    expect(c.isConcept(doc), isFalse);
    expect(c.docs(target).single.subject, doc);
  });

  test('a concept agenda is not named on the document', () async {
    final concept = await meeting(GremiumKind.raad, 40, concept: true);
    final i = await c.addItem(concept, name: 'Nog niet bekend');
    await c.linkDoc(doc, i);
    final r = c.resource(doc)!;
    expect(r.props.values.map((v) => '$v').join(), isNot(contains(i)));
  });

  testWidgets('the clerk links and unlinks a document', (t) async {
    viewAsClerk.value = true;
    t.view.physicalSize = const Size(1200, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(OpenMeetingApp(council: c));
    await t.pumpAndSettle();
    t
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(AgendaItemScreen.route(target));
    await t.pumpAndSettle();
    await t.tap(find.text('Stuk van een andere agenda'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Zoeken'), 'zwembad voor');
    await t.pumpAndSettle();
    await t.tap(find.text('Voorstel zwembad'));
    await t.pumpAndSettle();
    expect(c.docs(target).single.subject, doc);
    expect(find.textContaining('Uit Commissie'), findsOneWidget);
    await t.tap(find.byTooltip('Van deze agenda halen'));
    await t.pumpAndSettle();
    expect(c.docs(target), isEmpty);
  });
}
