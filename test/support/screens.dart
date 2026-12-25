// Accessibility of every other screen, sheet and dialog (WCAG 2.2 AA, as far
// as a widget test can see): the recording, comments, votes, the calendar,
// notifications and the clerk's tools. The main tabs are in a11y_test.dart.
import 'dart:io';

import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter/material.dart';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/meldingen.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/recent_docs.dart';
import 'package:openmeeting/data/recent_searches.dart';
import 'package:openmeeting/data/ns.dart';
import 'package:openmeeting/data/office_view.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/data/own_calendar.dart';
import 'package:openmeeting/ui/own_calendar_screen.dart';
import 'package:openmeeting/ui/clerk_log.dart';
import 'package:openmeeting/ui/council_settings.dart';
import 'package:openmeeting/ui/saved_docs.dart';
import 'package:openmeeting/ui/agenda_item_screen.dart';
import 'package:openmeeting/ui/agenda_tools.dart';
import 'package:openmeeting/ui/app.dart';
import 'package:openmeeting/ui/broadcast.dart';
import 'package:atomic_sync_ui/atomic_sync_ui.dart' show AtomicMeetingIngress;
import 'package:openmeeting/ui/decisions_screen.dart';
import 'package:openmeeting/ui/doc_thumb.dart';
import 'package:openmeeting/ui/document_screen.dart';
import 'package:openmeeting/ui/dossiers.dart';
import 'package:openmeeting/ui/drafts_screen.dart';
import 'package:openmeeting/ui/follow_ups.dart';
import 'package:openmeeting/ui/manage.dart';
import 'package:openmeeting/data/migration_source.dart';
import 'package:openmeeting/data/obv.dart';
import 'package:openmeeting/ui/meeting_screen.dart';
import 'package:openmeeting/ui/migration_screen.dart';
import 'package:openmeeting/ui/meldingen_screen.dart';
import 'package:openmeeting/ui/calendar_view.dart';
import 'package:openmeeting/ui/documents_list.dart';
import 'package:openmeeting/ui/export_screen.dart';
import 'package:openmeeting/ui/my_notes.dart';
import 'package:openmeeting/ui/office_screen.dart';
import 'package:openmeeting/ui/people_edit.dart';
import 'package:openmeeting/ui/secrecy_register.dart';
import 'package:openmeeting/ui/who.dart';
import 'package:openmeeting/ui/participants.dart';
import 'package:openmeeting/ui/people_screen.dart';
import 'package:openmeeting/ui/planning.dart';
import 'package:openmeeting/ui/publish.dart';
import 'package:openmeeting/ui/recording.dart';
import 'package:openmeeting/ui/remarks.dart';
import 'package:openmeeting/ui/role.dart';
import 'package:openmeeting/ui/submissions.dart';

import 'a11y.dart';

const _step = Duration(milliseconds: 100);

/// A small council to migrate: a raad with a document without a file, and a
/// test meeting.
final _migration = MigrationAccess(
    ObvLoader((path) async => switch (path) {
          _ when path.startsWith('/api/sources') => {
              'sources': [
                {
                  'key': 'eem',
                  'label': 'Eemdal',
                  'organizationType': 'gemeente'
                }
              ]
            },
          _ when path.startsWith('/api/search') => {
              'results': [
                {'entityId': 'm1'},
                {'entityId': 'm2'}
              ]
            },
          _ => {
              'entityId': path.split('/').last,
              'title': path.endsWith('m1') ? 'Gemeenteraad' : 'Test uitzending',
              'sortDate': '2019-03-07T19:30:00Z',
              'agenda': [
                {
                  'id': 'i-${path.split('/').last}',
                  'title': 'Opening',
                  'documents': [
                    {'id': 'd1', 'name': 'Verslag'}
                  ]
                }
              ],
            },
        }),
    (_) async => throw const NoFile('Geen bestand'));

