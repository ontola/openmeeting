import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/ns.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/ui/save_pdf.dart';

/// Documents kept at hand, and what the clerk sets for the council.
void main() {
  late InMemoryBackend backend;
  late Store store;
  late CouncilDrives drives;
  late Council c;

  setUp(() async {
    backend = InMemoryBackend();
    store = Store(backend: backend);
    drives = await seedDemo(store, now: DateTime(2026, 10, 30, 15));
    c = Council(store, drives);
    await c.load();
  });

  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  List<Doc> open() => [
        for (final d in c.allDocs)
          if (c.secrecyOfDoc(d) == Secrecy.openbaar) d
      ];

  test('a document saved for me stays with me, for the fractie with us',
      () async {
    final [a, b, ...] = open();
    await c.setSaved(a.subject, Channel.prive, true);
    await c.setSaved(b.subject, Channel.prive, true);
    await c.setSaved(b.subject, Channel.fractie, true);
    List<String> saved(Council c, Channel by) =>
        [for (final d in c.savedDocs(by)) d.subject];
    // The latest first.
    expect(saved(c, Channel.prive), [b.subject, a.subject]);
    expect(saved(c, Channel.fractie), [b.subject]);

    // Another member of my fractie, on the same drives.
    final colleague = c.members
        .firstWhere((m) => m.party == c.me.party && m.subject != drives.me);
    final theirs = Council(
        store,
        CouncilDrives(
            council: drives.council,
            caucus: drives.caucus,
            me: colleague.subject));
    await theirs.load();
    addTearDown(theirs.dispose);
    expect(saved(theirs, Channel.prive), isEmpty);
    expect(saved(theirs, Channel.fractie), [b.subject]);

    await c.setSaved(b.subject, Channel.prive, false);
    expect(c.isSaved(b.subject, Channel.prive), isFalse);
    expect(saved(c, Channel.prive), [a.subject]);
  });

  test('an agenda item is marked beside the documents', () async {
    final d = open().firstWhere((d) => c.item(d.agendaItem) != null);
    final i = d.agendaItem!;
    await c.setSaved(i, Channel.prive, true);
    await c.setSaved(d.subject, Channel.prive, true);
    expect([for (final x in c.savedItems(Channel.prive)) x.subject], [i]);
    expect(
        [for (final x in c.savedDocs(Channel.prive)) x.subject], [d.subject]);
    // For the fractie only while everyone in it may read it.
    await c.setSaved(i, Channel.fractie, true);
    await c.setItemSecrecy(i, Secrecy.geheim);
    expect(c.canSaveForFractie(i), isFalse);
  });

  test('nothing geheim is saved for the fractie', () async {
    final d = open().first;
    await c.setDocSecrecy(d.subject, Secrecy.geheim);
    expect(c.canSaveForFractie(d.subject), isFalse);
    await expectLater(
        c.setSaved(d.subject, Channel.fractie, true), throwsStateError);
    await c.setSaved(d.subject, Channel.prive, true);
    expect(c.isSaved(d.subject, Channel.prive), isTrue);
  });

  test('the clerk sets a welcome, a link and whether files may be saved',
      () async {
    final d = open().first;
    expect(canSavePdf(c, d.subject), isTrue);
    await c.saveSettings(
        welcomeText: ' Welkom! ',
        learningUrl: 'https://leren.example.nl/raad',
        downloadsOff: true);

    final again = Council(store, drives);
    await again.load();
    addTearDown(again.dispose);
    expect(again.welcomeText, 'Welkom!');
    expect(again.learningUrl, 'https://leren.example.nl/raad');
    expect(canSavePdf(again, d.subject), isFalse);

    // The clerk keeps the button.
    final card = await store.getResource(drives.me);
    card.set(OmProp.access, 'griffie');
    await card.save();
    final clerk = Council(store, drives);
    await clerk.load();
    addTearDown(clerk.dispose);
    expect(canSavePdf(clerk, d.subject), isTrue);

    await c.saveSettings(welcomeText: '', learningUrl: '', downloadsOff: false);
    expect((c.welcomeText, c.learningUrl, c.mayDownload), ('', '', true));
  });

  test('only a real web address opens', () async {
    for (final wrong in ['leren.nl', 'javascript:alert(1)', 'http://x.nl']) {
      await expectLater(
          c.saveSettings(
              welcomeText: '', learningUrl: wrong, downloadsOff: false),
          throwsStateError);
    }
  });
}
