import 'package:atomic_sync/testing.dart';
import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync_ui/atomic_sync_ui.dart'
    show
        AtomicCallRefusal,
        AtomicCallRefused,
        AtomicMeetingIngress,
        AtomicMeetingRecording,
        AtomicPortalError;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:openmeeting/account.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/ui/app.dart';
import 'package:openmeeting/ui/broadcast.dart';
import 'package:openmeeting/ui/recording.dart';
import 'package:openmeeting/ui/role.dart';

import 'support/a11y.dart';

/// A live broadcast from the meeting hall: the clerk connects the encoder,
/// starts and stops, marks live; viewers watch it, live or from the start;
/// afterwards the clerk cuts it.
void main() {
  late InMemoryBackend backend;
  late Council c;
  late String meeting;

  setUpAll(() => initializeDateFormatting('nl'));

  setUp(() async {
    backend = InMemoryBackend();
    final store = Store(backend: backend);
    final drives = await seedDemo(store, now: DateTime.now());
    backend.agent = drives.me;
    c = Council(store, drives);
    await c.load();
    meeting = await c.createMeeting(
        gremium: c.gremia.firstWhere((g) => g.name == 'Gemeenteraad').subject,
        name: 'Raadsvergadering',
        start: DateTime.now(),
        location: 'Raadzaal');
    await c.addItem(meeting, name: 'Opening');
    await c.addItem(meeting, name: 'Begroting');
  });

  tearDown(() {
    viewAsClerk.value = false;
    BroadcastService.current = const BroadcastService();
    BroadcastScreen.refresh = const Duration(seconds: 1);
    c.dispose();
    backend.dispose();
  });

  group('cutting', () {
    test('cut stretches join and keep their order', () {
      expect(
          Cut.merge([const Cut(50, 60), const Cut(10, 20), const Cut(15, 30)]),
          [const Cut(10, 30), const Cut(50, 60)]);
    });

    test('the player skips what was cut and stops at the end', () async {
      final rec = await c.startBroadcast(meeting,
          liveUrl: 'https://lk/r/a/index.m3u8',
          mediaUrl: 'https://lk/r/a.mp4',
          egressId: 'EG_1');
      await c.endBroadcast(rec);
      await c.setClip(rec,
          start: 30, end: 600, cuts: const [Cut(100, 200), Cut(150, 250)]);
      final r = c.recordings(meeting).single;
      expect(r.isCut, isTrue);
      expect(r.cuts, [const Cut(100, 250)]);
      expect(r.playable(0), 30);
      expect(r.playable(120), 250);
      expect(r.playable(300), 300);
      expect(r.playable(600), isNull);
      // 30 to 600, without 100 to 250.
      expect(r.playLength(3600), 420);

      await c.setClip(rec);
      final whole = c.recordings(meeting).single;
      expect(whole.isCut, isFalse);
      expect(whole.playLength(3600), 3600);
    });
  });

  test('a broadcast is a recording that is live, then ended', () async {
    final from = DateTime.now().toUtc().subtract(const Duration(minutes: 5));
    final rec = await c.startBroadcast(meeting,
        liveUrl: 'https://lk/r/a/index.m3u8',
        mediaUrl: 'https://lk/r/a.mp4',
        transcriptUrl: 'https://lk/r/a.vtt',
        egressId: 'EG_1',
        startedAt: from);
    final live = c.liveBroadcast(meeting)!;
    expect(live.subject, rec);
    expect(live.isLive, isTrue);
    expect(live.streamUrl, 'https://lk/r/a/index.m3u8');
    expect(live.egressId, 'EG_1');
    expect(live.secondsAt(from.add(const Duration(seconds: 90))), 90);

    await c.endBroadcast(rec, at: from.add(const Duration(minutes: 42)));
    expect(c.liveBroadcast(meeting), isNull);
    final ended = c.recordings(meeting).single;
    expect(ended.isLive, isFalse);
    expect(ended.wasBroadcast, isTrue);
    expect(ended.duration, const Duration(minutes: 42));
    expect(ended.transcriptUrl, 'https://lk/r/a.vtt');
  });

  test('a refusal is told in the words of the clerk', () {
    String text(AtomicCallRefusal reason, [Object? cause]) =>
        omRefusalText(AtomicCallRefused(reason, cause));
    expect(text(AtomicCallRefusal.account), contains('Log eerst in'));
    expect(text(AtomicCallRefusal.refused), contains('niet bewerken'));
    expect(text(AtomicCallRefusal.later, 'HTTP 500'), contains('later'));
    expect(
        text(AtomicCallRefusal.later,
            AtomicPortalError('Busy.', 503, 'recording_server_busy')),
        contains('andere vergadering'));
  });

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(OpenMeetingApp(council: c));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(Scaffold).last))
        .push(MaterialPageRoute(builder: (_) => home))
        .ignore();
    await tester.pumpAndSettle();
  }

  testWidgets('the clerk connects the hall, broadcasts, marks and stops',
      (tester) async {
    FakeVideo.install();
    BroadcastScreen.refresh = null;
    viewAsClerk.value = true;
    final asked = <String>[];
    BroadcastService.current = BroadcastService(
      ingress: (w, m, {name = '', reset = false}) async {
        asked.add('ingress $name reset=$reset');
        return AtomicMeetingIngress(
            url: 'rtmp://lk/live',
            streamKey: reset ? 'k2' : 'k1',
            streamUrl: 'rtmp://lk/live/${reset ? 'k2' : 'k1'}');
      },
      start: (w, m) async {
        asked.add('start');
        return AtomicMeetingRecording(
            egressId: 'EG_1',
            mediaUrl: 'https://lk/r/a.mp4',
            transcriptUrl: 'https://lk/r/a.vtt',
            liveUrl: 'https://lk/r/a/index.m3u8',
            startedAt: DateTime.now().toUtc());
      },
      stop: (w, m, id) async => asked.add('stop $id'),
    );
    await pump(tester, BroadcastScreen(meeting: meeting));

    // The encoder's settings; the key stays hidden until asked.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('ingress-show')));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(asked, ['ingress Raadzaal reset=false']);
    expect(find.text('rtmp://lk/live'), findsOneWidget);
    expect(find.text('k1'), findsNothing);
    await tester.tap(find.byTooltip('Sleutel tonen'));
    await tester.pumpAndSettle();
    expect(find.text('k1'), findsOneWidget);

    // Start: a live recording on the meeting.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('broadcast-start')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(asked.last, 'start');
    final live = c.liveBroadcast(meeting)!;
    expect(live.streamUrl, 'https://lk/r/a/index.m3u8');
    expect(find.byType(LiveBadge), findsOneWidget);

    // The next agenda item begins now.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('live-next-item')));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    final marked = c.liveBroadcast(meeting)!;
    expect(marked.chapters.single.title, contains('Opening'));

    // Stop, after asking.
    await tester.tap(find.byKey(const ValueKey('broadcast-stop')));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Stoppen'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(asked.last, 'stop EG_1');
    expect(c.liveBroadcast(meeting), isNull);
    expect(c.recordings(meeting).single.wasBroadcast, isTrue);
    expect(find.byKey(const ValueKey('broadcast-start')), findsOneWidget);
  });

  testWidgets('a refusal shows in words, nothing is made', (tester) async {
    BroadcastScreen.refresh = null;
    viewAsClerk.value = true;
    BroadcastService.current = BroadcastService(
        start: (w, m) async =>
            throw const OmNoBroadcast('Log eerst in met je account.'));
    await pump(tester, BroadcastScreen(meeting: meeting));
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('broadcast-start')));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(find.text('Log eerst in met je account.'), findsOneWidget);
    expect(c.recordings(meeting), isEmpty);
  });

  testWidgets('a broadcast that cannot be kept is stopped again',
      (tester) async {
    BroadcastScreen.refresh = null;
    viewAsClerk.value = true;
    final stopped = <String>[];
    BroadcastService.current = BroadcastService(
      start: (w, m) async => AtomicMeetingRecording(
          egressId: 'EG_1',
          mediaUrl: 'https://lk/r/a.mp4',
          transcriptUrl: 'https://lk/r/a.vtt',
          startedAt: DateTime.now().toUtc()),
      stop: (w, m, id) async => stopped.add(id),
    );
    await pump(tester, BroadcastScreen(meeting: meeting));
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('broadcast-start')));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(stopped, ['EG_1']);
    expect(find.textContaining('geen adres'), findsOneWidget);
    expect(c.recordings(meeting), isEmpty);
  });

  testWidgets('viewers watch live from where it is now', (tester) async {
    final video = FakeVideo.install();
    final rec = await tester.runAsync(() => c.startBroadcast(meeting,
        liveUrl: 'https://lk/r/a/index.m3u8',
        mediaUrl: 'https://lk/r/a.mp4',
        egressId: 'EG_1'));
    await pump(tester, RecordingScreen(recording: rec!));
    // FakeVideo has ten minutes so far: it starts just before the end.
    expect(video.sought.last, const Duration(minutes: 9, seconds: 57));
    expect(find.byType(LiveBadge), findsOneWidget);
  });

  testWidgets('the clerk cuts the start off a recording', (tester) async {
    final video = FakeVideo.install();
    viewAsClerk.value = true;
    final rec = (await tester.runAsync(() async {
      final r = await c.startBroadcast(meeting,
          liveUrl: 'https://lk/r/a/index.m3u8',
          mediaUrl: 'https://lk/r/a.mp4',
          egressId: 'EG_1');
      await c.endBroadcast(r);
      return r;
    }))!;
    await pump(tester, RecordingScreen(recording: rec, at: 90));
    expect(video.sought.last, const Duration(seconds: 90));
    await tester.tap(find.byKey(const ValueKey('cutting')));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.ensureVisible(find.byKey(const ValueKey('clip-start')));
      await tester.tap(find.byKey(const ValueKey('clip-start')));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(c.recordings(meeting).single.clipStart, 90);
    expect(find.textContaining('Speelt'), findsOneWidget);
  });
}
