import 'package:atomic_store/atomic_store.dart';
import 'package:atomic_store/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/data/templates.dart';

/// Makes documents in the in-memory store and keeps the text each got.
class _Writing implements CoWriting {
  _Writing(this.store);
  final Store store;
  final texts = <String, String>{};

  @override
  Future<String> createDocument(String parent, String name, String text) async {
    final r = store.newResource(
        parent: parent, isA: [Classes.documentV2], props: {Props.name: name});
    await r.save();
    texts[r.subject] = text;
    return r.subject;
  }

  @override
  Future<String> createDocumentFrom(
      String parent, String name, String source) async {
    final made = await createDocument(parent, name, texts[source] ?? '');
    return made;
  }

  @override
  Future<String> embedCall(String method, String argsJson) async => 'null';
}

void main() {
  late InMemoryBackend backend;
  late Council c;
  late _Writing writing;

  setUpAll(() => initializeDateFormatting('nl'));

  setUp(() async {
    backend = InMemoryBackend();
    final store = Store(backend: backend);
    final drives = await seedDemo(store, now: DateTime(2026, 10, 30, 15));
    backend.agent = drives.me;
    writing = _Writing(store);
    c = Council(store, drives, writing: writing);
    await c.load();
  });

  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  AgendaItem visie() {
    final ruimte = c.myMeetings.firstWhere((m) => m.name == 'Commissie Ruimte');
    return c
        .agenda(ruimte.subject)
        .firstWhere((i) => i.name.startsWith('Omgevingsvisie'));
  }

  DraftTemplate template(String id) =>
      draftTemplates.firstWhere((t) => t.id == id);

  test('a document starts on its own in the caucus drive, from a template',
      () async {
    final s = await c.newDraft(template('motie'), 'Meer bankjes');
    final d = c.draft(s)!;
    expect(c.drafts.map((d) => d.subject), [s]);
    expect(d.name, 'Meer bankjes');
    expect(d.kind, DocKind.motie);
    expect(d.agendaItem, isNull);
    expect(d.filed, isFalse);
    expect(c.driveOf(s), c.drives.caucus);
    final text = writing.texts[s]!;
    // The editor shows the name as the title: the text starts below it.
    expect(text, startsWith('De raad van de gemeente'));
    expect(text, contains('## Constaterende dat'));
    expect(text, contains('en gaat over tot de orde van de dag.'));
    expect(text, contains('Ingediend door: ${c.me.party}'));
  });

  test('linked later, then filed: it becomes a Stuk of the agenda item',
      () async {
    final item = visie();
    final before = c.docs(item.subject).length;
    final s = await c.newDraft(template('amendement'), 'Groen in de wijk');
    // The template names the proposal and meeting once it is made on the item.
    expect(writing.texts[s], contains('gelet op het raadsvoorstel ...'));

    await c.linkDraft(s, item.subject);
    expect(c.draftsOf(item.subject).map((d) => d.subject), [s]);
    expect(c.docs(item.subject), hasLength(before));

    await c.fileDraft(s);
    final docs = c.docs(item.subject);
    expect(docs, hasLength(before + 1));
    final filed = docs.firstWhere((d) => d.subject == s);
    expect(filed.kind, DocKind.amendement);
    expect(c.driveOf(s), c.drives.council);
    expect(c.draft(s)!.filed, isTrue);
    expect(c.draftsOf(item.subject), isEmpty);
    // Still in my list, under "ingediend".
    expect(c.drafts.single.filed, isTrue);
  });

  test('made on an agenda item, the template names it', () async {
    final item = visie();
    final s = await c.newDraft(template('motie'), 'Visie', item: item.subject);
    expect(c.draft(s)!.agendaItem, item.subject);
    expect(writing.texts[s], contains('in vergadering bijeen op '));
    expect(writing.texts[s], isNot(contains('bijeen op ...')));
  });

  test('filing needs an agenda item', () async {
    final s = await c.newDraft(template('leeg'), 'Notities');
    expect(writing.texts[s], isEmpty);
    expect(() => c.fileDraft(s), throwsStateError);
  });

  test('the clerk keeps templates on the council drive; members copy them',
      () async {
    expect(c.councilTemplates, isEmpty);
    final t = await c.addCouncilTemplate(template('motie'));
    expect(c.templatesFolder, isNotNull);
    expect(c.driveOf(t), c.drives.council);
    expect(c.councilTemplates.map((d) => d.subject), [t]);
    expect(c.councilTemplates.single.kind, DocKind.motie);
    // A template is not one of the caucus's documents.
    expect(c.drafts, isEmpty);
    // The clerk's own wording, as edited in the editor.
    writing.texts[t] = '# Motie van de griffie';

    final s = await c.newDraftFrom(c.councilTemplates.single, 'Bomen');
    expect(writing.texts[s], '# Motie van de griffie');
    final d = c.draft(s)!;
    expect(d.name, 'Bomen');
    expect(d.kind, DocKind.motie);
    expect(c.driveOf(s), c.drives.caucus);
    expect(c.drafts.map((d) => d.subject), [s]);

    // A second template goes into the same folder.
    await c.addCouncilTemplate(template('amendement'));
    expect(c.councilTemplates, hasLength(2));
  });

  test('after a restart the clerk\'s templates and filed documents are there',
      () async {
    final t = await c.addCouncilTemplate(template('motie'));
    final item = visie().subject;
    final s = await c.newDraft(template('amendement'), 'Bomen', item: item);
    await c.fileDraft(s);

    final again = Council(c.store, c.drives, writing: writing);
    await again.load();
    expect(again.councilTemplates.map((d) => d.subject), [t]);
    expect(again.drafts.map((d) => d.subject), [s]);
    expect(again.drafts.single.filed, isTrue);
    again.dispose();
  });

  test('a document or template is deleted; a filed one is not', () async {
    final s = await c.newDraft(template('motie'), 'Weg ermee');
    await c.deleteDraft(s);
    expect(c.drafts, isEmpty);
    expect(await c.store.getResourceOrNull(s), isNull);

    final t = await c.addCouncilTemplate(template('motie'));
    await c.deleteDraft(t);
    expect(c.councilTemplates, isEmpty);

    final f =
        await c.newDraft(template('motie'), 'Blijft', item: visie().subject);
    await c.fileDraft(f);
    expect(() => c.deleteDraft(f), throwsStateError);
  });
}
