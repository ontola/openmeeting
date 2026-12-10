import 'package:atomic_store/atomic_store.dart';
import 'package:atomic_store/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/ns.dart';
import 'package:openmeeting/data/webvtt.dart';

/// Our own recordings get subtitles as WebVTT next to the video (written on
/// the LiveKit box); they become the captions and the transcript.
void main() {
  test('reads the cues of a WebVTT file', () {
    final cues = parseWebVtt('WEBVTT\r\n\r\n'
        'NOTE made by whisper\r\n\r\n'
        '1\r\n00:00:00.000 --> 00:00:02.500 align:start\r\n'
        'Goedemiddag, <i>welkom</i>\r\nbij de raad.\r\n\r\n'
        '01:02.000 --> 01:04.250\r\nWie &amp; wat?\r\n\r\n'
        '00:00:05.000 --> 00:00:06.000\r\n   \r\n');
    expect(cues.map((c) => (c.start, c.end, c.text)), [
      (0.0, 2.5, 'Goedemiddag, welkom bij de raad.'),
      (62.0, 64.25, 'Wie & wat?'),
    ]);
    expect(parseWebVtt(''), isEmpty);
    expect(parseWebVtt('WEBVTT\n\nnonsense --> more\ntext\n'), isEmpty);
  });

  test('a recording without a transcript takes its subtitles', () async {
    final backend = InMemoryBackend();
    addTearDown(backend.dispose);
    final store = Store(backend: backend);
    final r = store.newResource(parent: 'did:ad:meeting', isA: [
      OmClass.recording
    ], props: {
      OmProp.mediaUrl: 'https://lk.example/recordings/ab.mp4',
      OmProp.transcriptUrl: 'https://lk.example/recordings/ab.vtt',
    });
    final rec = Recording(r);
    expect(rec.segments, isEmpty);
    expect(rec.needsSubtitles, isTrue);

    rec.useSubtitles(
        parseWebVtt('WEBVTT\n\n00:00:01.000 --> 00:00:03.000\nHamerstuk.\n'));
    expect(rec.needsSubtitles, isFalse);
    expect(rec.segmentAt(2)?.text, 'Hamerstuk.');
  });
}
