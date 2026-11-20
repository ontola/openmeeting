import 'package:atomic_store/atomic_store.dart';
import 'package:atomic_store/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/meldingen.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/ns.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/ui/app.dart';
import 'package:openmeeting/ui/meldingen_screen.dart';
import 'package:openmeeting/ui/role.dart';

void main() {
  late InMemoryBackend backend;
  late Store store;
  late Council c;
  late String home;

  setUp(() async {
    backend = InMemoryBackend();
    store = Store(backend: backend);
    final drives = await seedDemo(store, now: DateTime(2026, 10, 30, 15));
    backend.agent = drives.me;
    home = (await store.createDrive('Sanne')).subject;
    c = Council(store, drives);
    await c.load();
    final m = Meldingen(store, home, drives: () => c.followDrives);
    c.meldingen = m;
    await m.load();
  });

  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  Future<Inbox> inbox() => Inbox.open(store, home);

  test('the first time every topic is on, for each council drive', () async {
    final m = c.meldingen!;
    expect(m.topics, Topic.values.toSet());
    final follows = await (await inbox()).follows();
    // Meetings, documents, decisions and vote outcomes on every council
    // drive I read (the demo has a geheime commissie too).
    expect(follows.map((f) => f.about).toSet(), c.followDrives.toSet());
    expect(c.followDrives, contains(c.drives.council));
    expect(follows, hasLength(4 * c.followDrives.length));
    final meetings =
        follows.firstWhere((f) => f.resource.name == Topic.vergaderingen.key);
    expect(meetings.classes, [AtomicNs.meeting]);
    expect(meetings.properties, contains(OmProp.startsAt));
    expect((await inbox()).language, 'nl');
  });

  test('a topic off removes its follows; a new drive gets followed', () async {
    final m = c.meldingen!;
    await m.setTopic(Topic.besluiten, false);
    expect(m.topics, {Topic.vergaderingen, Topic.stukken});
    final before = c.followDrives.length;
    expect(await (await inbox()).follows(), hasLength(2 * before));

    // A besloten document makes the confidential drive; it is followed too.
    final doc = c.meetings
        .expand((x) => c.agenda(x.subject))
        .expand((i) => c.docs(i.subject))
        .first;
    await c.setDocSecrecy(doc.subject, Secrecy.besloten);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final abouts = {for (final f in await (await inbox()).follows()) f.about};
    expect(c.followDrives, hasLength(before + 1));
    expect(abouts, c.followDrives.toSet());
  });

  test('mail settings are kept on the Inbox', () async {
    await c.meldingen!.setEmail('sanne@eemdal.test', EmailFrequency.daily);
    final i = await inbox();
    expect(i.email, 'sanne@eemdal.test');
    expect(i.emailFrequency, EmailFrequency.daily);
  });

  test('an attendering goes to the chosen members who use the app', () async {
    final doc = c.meetings
        .expand((x) => c.agenda(x.subject))
        .expand((i) => c.docs(i.subject))
        .first;
    final others = c.members.where((x) => x.subject != c.drives.me).take(3);
    // Only members who signed in (have an agent) can be told.
    final signedIn = others.first;
    signedIn.r.set(OmProp.agent, const LinkValue('did:ad:agent:henk'));
    await signedIn.r.save();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(c.reachable.map((x) => x.subject), contains(signedIn.subject));

    await c.sendAttendering(
        about: doc.subject,
        title: 'Nieuwe versie',
        cards: others.map((x) => x.subject),
        body: 'Graag lezen',
        actionRequired: true);
    final children = await (await store.getResource(doc.subject)).children();
    final a = children.singleWhere((r) => r.isA(NotifyNs.announcement));
    expect(a.getLinks(NotifyNs.recipients), ['did:ad:agent:henk']);
    expect(a.getLink(NotifyNs.about), doc.subject);
    expect(a.get(NotifyNs.actionRequired), const BooleanValue(true));
  });

  test('a notification from the server shows in Voor jou and can be read',
      () async {
    final i = await inbox();
    final meeting = c.meetings.first;
    await store.newResource(parent: i.subject, isA: [
      NotifyNs.notification
    ], props: {
      Props.name: 'Gewijzigd: ${meeting.name}',
      NotifyNs.about: LinkValue(meeting.subject),
      NotifyNs.notificationKind: const StringValue('changed'),
      NotifyNs.changedProperties:
          const ArrayValue([LinkValue(OmProp.startsAt)]),
      NotifyNs.occurredAt:
          TimestampValue(DateTime(2026, 10, 30, 14).millisecondsSinceEpoch),
      NotifyNs.notificationSource: const LinkValue('did:ad:test:event'),
    }).save();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final m = c.meldingen!;
    expect(m.unread, 1);
    expect(changeLabel(m.items.single), 'Verplaatst');
    await m.markRead(m.items.single);
    expect(m.unread, 0);
  });

  testWidgets('the settings screen and the attendering sheet', (tester) async {
    await tester.binding.setSurfaceSize(const Size(500, 1000));
    await tester.pumpWidget(OpenMeetingApp(council: c));
    await tester.pump();
    final m = c.meldingen!;
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MeldingenSettingsScreen.route(m));
    await tester.pumpAndSettle();
    expect(find.text('Vergaderingen'), findsOneWidget);
    expect(find.text('Dagelijks'), findsOneWidget);
    await tester.tap(find.text('Besluiten en uitslagen'));
    await tester.pumpAndSettle();
    expect(m.topics.contains(Topic.besluiten), isFalse);

    nav.pop();
    await tester.pumpAndSettle();
    viewAsClerk.value = true;
    final meeting = c.myMeetings.first;
    showAttenderen(tester.element(find.byType(HomeShell)),
        about: meeting.subject, title: meeting.name);
    await tester.pumpAndSettle();
    expect(find.text('Attendering sturen'), findsOneWidget);
    expect(find.text('Iedereen'), findsOneWidget);
    viewAsClerk.value = false;
    await tester.binding.setSurfaceSize(null);
  });
}
