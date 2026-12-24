import 'dart:convert';
import 'dart:io';

import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/obv.dart';
import 'package:openmeeting/data/ori.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/ns.dart';
import 'package:openmeeting/data/seed.dart';

/// Recordings of meetings (ORI `Recording`), as openbesluitvorming.nl has
/// them: video or audio, chapters per agenda item, the transcript.
void main() {
  late InMemoryBackend backend;
  late Store store;

  setUp(() {
    backend = InMemoryBackend();
    store = Store(backend: backend);
  });
  tearDown(() => backend.dispose());

  test('the demo recording: chapters on the agenda, spoken word searchable',
      () async {
    final drives = await seedDemo(store, now: DateTime(2026, 10, 30, 15));
    final c = Council(store, drives);
    await c.load();
    addTearDown(c.dispose);

    final m = c.meetings.firstWhere((m) => m.name == 'Commissie Samenleving');
    final rec = c.recordings(m.subject).single;
    expect(rec.isAudio, isFalse);
    expect(rec.chapters, hasLength(4));
    expect(rec.segments, isNotEmpty);

    final jeugd = c.agenda(m.subject).first;
    final (found, chapter) = c.recordingOf(jeugd)!;
    expect(found, rec);
    expect(chapter.start, 40);
    expect(rec.chapterAt(100)?.item, jeugd.subject);
    expect(rec.segmentAt(100)?.text, contains('wachtlijsten'));

    final hits = c.searchSpoken('bibliobus');
    expect(hits, hasLength(2));
    expect(hits.first.$2.start, lessThan(hits.last.$2.start));
    expect(
        c.searchSpoken(
            'bibliobus', const SearchFilter(types: {SearchType.stuk})),
        isEmpty);

    // By speaker, party and agenda item, also together.
    final turns = rec.speakers;
    final who = turns.first;
    final party = c.member(who.member)!.party;
    final said = c.searchMoments(who.name);
    expect(said, hasLength(turns.where((s) => s.name == who.name).length));
    expect(said.first.speaker!.name, who.name);
    expect(c.searchMoments(party), isNotEmpty);
    final title = rec.chapterAt(who.start)!.title;
    final both = c.searchMoments('"${who.name}" "$title"');
    expect(both.first.speaker!.name, who.name);
    expect(both.first.chapter!.title, title);
    final item = c.searchMoments('"$title"');
    expect(item.single.speaker, isNull);
    expect(item.single.start, rec.chapterAt(who.start)!.start);
    // The meeting alone is not every chapter of it.
    expect(c.searchMoments(m.name), isEmpty);
    expect(
        c.searchMoments(who.name,
            SearchFilter(from: m.startsAt.add(const Duration(days: 2)))),
        isEmpty);

    // ORI export carries it, chapters pointing at the agenda items.
    final ori = Ori.meeting(c, m);
    final recs = ori['recordings'] as List;
    expect(recs, hasLength(1));
    final chapters = (recs.single as Map)['chapters'] as List;
    expect((chapters[1] as Map)['agenda_item'], Ori.idOf(jeugd));
  });

  test('speakers: who has the floor, marked and moved by the clerk', () async {
    final drives = await seedDemo(store, now: DateTime(2026, 10, 30, 15));
    final c = Council(store, drives);
    await c.load();
    addTearDown(c.dispose);

    final m = c.meetings.firstWhere((m) => m.name == 'Commissie Samenleving');
    var rec = c.recordings(m.subject).single;
    expect(rec.speakers, isNotEmpty);
    expect(rec.speakerAt(100)?.name, 'Sanne de Vries');
    expect(c.member(rec.speakerAt(100)?.member)?.party, 'Groen Eemdal');
    expect(rec.speakerAt(230)?.name, 'Koen van Leeuwen');

    // ORI export names the person.
    final exported = (Ori.meeting(c, m)['recordings'] as List).single as Map;
    final speakers = exported['speakers'] as List;
    expect(speakers, hasLength(rec.speakers.length));
    expect((speakers[2] as Map)['name'], 'Sanne de Vries');
    expect((speakers[2] as Map)['person'], isNotNull);

    // The clerk marks someone at 100, moves Sanne to 95, removes Henk.
    final noor = c.members.firstWhere((p) => p.name == 'Noor el Amrani');
    await c.setSpeakers(rec.subject, [
      for (final s in rec.speakers)
        if (s.name == 'Sanne de Vries')
          s.at(95)
        else if (s.name != 'Henk Mulder')
          s,
      Speaker(start: 100, name: noor.name, member: noor.subject),
    ]);
    rec = c.recordings(m.subject).single;
    expect(rec.speakerAt(97)?.name, 'Sanne de Vries');
    expect(rec.speakerAt(150)?.name, 'Noor el Amrani');
    expect(rec.speakers.map((s) => s.name), isNot(contains('Henk Mulder')));

    // And a chapter for a pause.
    await c.setChapters(rec.subject,
        [...rec.chapters, const Chapter(start: 300, title: 'Schorsing')]);
    rec = c.recordings(m.subject).single;
    expect(rec.chapterAt(305)?.title, 'Schorsing');
  });

  test('a recording of the call, kept on the meeting, becomes a recording',
      () async {
    final drives = await seedDemo(store, now: DateTime(2026, 10, 30, 15));
    var c = Council(store, drives);
    await c.load();

    final m = c.meetings.firstWhere((m) => m.name == 'Commissie Ruimte');
    expect(c.recordings(m.subject), isEmpty);
    // What the shared call writes when someone records it.
    final meeting = (await store.getResourceOrNull(m.subject))!;
    meeting.set(
        AtomicNs.meetingRecordings,
        JsonValue.encode([
          {
            'mediaUrl': 'https://lk/recordings/abc.mp4',
            'transcriptUrl': 'https://lk/recordings/abc.vtt',
            'startedAt': 1000,
            'endedAt': 61000,
          },
          {'no': 'url'},
        ]));
    await meeting.save();
    c.dispose();

    c = Council(store, drives);
    await c.load();
    var rec = c.recordings(m.subject).single;
    expect(rec.mediaUrl, 'https://lk/recordings/abc.mp4');
    expect(rec.transcriptUrl, 'https://lk/recordings/abc.vtt');
    expect(rec.duration, const Duration(minutes: 1));

    // The clerk marks a speaker: now it is a saved recording, and only one.
    final noor = c.members.firstWhere((p) => p.name == 'Noor el Amrani');
    await c.setSpeakers(rec.subject,
        [Speaker(start: 5, name: noor.name, member: noor.subject)]);
    c.dispose();
    c = Council(store, drives);
    await c.load();
    addTearDown(c.dispose);
    rec = c.recordings(m.subject).single;
    expect(rec.speakerAt(10)?.name, 'Noor el Amrani');
  });

  test('loads recordings from openbesluitvorming.nl, linked to the agenda',
      () async {
    final fixture =
        jsonDecode(File('test/fixtures/obv_houten.json').readAsStringSync())
            as Map<String, Object?>;
    // The recorded meeting has no recording; give it one as the API shapes it.
    final key = fixture.keys.lastWhere((k) =>
        k.startsWith('/api/entities/meeting') &&
        ((fixture[k] as Map)['agenda'] as List).isNotEmpty);
    final meeting = fixture[key] as Map<String, Object?>;
    final first = (meeting['agenda'] as List).first as Map;
    meeting['recordings'] = [
      {
        'id': 'recording:test:houten:1',
        'media_type': 'audio',
        'stream_url': 'https://example.org/stream.m3u8',
        'player_url': 'https://example.org/player',
        'duration_seconds': 3600,
        'transcript_kind': 'asr',
        'chapters': [
          {
            'title': '1 Opening',
            'start_seconds': 12,
            'end_seconds': 60,
            'agenda_item': first['id'],
          }
        ],
        'segments': [
          {'start_seconds': 0, 'end_seconds': 30, 'text': 'goedenavond houten'}
        ],
        'speakers': [
          {'name': 'De voorzitter', 'start_seconds': 0},
        ],
      }
    ];
    Future<Object?> fetch(String path) async =>
        fixture[path] ?? (throw StateError('Not in the recording: $path'));

    final loader = ObvLoader(fetch);
    final houten =
        (await loader.sources()).firstWhere((s) => s.key == 'houten');
    Future<Council> load(CouncilDrives? into, Council? before) async {
      final l = await loader.load(store, houten,
          me: 'Joep',
          now: DateTime(2026, 10, 30),
          into: into,
          existing: before == null ? null : oriIndex(before));
      final c = Council(store, l.drives);
      await c.load();
      addTearDown(c.dispose);
      return c;
    }

    final c = await load(null, null);
    final recs = [
      for (final m in c.meetings) ...c.recordings(m.subject),
    ];
    expect(recs, hasLength(1));
    final rec = recs.single;
    expect(rec.isAudio, isTrue);
    expect(rec.duration, const Duration(hours: 1));
    final opening = c.agenda(rec.parent!).first;
    expect(Ori.idOf(opening), first['id']);
    expect(c.recordingOf(opening)?.$2.start, 12);
    expect(c.searchSpoken('houten').single.$2.text, 'goedenavond houten');
    expect(rec.speakerAt(10)?.name, 'De voorzitter');

    // Loading again does not copy it.
    final again = await load(c.drives, c);
    expect([for (final m in again.meetings) ...again.recordings(m.subject)],
        hasLength(1));
  });
}