/// The screens, and per screen either the guidelines or whether it fits.
/// Apart, because the contrast check wants the test font's solid letters and
/// what fits needs real ones.
void screenTests({required bool fits}) {
  late InMemoryBackend backend;
  late Council c;
  late String meeting;
  late Doc voted, plain;
  late String pdf;

  setUpAll(() async {
    DocThumb.renderPdfs = false;
    if (fits) await loadRoboto();
    await initializeDateFormatting('nl');
  });

  setUp(() async {
    FakeVideo.install();
    FakePdf.install();
    // The PDF reader asks where to keep its files.
    TestWidgetsFlutterBinding.ensureInitialized()
        .defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => Directory.systemTemp.path);
    backend = InMemoryBackend();
    final store = Store(backend: backend);
    final drives = await seedDemo(store, now: DateTime.now());
    backend.agent = drives.me;
    final home = (await store.createDrive('Sanne')).subject;
    c = Council(store, drives);
    await c.load();
    final m = Meldingen(store, home, drives: () => c.followDrives);
    c.meldingen = m;
    await m.load();
    // A document with an open vote, one with a closed vote, and a PDF. The
    // first two get a file that is no PDF, so they open as a page.
    final raad = c.gremia.firstWhere((g) => g.name == 'Gemeenteraad');
    meeting = await c.createMeeting(
        gremium: raad.subject,
        name: 'Raadsvergadering over de begroting',
        start: DateTime.now().add(const Duration(days: 1)),
        location: 'Raadzaal');
    final item = await c.addItem(meeting,
        name: 'Programmabegroting', description: 'Bespreken en vaststellen');
    PickedFile file(String name) =>
        PickedFile(name, Uint8List.fromList('%PDF-1.4'.codeUnits));
    final a = await c.addDoc(item, name: '', file: file('Begroting.docx'));
    final b = await c.addDoc(item, name: '', file: file('Verslag.docx'));
    pdf = await c.addDoc(item, name: "", file: file("Voorstel.pdf"));
    await c.openVote(a);
    await c.recordVote(b, {
      for (final (i, m) in c.members.indexed) m.subject: Choice.values[i % 3],
    });
    await c.postRemark(a, 'Kan dit eerder?', to: Audience(c.defaultChannel(a)));
    voted = c.doc(a)!;
    plain = c.doc(b)!;
  });

  tearDown(() {
    viewAsClerk.value = false;
    calendarMode.value = CalendarChoice();
    c.dispose();
    backend.dispose();
  });

  Future<void> pumpApp(WidgetTester tester, Size size,
      {Brightness brightness = Brightness.light, double textScale = 1}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(OpenMeetingApp(
        council: c,
        migration: _migration,
        invite: (claim) async => (server: 'https://example.org', invite: 'x')));
    await tester.pumpAndSettle(_step);
  }

  /// A context under the app's navigator, on the page shown last.
  BuildContext top(WidgetTester tester) =>
      tester.element(find.byType(Scaffold).last);

  Future<void> push(WidgetTester tester, Route<Object?> route) async {
    Navigator.of(top(tester)).push(route).ignore();
    await tester.pumpAndSettle(_step);
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f.first);
    await tester.pumpAndSettle(_step);
    await tester.tap(f.first);
    await tester.pumpAndSettle(_step);
  }

  Future<void> migrate(WidgetTester t) async {
    await push(t, MigrationScreen.route());
    // The screen keeps the last migration, also of an earlier visit.
    for (final back in ['Terug', 'Andere bron']) {
      if (find.text(back).evaluate().isEmpty) continue;
      await tap(t, find.text(back));
    }
    await t.ensureVisible(find.text('Zoek je gemeente'));
    await t.enterText(find.byType(TextField).last, 'eem');
    await t.pumpAndSettle(_step);
    await tap(t, find.text('Eemdal'));
  }

  Recording recording() => c.meetings
      .expand((m) => c.recordings(m.subject))
      .firstWhere((r) => r.chapters.isNotEmpty);

  /// The one with the longest timeline.
  String dossier() => ([...c.dossiers()]..sort((a, b) =>
          c.timeline(b.subject).length.compareTo(c.timeline(a.subject).length)))
      .first
      .subject;

  Future<void> calendar(WidgetTester tester, String mode) async {
    await tap(tester, find.text('Lijst'));
    await tap(tester, find.text(mode));
  }

  Future<void> openRecording(WidgetTester tester, [String? pane]) async {
    await push(tester, RecordingScreen.route(recording().subject, at: 100));
    if (pane != null) await tap(tester, find.textContaining(pane));
  }

  /// An event I signed up for.
  Future<String> event() async {
    final m = await c.createMeeting(
        gremium: c.gremia.firstWhere((g) => g.name == 'Gemeenteraad').subject,
        name: 'Werkbezoek zonnepark',
        start: DateTime.now().add(const Duration(days: 3)),
        location: 'Eemweg 12',
        kind: CalendarKind.evenement,
        text: 'We vertrekken met de bus vanaf het gemeentehuis.',
        signUp: true);
    await c.signUp(m, true);
    return m;
  }

  /// A geheim document with a term that passed, on an item with another.
  Future<void> secret() async {
    await c.setDocSecrecy(voted.subject, Secrecy.geheim);
    await c.describeSecrecy(voted.subject,
        ground: 'Woo 5.1 lid 2 b: economische of financiële belangen',
        reason: 'De onderhandelingen over de grondprijs lopen nog.',
        by: 'College',
        since: DateTime(2026, 1, 5),
        until: DateTime(2026, 6, 1),
        endsWhen: 'De koop is gesloten');
    await c.setDocSecrecy(plain.subject, Secrecy.geheim);
  }

  /// A meeting only the clerk sees yet, with something missing.
  Future<String> concept(WidgetTester tester) async {
    viewAsClerk.value = true;
    return (await tester.runAsync(() async {
      final m = await c.createMeeting(
          gremium: c.gremia.firstWhere((g) => g.name == 'Gemeenteraad').subject,
          name: 'Raad van december',
          start: DateTime.now().add(const Duration(days: 2)),
          concept: true);
      final i = await c.addItem(m, name: 'Vaststellen begroting');
      await c.addDoc(i, name: 'Raadsvoorstel begroting');
      await c.addItem(m, name: 'Kwartelplein');
      return m;
    }))!;
  }

  FollowUp question() => c.followUps.firstWhere((f) => f.isQuestion);

  final screens = <String, Future<void> Function(WidgetTester)>{
    'Zijbalk met laatst geopend': (t) async {
      recentDocs.value =
          RecentDocs(initial: [voted.subject, plain.subject, pdf]);
      addTearDown(() => recentDocs.value = RecentDocs());
      await t.pumpAndSettle(_step);
    },
    'Kalender dag': (t) => calendar(t, 'Dag'),
    'Kalender week': (t) => calendar(t, 'Week'),
    'Kalender maand': (t) => calendar(t, 'Maand'),
    'Opname agenda': (t) => openRecording(t),
    'Opname sprekers': (t) => openRecording(t, 'Sprekers'),
    'Opname transcript': (t) => openRecording(t, 'Transcript'),
    'Opname griffie': (t) async {
      viewAsClerk.value = true;
      await openRecording(t);
    },
    'Opname knippen': (t) async {
      viewAsClerk.value = true;
      await openRecording(t);
      await tap(t, find.byTooltip('Knippen'));
    },
    'Uitzending griffie': (t) async {
      viewAsClerk.value = true;
      BroadcastScreen.refresh = null;
      BroadcastService.current = BroadcastService(
          ingress: (w, m, {name = '', reset = false}) async =>
              const AtomicMeetingIngress(
                  url: 'rtmp://livekit.example/live',
                  streamKey: 'k1',
                  streamUrl: 'rtmp://livekit.example/live/k1'));
      addTearDown(() {
        BroadcastService.current = const BroadcastService();
        BroadcastScreen.refresh = const Duration(seconds: 1);
      });
      await t.runAsync(() => c.startBroadcast(meeting,
          liveUrl: 'https://livekit.example/r/a/index.m3u8',
          mediaUrl: 'https://livekit.example/r/a.mp4',
          egressId: 'EG_1',
          startedAt: DateTime.now().subtract(const Duration(minutes: 12))));
      await push(t, BroadcastScreen.route(meeting));
      await t.runAsync(() async {
        await t.tap(find.byKey(const ValueKey('ingress-show')));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await t.pumpAndSettle(_step);
    },
    'Opname live': (t) async {
      final rec = await t.runAsync(() => c.startBroadcast(meeting,
          liveUrl: 'https://livekit.example/r/b/index.m3u8',
          mediaUrl: 'https://livekit.example/r/b.mp4',
          egressId: 'EG_2'));
      await push(t, RecordingScreen.route(rec!));
    },
    'Opname markeren': (t) async {
      viewAsClerk.value = true;
      await openRecording(t);
      await tap(t, find.textContaining('Markeer op'));
    },
    'Stuk met open stemming': (t) =>
        push(t, DocumentScreen.route(voted.subject)),
    'Stuk met gestemd': (t) async {
      final v = c.votes(voted.subject).single;
      await t.runAsync(() => c.castBallot(v.subject, Choice.tegen));
      await push(t, DocumentScreen.route(voted.subject));
    },
    'Stuk met uitslag': (t) => push(t, DocumentScreen.route(plain.subject)),
    'Stuk als griffie': (t) async {
      viewAsClerk.value = true;
      await push(t, DocumentScreen.route(voted.subject));
    },
    'PDF': (t) => push(t, DocumentScreen.route(pdf)),
    'PDF opslaan': (t) async {
      await t.runAsync(() =>
          c.postRemark(pdf, 'Kijk hier nog naar', to: Audience(Channel.prive)));
      await push(t, DocumentScreen.route(pdf));
      await tap(t, find.byTooltip('Opslaan als PDF'));
    },
    'Mijn aantekeningen': (t) async {
      await t.runAsync(() =>
          c.postRemark(pdf, 'Kijk hier nog naar', to: Audience(Channel.prive)));
      await push(t, MyNotesScreen.route());
    },
    'PDF pen': (t) async {
      await push(t, DocumentScreen.route(pdf));
      await tap(t, find.byTooltip('Pen'));
    },
    'PDF reactie op een plek': (t) async {
      await push(t, DocumentScreen.route(pdf));
      await tap(t, find.byTooltip('Reactie op een plek'));
    },
    'Aantekeningen delen met personen': (t) async {
      await push(t, DocumentScreen.route(pdf));
      await tap(t, find.byTooltip('Reactie op een plek'));
      await tap(t, find.byTooltip('Annoteren voor jezelf (privé)'));
      await tap(t, find.text('Personen kiezen'));
    },
    'Gedeelde reactie': (t) async {
      final to = await c.shareWith([
        for (final m in c.peopleFor(voted.subject).take(3)) m.subject,
      ]);
      await c.postRemark(voted.subject, 'Dienen we samen iets in?', to: to);
      showRemarks(top(t), about: voted.subject, title: voted.name).ignore();
      await t.pumpAndSettle(_step);
    },
    'Word-stuk': (t) => push(
        t,
        MaterialPageRoute<void>(
            builder: (_) => Scaffold(
                appBar: AppBar(title: const Text('Advies')),
                body: OfficeView([
                  for (final f in ['lezen.docx', 'lezen.xlsx', 'lezen.pptx'])
                    ...readOffice((
                      mimetypeOf(f),
                      File('test/fixtures/$f').readAsBytesSync()
                    )),
                ])))),
    'Bewaard': (t) async {
      await c.setSaved(plain.agendaItem!, Channel.prive, true);
      await c.setSaved(plain.agendaItem!, Channel.fractie, true);
      await c.setSaved(voted.subject, Channel.prive, true);
      await c.setSaved(plain.subject, Channel.fractie, true);
      await push(t, SavedDocsScreen.route());
    },
    'Instellingen': (t) => push(t, CouncilSettingsScreen.route()),
    'Overzetten: bron': (t) async {
      await push(t, MigrationScreen.route());
      await t.enterText(find.byType(TextField).last, 'eem');
      await t.pumpAndSettle(_step);
    },
    'Overzetten: keuze': (t) => migrate(t),
    'Overzetten: controle': (t) async {
      await migrate(t);
      await tap(t, find.textContaining('overzetten').last);
      expect(find.text('Overgezet, maar niet alles klopt.'), findsOneWidget);
    },
    'Welkom': (t) async {
      await c.setBrandColor('#F2C200');
      await c.saveSettings(
          welcomeText: 'Welkom bij de raad. Hier vind je alle stukken.',
          learningUrl: 'https://leren.example.nl',
          downloadsOff: false);
      await push(t, WelcomeScreen.route());
    },
    'Uitslag invoeren': (t) => push(
        t,
        MaterialPageRoute<void>(
            builder: (_) => ManualVoteScreen(doc: plain.subject))),
    'Reacties': (t) async {
      showRemarks(top(t), about: voted.subject, title: voted.name).ignore();
      await t.pumpAndSettle(_step);
    },
    'Reactie typen': (t) async {
      showRemarks(top(t), about: voted.subject, title: voted.name).ignore();
      await t.pumpAndSettle(_step);
      await t.enterText(find.byType(TextField).last, 'Eens');
      await t.pumpAndSettle(_step);
    },
    'Zoekresultaten': (t) async {
      await tap(t, find.text('Zoeken'));
      await t.enterText(find.byType(TextField).first, 'jeugd');
      await t.pumpAndSettle(_step);
    },
    'Eerder gezocht': (t) async {
      recentSearches.value = RecentSearches(
          initial: ['omgevingsvisie', '"sociaal domein" -jeugd OR wmo']);
      addTearDown(() => recentSearches.value = RecentSearches());
      await tap(t, find.text('Zoeken'));
    },
    'Zoeken in opnames': (t) async {
      await tap(t, find.text('Zoeken'));
      await t.enterText(find.byType(TextField).first, 'de');
      await t.pumpAndSettle(_step);
    },
    'Zoekresultaten in een bestand': (t) async {
      await t.runAsync(() async {
        final f = c.fileOf(c.doc(pdf)!)!.r;
        f.set(AtomicNs.textContent,
            'Voorblad\fHet college vraagt een krediet voor het fietspad langs de rivier en de brug bij het station.');
        await f.save();
      });
      await tap(t, find.text('Zoeken'));
      await t.enterText(find.byType(TextField).first, 'fietspad');
      await t.pumpAndSettle(_step);
    },
    'Meldingen instellen': (t) =>
        push(t, MeldingenSettingsScreen.route(c.meldingen!)),
    'Eigen agenda': (t) async {
      // Made in there too: its futures wait for the clock they start under.
      final own = (await t.runAsync(() async {
        final own = OwnCalendar(c, c.meldingen!.homeDrive,
            origin: 'https://raad.example', fetch: (_) async => true);
        await own.turn(true);
        return own;
      }))!;
      addTearDown(own.dispose);
      await push(t, OwnCalendarScreen.route(own));
      expect(find.text('Link kopiëren'), findsOneWidget);
    },
    'Attendering sturen': (t) async {
      showAttenderen(top(t), about: voted.subject, title: voted.name).ignore();
      await t.pumpAndSettle(_step);
    },
    'Leden en rollen': (t) =>
        push(t, MaterialPageRoute<void>(builder: (_) => const PeopleScreen())),
    'Vergadering als griffie': (t) async {
      viewAsClerk.value = true;
      final m = c.meetings.firstWhere((m) => m.name == 'Commissie Ruimte');
      await push(t, MeetingScreen.route(m.subject));
    },
    'Nieuwe vergadering': (t) => push(t, MeetingEditor.route()),
    'Geheime commissie': (t) => push(t, GremiumEditor.route()),
    'Agendapunt toevoegen': (t) async {
      showItemEditor(top(t), meeting: c.meetings.first.subject).ignore();
      await t.pumpAndSettle(_step);
    },
    'Stuk toevoegen': (t) async {
      showDocEditor(top(t), item: voted.agendaItem!).ignore();
      await t.pumpAndSettle(_step);
    },
    'Stukken per soort': (t) => push(t, DocumentsListScreen.route()),
    'Evenement': (t) async {
      final m = (await t.runAsync(event))!;
      await push(t, MeetingScreen.route(m));
    },
    'Evenement bewerken': (t) async {
      viewAsClerk.value = true;
      final m = (await t.runAsync(event))!;
      await push(t, MeetingEditor.route(m));
    },
    'Nieuw lid': (t) => push(t, MemberEditor.route()),
    'Lid bewerken': (t) => push(t, MemberEditor.route(c.drives.me)),
    'Persoonsgegevens': (t) => push(t, PersonalDataScreen.route(c.drives.me)),
    'Gremium toevoegen': (t) async {
      editGremium(top(t)).ignore();
      await t.pumpAndSettle(_step);
    },
    'Gegevens exporteren': (t) => push(t, ExportScreen.route()),
    'Wie is wie': (t) => push(t, WhoScreen.route()),
    'Profiel': (t) => push(t, ProfileScreen.ofMember(c.drives.me)),
    'Stemgedrag fractie': (t) => push(t, ProfileScreen.ofParty(c.me.party)),
    'Geheimhouding': (t) async {
      viewAsClerk.value = true;
      await t.runAsync(secret);
      await push(t, SecrecyRegisterScreen.route());
    },
    'Logboek': (t) async {
      viewAsClerk.value = true;
      await t.runAsync(secret);
      await push(t, ClerkLogScreen.route());
    },
    'Geheimhouding vastleggen': (t) async {
      viewAsClerk.value = true;
      await t.runAsync(secret);
      showSecrecyEditor(top(t), voted.subject).ignore();
      await t.pumpAndSettle(_step);
    },
    'Stuk verplaatsen': (t) async {
      viewAsClerk.value = true;
      await push(t, AgendaItemScreen.route(voted.agendaItem!));
      await tap(t, find.byTooltip('Stuk beheren'));
      await tap(t, find.text('Naar ander agendapunt'));
    },
    'Stukken zonder agendapunt': (t) async {
      viewAsClerk.value = true;
      final m = c.meetingOfDoc(voted)!.subject;
      // The fits test opens it twice.
      await t.runAsync(() async {
        if (c.docs(m, withHeld: true).isNotEmpty) return;
        await c.addDoc(m, name: 'Presentatie', heldBack: true);
        await c.addDoc(voted.agendaItem!, name: 'Memo', heldBack: true);
      });
      await push(t, MeetingScreen.route(m));
      await t.scrollUntilVisible(find.text('Presentatie'), 200,
          scrollable: find
              .descendant(
                  of: find.byType(MeetingScreen),
                  matching: find.byType(Scrollable))
              .first);
      await t.pumpAndSettle(_step);
    },
    'Vergaderreeks': (t) async {
      final m = c.meeting(await concept(t))!;
      await t
          .runAsync(() => c.setStandardAgenda(m.gremium!, c.agenda(m.subject)));
      await push(t, MeetingEditor.route());
      await tap(t, find.text('Niet'));
      await tap(t, find.text('Elke maand').last);
    },
    'Geheime vergadering bewerken': (t) async {
      final m = await concept(t);
      await t.runAsync(() => c.setMeetingSecrecy(m, Secrecy.geheim));
      await push(t, MeetingEditor.route(m));
    },
    'Overnemen uit': (t) async {
      showCopyItems(top(t), await concept(t)).ignore();
      await t.pumpAndSettle(_step);
    },
    'Agendapunten overnemen': (t) async {
      showCopyItems(top(t), await concept(t)).ignore();
      await t.pumpAndSettle(_step);
      await tap(t, find.text('Raadsvergadering over de begroting').last);
    },
    'Standaardagenda': (t) async {
      showStandardAgenda(top(t), c.meeting(await concept(t))!).ignore();
      await t.pumpAndSettle(_step);
    },
    'Deelnemers kiezen': (t) async {
      final m = c.meeting(await concept(t))!;
      pickParticipants(top(t),
          gremium: m.gremium,
          now: [for (final p in c.participants(m)) p.subject]).ignore();
      await t.pumpAndSettle(_step);
    },
    'Agendapunt samenvoegen': (t) async {
      final m = await concept(t);
      showMergeItem(top(t), c.agenda(m).last).ignore();
      await t.pumpAndSettle(_step);
    },
    'Concept': (t) async => push(t, MeetingScreen.route(await concept(t))),
    'Concept publiceren': (t) async {
      final m = await concept(t);
      showPublish(top(t), m).ignore();
      await t.pumpAndSettle(_step);
    },
    'Besluitenlijst': (t) => push(t, DecisionsScreen.route(meeting)),
    'Besluitenlijst invullen': (t) async {
      viewAsClerk.value = true;
      await push(t, DecisionsScreen.route(meeting));
    },
    'Dossier': (t) => push(t, DossierScreen.route(dossier())),
    'Dossier als griffie': (t) async {
      viewAsClerk.value = true;
      await push(t, DossierScreen.route(dossier()));
    },
    'Dossier zoeken zonder resultaat': (t) async {
      await push(t, DossierScreen.route(dossier()));
      await t.enterText(find.byType(TextField).last, 'xyzzy');
      await t.pumpAndSettle(_step);
    },
    'In dossier zetten': (t) async {
      viewAsClerk.value = true;
      await t.pumpAndSettle(_step);
      showDossierPicker(top(t), voted.agendaItem!).ignore();
      await t.pumpAndSettle(_step);
    },
    'Afhandeling': (t) => push(t, FollowUpsScreen.route()),
    'Afhandeling als griffie': (t) async {
      viewAsClerk.value = true;
      await push(t, FollowUpsScreen.route());
    },
    'Afhandeling bijwerken': (t) async {
      viewAsClerk.value = true;
      showFollowUpEditor(top(t),
          c.followUps.firstWhere((f) => !f.isMotion && !f.isQuestion)).ignore();
      await t.pumpAndSettle(_step);
    },
    'Motie als griffie': (t) async {
      viewAsClerk.value = true;
      await push(
          t,
          DocumentScreen.route(
              c.followUps.firstWhere((f) => f.isMotion).subject));
    },
    'Agendapunt met toezegging': (t) => push(
        t,
        AgendaItemScreen.route(c.followUps
            .firstWhere((f) => !f.isMotion && !f.isQuestion)
            .parent!)),
    'Ingediend': (t) => push(t, SubmissionsScreen.route()),
    'Schriftelijke vragen': (t) =>
        push(t, QuestionScreen.route(question().subject)),
    'Schriftelijke vragen als griffie': (t) async {
      viewAsClerk.value = true;
      await push(t, QuestionScreen.route(question().subject));
    },
    'Schriftelijke vragen vastleggen': (t) async {
      viewAsClerk.value = true;
      await push(t, SubmissionsScreen.route());
      await tap(t, find.text('Schriftelijke vragen vastleggen'));
    },
    'Langetermijnagenda': (t) => push(t, LongTermScreen.route()),
    'Langetermijnagenda als griffie': (t) async {
      viewAsClerk.value = true;
      await push(t, LongTermScreen.route());
    },
    'Onderwerp plannen': (t) async {
      viewAsClerk.value = true;
      await push(t, LongTermScreen.route());
      await tap(t, find.text('Onderwerp plannen'));
    },
    'Kies een agendapunt': (t) async {
      pickAgendaItem(top(t)).ignore();
      await t.pumpAndSettle(_step);
    },
  };

  for (final MapEntry(key: name, value: open) in screens.entries) {
    group(name, () {
      for (final (device, size) in [
        if (!fits) ...[
          ('phone', const Size(400, 860)),
          ('desktop', const Size(1280, 800)),
        ],
      ]) {
        for (final brightness in Brightness.values) {
          testWidgets('meets the guidelines: $device, ${brightness.name}',
              (tester) async {
            final handle = tester.ensureSemantics();
            await pumpApp(tester, size, brightness: brightness);
            await open(tester);
            final found = await audit(tester, name,
                dense: name == 'Kalender week' && device == 'phone');
            handle.dispose();
            expect(found, isEmpty, reason: found.join('\n\n'));
          });
        }
      }

      // 1.4.4 text at 200%, 1.4.10 a window as narrow as 320, and 1.3.4 a
      // phone on its side: nothing overflows, and what fits at the usual
      // size is not cut off with larger text.
      for (final (what, size, scale) in [
        if (fits) ...[
          ('text at 200%, phone', const Size(400, 860), 2.0),
          ('text at 200%, desktop', const Size(1280, 800), 2.0),
          ('320 wide', const Size(320, 640), 1.0),
          ('phone on its side', const Size(860, 400), 1.0),
        ],
      ]) {
        testWidgets('fits: $what', (tester) async {
          final errors = <String>[];
          final old = FlutterError.onError;
          FlutterError.onError =
              (d) => errors.add(d.toString().split('\n').take(12).join('\n'));
          var before = <String>{};
          if (scale > 1) {
            await pumpApp(tester, size);
            await open(tester);
            before = cutOff();
            await tester.pumpWidget(const SizedBox());
            calendarMode.value = CalendarChoice();
            viewAsClerk.value = false;
          }
          await pumpApp(tester, size, textScale: scale);
          await open(tester);
          FlutterError.onError = old;
          expect(errors, isEmpty, reason: errors.join('\n\n'));
          final lost = scale > 1 ? cutOff().difference(before) : const {};
          expect(lost, isEmpty, reason: 'cut off: $lost');
        });
      }
    });
  }
}
