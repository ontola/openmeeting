import 'dart:convert';
import 'dart:io';

import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/file_text.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/obv.dart';
import 'package:openmeeting/data/ori.dart';

/// Loads Houten from a recording of openbesluitvorming.nl (two meetings of
/// October 2026, one with three motions and their votes).
void main() {
  final fixture =
      jsonDecode(File('test/fixtures/obv_houten.json').readAsStringSync())
          as Map<String, Object?>;
  Future<Object?> fetch(String path) async =>
      fixture[path] ?? (throw StateError('Not in the recording: $path'));

  late InMemoryBackend backend;
  late Store store;

  setUp(() {
    backend = InMemoryBackend();
    store = Store(backend: backend);
  });
  tearDown(() => backend.dispose());

  test('lists the organizations, without the aggregates', () async {
    final sources = await ObvLoader(fetch).sources();
    expect(sources.map((s) => s.key), containsAll(['houten', 'utrecht']));
    expect(sources.map((s) => s.key), isNot(contains('all_ibabs')));
  });

  test('loads meetings, agendas, documents and votes, and again without copies',
      () async {
    final loader = ObvLoader(fetch);
    final houten =
        (await loader.sources()).firstWhere((s) => s.key == 'houten');
    final progress = <ObvProgress>[];
    final load = await loader.load(store, houten,
        me: 'Joep', now: DateTime(2026, 10, 30), progress: progress.add);

    final c = Council(store, load.drives);
    await c.load();
    expect(c.me.name, 'Joep');
    expect(c.myMeetings, hasLength(2));
    expect(c.myGremia.map((g) => g.name), ['Gemeenteraad']);
    expect(progress.last.meetings, 2);
    expect(progress.last.motions, 3);
    expect(progress.last.documents, greaterThan(0));

    final raad = c.myMeetings.last;
    expect(raad.state, MeetingState.ended);
    final agenda = c.agenda(raad.subject);
    expect(agenda, hasLength(19));
    expect(agenda.first.name, 'Opening');
    expect(Ori.idOf(agenda.first),
        startsWith('agenda_item:ibabs:gemeente:houten:'));

    final docs = [for (final i in agenda) ...c.docs(i.subject)];
    final motions = docs
        .where((d) => d.kind == DocKind.motie || d.kind == DocKind.amendement)
        .toList();
    expect(motions, hasLength(3));
    final votes = [for (final m in motions) ...c.votes(m.subject)];
    expect(votes, hasLength(3));
    expect(votes.every((v) => !v.isOpen), isTrue);
    final ballots = [for (final v in votes) ...c.ballots(v.subject)];
    expect(ballots, hasLength(90));
    expect(load.parties, contains('D66'));
    expect(c.member(ballots.first.voter)?.party, isNotEmpty);

    // ORI export of an imported meeting keeps the source ids.
    final ori = Ori.meeting(c, raad);
    expect(ori['id'],
        'meeting:ibabs:gemeente:houten:e0f8a62b-eb29-438a-a20c-28c3d8efc183');

    // Loading again updates in place.
    final before = backend.resources.length;
    await loader.load(store, houten,
        me: 'Joep',
        into: load.drives,
        existing: oriIndex(c),
        now: DateTime(2026, 10, 30));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(backend.resources.length, before);
    c.dispose();
  });

  group('the text of imported documents', () {
    late Council c;
    late List<Doc> docs;
    setUp(() async {
      final loader = ObvLoader(fetch);
      final houten =
          (await loader.sources()).firstWhere((s) => s.key == 'houten');
      final load = await loader.load(store, houten,
          me: 'Joep', now: DateTime(2026, 10, 30));
      c = Council(store, load.drives);
      await c.load();
      docs = c.allDocs.where(c.lacksText).toList();
      expect(docs, isNotEmpty);
    });
    tearDown(() => c.dispose());

    test('is fetched for all, once, and searched', () async {
      final asked = <String>[];
      final target = Ori.idOf(docs.last);
      // Far past the part that is shown on the screen.
      final long = '# Kop\n\n${'woord ' * 2000}\n\nHet **zeldzame** woord '
          '[kiekendief](https://example.nl/x).';
      Future<String> load(String id) async {
        asked.add(id);
        return id == target ? long : '';
      }

      expect(await c.search('kiekendief'), isEmpty);
      await c.loadImportedText(load, pause: Duration.zero);
      expect(asked.toSet(), {for (final d in docs) Ori.idOf(d)});
      expect(asked.length, asked.toSet().length);
      expect(c.textsToLoad, 0);
      final hits = await c.search('kiekendief');
      expect(hits, isNotEmpty);
      final hit = c.doc(hits.first.subject)!;
      expect(Ori.idOf(hit), target);
      expect(hit.description.length, lessThan(4100));
      final m = c.fileMatch(hit, 'kiekendief')!;
      expect('${m.before}${m.found}${m.after}',
          endsWith('Het zeldzame woord kiekendief.'));

      // Kept, also where the source had none.
      asked.clear();
      final again = Council(store, c.drives);
      addTearDown(again.dispose);
      await again.load();
      await again.loadImportedText(load, pause: Duration.zero);
      expect(asked, isEmpty);
      expect(await again.search('kiekendief'), isNotEmpty);
      expect(c.clerkLog, isEmpty);
    });

    test('stops offline, and goes on the next time', () async {
      var asked = 0;
      await c.loadImportedText((_) async {
        asked++;
        throw StateError('offline');
      }, pause: Duration.zero);
      expect(asked, 3);
      expect(docs.every((d) => c.lacksText(c.doc(d.subject)!)), isTrue);
      await c.loadImportedText((_) async => 'tekst', pause: Duration.zero);
      expect(c.allDocs.where(c.lacksText), isEmpty);
    });

    test('is searched without the marks of Markdown', () async {
      expect(
          plainMarkdown('## Kop\n_Schuin_ en **vet**, a_b.\n\n'
              '| Wie | Wat |\n|---|---|\n| Raad<br>Griffie | 1 |\n- punt'),
          'Kop\nSchuin en vet, a_b.\n\nWie Wat\n\nRaad Griffie 1\npunt');
    });

    test('is empty when the source does not have the document', () async {
      final loader = ObvLoader((path) async => throw ObvMissing(path));
      expect(await loader.text('document:weg'), '');
    });
  });
}
