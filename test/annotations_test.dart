import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/annotations.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/ns.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/ui/save_pdf.dart';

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

  Doc voorstel() => c.all
      .where((r) => r.isA(OmClass.document))
      .map(Doc.new)
      .firstWhere((d) => d.name.startsWith('Raadsvoorstel Omgevingsvisie'));

  const pen = CanvasStroke(
      color: 0xFF1F3A93, width: 2.2, path: [Offset(10, 20), Offset(30, 40)]);
  const marker = CanvasStroke(
      color: 0x66FFE600, width: 14, path: [Offset(50, 300), Offset(400, 300)]);

  test('strokes use the Atomic Canvas JSON shape', () {
    final note = CanvasStroke.note(const Offset(100, 200), 'Dekking?');
    expect(pen.toJson(), {
      'color': 0xFF1F3A93,
      'width': 2.2,
      'path': [
        [10.0, 20.0],
        [30.0, 40.0]
      ],
    });
    expect(note.toJson()['kind'], 'text');
    expect(note.toJson()['text'], 'Dekking?');
    final back = CanvasStroke.listFromJson([
      pen.toJson(),
      note.toJson(),
      {'color': 'x'}
    ]);
    expect(back, hasLength(2));
    expect(back[1].isNote, isTrue);
    expect(marker.isMarker, isTrue);
    expect(pen.isMarker, isFalse);
  });

  test('personal annotations go to my own drive, made on first use', () async {
    final d = voorstel();
    await c.setStrokes(d.subject, 1, [pen, marker], to: Audience.prive);
    final mine = c.myAnnotations(d.subject, 1, to: Audience.prive)!;
    expect(mine.strokes, hasLength(2));
    expect(mine.r.isA(CanvasNs.canvas), isTrue);
    final drive = mine.parent!;
    expect(drive, isNot(drives.caucus));
    expect(drive, isNot(drives.council));
    final me = await store.getResource(drives.me);
    expect(me.getLink(OmProp.notesDrive), drive);

    // Writing again updates the same canvas.
    await c.setStrokes(d.subject, 1, [pen], to: Audience.prive);
    expect(c.annotations(d.subject), hasLength(1));
    expect(c.myAnnotations(d.subject, 1, to: Audience.prive)!.strokes,
        hasLength(1));
  });

  test('stroke edits undo and redo one at a time, on the canvas', () async {
    final d = voorstel();
    List<CanvasStroke> mine() =>
        c.myAnnotations(d.subject, 1, to: Audience.prive)!.strokes;
    final canvas =
        (await c.editStrokes(d.subject, 1, to: Audience.prive, add: [pen]))!;
    await c.editStrokes(d.subject, 1, to: Audience.prive, add: [marker]);
    final note = CanvasStroke.note(const Offset(5, 5), 'Vraag');
    await c.editStrokes(d.subject, 1,
        to: Audience.prive, replace: {1: note}, delete: [0]);
    expect(mine().single.text, 'Vraag');

    expect(await c.undoStrokes(canvas), isTrue);
    expect(mine().map((s) => s.color), [pen.color, marker.color]);
    expect(await c.undoStrokes(canvas), isTrue);
    expect(mine().map((s) => s.color), [pen.color]);
    expect(await c.redoStrokes(canvas), isTrue);
    expect(mine(), hasLength(2));
    expect(await c.undoStrokes(canvas), isTrue);
    expect(await c.undoStrokes(canvas), isTrue);
    expect(mine(), isEmpty, reason: 'the first stroke is undoable too');
    expect(await c.undoStrokes(canvas), isFalse);
  });

  test('a note is a comment placed on the PDF', () async {
    final d = voorstel();
    await c.postRemark(d.subject, 'Klopt dit bedrag?',
        to: Audience(Channel.prive), spot: const PdfSpot(2, 120, 300));
    final note = c.remarks(d.subject).singleWhere((r) => r.spot != null);
    expect(note.spot, const PdfSpot(2, 120, 300));
    expect(note.channel, Channel.prive);
    await c.postRemark(d.subject, 'Ja', replyTo: note.id);
    expect(c.remarks(d.subject).last.spot, isNull,
        reason: 'a reply is in the thread, not a second pin');
  });

  test('my old notes on a canvas move to placed comments', () async {
    final d = voorstel();
    final note = CanvasStroke.note(const Offset(40, 50), 'Oude notitie');
    await c.setStrokes(d.subject, 3, [pen, note], to: Audience.fractie);
    final again = Council(store, drives);
    await again.load();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final moved =
        again.remarks(d.subject).singleWhere((r) => r.text == 'Oude notitie');
    expect(moved.text, 'Oude notitie');
    expect(moved.spot, const PdfSpot(3, 40, 50));
    expect(moved.channel, Channel.fractie);
    expect(again.myAnnotations(d.subject, 3, to: Audience.fractie)!.strokes,
        [isA<CanvasStroke>().having((s) => s.isNote, 'isNote', false)]);
    again.dispose();
  });

  test('shared annotations go to the caucus drive, per page', () async {
    final d = voorstel();
    await c.setStrokes(d.subject, 2, [marker], to: Audience.fractie);
    final shared = c.myAnnotations(d.subject, 2, to: Audience.fractie)!;
    expect(shared.parent, drives.caucus);
    expect(shared.shared, isTrue);
    expect(shared.page, 2);
    expect(c.myAnnotations(d.subject, 1, to: Audience.fractie), isNull);
  });

  test('annotations are found again after a reload', () async {
    final d = voorstel();
    await c.setStrokes(d.subject, 1, [pen], to: Audience.prive);
    await c.setStrokes(d.subject, 1, [marker], to: Audience.fractie);
    final again = Council(store, drives);
    await again.load();
    expect(again.annotations(d.subject), hasLength(2));
    expect(
        again
            .myAnnotations(d.subject, 1, to: Audience.prive)!
            .strokes
            .single
            .color,
        pen.color);
    again.dispose();
  });

  test('the eraser hits a stroke near its line, not far from it', () {
    expect(marker.hits(const Offset(200, 305), 3), isTrue);
    expect(marker.hits(const Offset(200, 330), 3), isFalse);
  });

  test('a PDF gets only the annotations of the channels picked', () async {
    final d = voorstel();
    await c.setStrokes(d.subject, 2, [pen], to: Audience.prive);
    await c.setStrokes(d.subject, 1, [marker], to: Audience.fractie);
    await c.postRemark(d.subject, 'Onderaan',
        to: Audience(Channel.prive), spot: PdfSpot(1, 50, 700));
    await c.postRemark(d.subject, 'Bij alles', to: Audience(Channel.prive));
    await c.postRemark(d.subject, 'Bovenaan',
        to: Audience(Channel.prive), spot: PdfSpot(1, 50, 20));

    var (ink, notes) = pdfMarks(c, d.subject, {Audience.prive});
    expect(ink.map((i) => i.page), [2]);
    expect(notes.map((n) => n.text), ['Bovenaan', 'Onderaan', 'Bij alles']);
    expect(notes.last.at, isNull);
    expect(notes.first.author, '${c.me.name} (privé)');

    (ink, notes) = pdfMarks(c, d.subject, {Audience.fractie});
    expect(ink.any((i) => i.page == 2), isFalse);
    expect(ink.any((i) => i.stroke.isMarker), isTrue);
    expect(notes.any((n) => n.text == 'Onderaan'), isFalse);
    expect(pdfMarks(c, d.subject, {}).$1, isEmpty);
  });

  test('a geheim document: strokes only for myself, and no PDF', () async {
    final d = voorstel();
    expect(canSavePdf(c, d.subject), isTrue);
    await c.setDocSecrecy(d.subject, Secrecy.geheim);
    expect(canSavePdf(c, d.subject), isFalse);
    expect(c.strokeAudiences(d.subject), [Audience.prive]);
    await expectLater(
        c.editStrokes(d.subject, 1, to: Audience.fractie, add: [pen]),
        throwsStateError);
    await expectLater(c.setStrokes(d.subject, 1, [pen], to: Audience.fractie),
        throwsStateError);
    expect(await c.editStrokes(d.subject, 1, to: Audience.prive, add: [pen]),
        isNotNull);
  });

  test('my notes: what I annotated, the latest first, not that of others',
      () async {
    final d = voorstel();
    final other = c.all
        .where((r) => r.isA(OmClass.document) && r.subject != d.subject)
        .first;
    final before = c.myNotes.map((n) => n.about.subject).toSet();
    expect(before, isNot(contains(d.subject)));
    await c.setStrokes(d.subject, 3, [pen, marker], to: Audience.prive);
    await c.setStrokes(d.subject, 1, [pen], to: Audience.fractie);
    await c.setStrokes(other.subject, 1, [], to: Audience.prive);
    final n = c.myNotes.first;
    expect(n.about.subject, d.subject);
    expect(n.strokes, 3);
    expect(n.pages, [1, 3]);
    await c.postRemark(d.subject, 'Kijk', to: Audience(Channel.prive));
    expect(
        c.myNotes.firstWhere((n) => n.about.subject == d.subject).remarks, 1);

    // Erased again: gone from the list, but for the comment.
    await c.setStrokes(d.subject, 3, [], to: Audience.prive);
    await c.setStrokes(d.subject, 1, [], to: Audience.fractie);
    final left = c.myNotes.firstWhere((n) => n.about.subject == d.subject);
    expect((left.strokes, left.remarks), (0, 1));
    expect(left.pages, isEmpty);
  });

  test('who joined by a link keeps the notes drive on their own claim',
      () async {
    final d = voorstel();
    // The clerk makes the claim; opening the link makes me a writer of it.
    final claim = await store.getResource(await c.claimFor(drives.me));
    claim.set(Props.write, [...claim.getLinks(Props.write), 'did:ad:agent:ik']);
    await claim.save();
    final card = await store.getResource(drives.me);
    card.set(OmProp.agent, const LinkValue('did:ad:agent:ik'));
    await card.save();

    final mine = Council(store, drives);
    await mine.load();
    await mine.setStrokes(d.subject, 1, [pen], to: Audience.prive);
    final drive = mine.myAnnotations(d.subject, 1, to: Audience.prive)!.parent;
    expect((await store.getResource(drives.me)).getLink(OmProp.notesDrive),
        isNull);
    expect((await store.getResource(claim.subject)).getLink(OmProp.notesDrive),
        drive);
    mine.dispose();

    // Another device, or the next start.
    final again = Council(store, drives);
    await again.load();
    expect(again.myAnnotations(d.subject, 1, to: Audience.prive)?.strokes,
        hasLength(1));
    again.dispose();
  });
}
