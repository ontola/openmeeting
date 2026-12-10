import 'dart:typed_data';

import 'package:atomic_store/atomic_store.dart';
import 'package:atomic_store/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/ori.dart';
import 'package:openmeeting/data/seed.dart';

void main() {
  late InMemoryBackend backend;
  late Store store;
  late CouncilDrives drives;
  late Council c;

  setUp(() async {
    backend = InMemoryBackend();
    store = Store(backend: backend);
    drives = await seedDemo(store, now: DateTime(2026, 10, 30, 15));
    backend.agent = drives.me;
    c = Council(store, drives);
    await c.load();
  });

  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  Gremium raad() => c.gremia.firstWhere((g) => g.name == 'Gemeenteraad');

  test('a new meeting goes next to the others and shows in my list', () async {
    final before = c.myMeetings.length;
    final m = await c.createMeeting(
        gremium: raad().subject,
        name: 'Extra raadsvergadering',
        start: DateTime(2026, 11, 20, 19, 30),
        end: DateTime(2026, 11, 20, 22),
        location: 'Raadzaal');
    expect(c.myMeetings, hasLength(before + 1));
    final meeting = c.meeting(m)!;
    expect(meeting.parent, c.meetings.first.parent);
    expect(meeting.location, 'Raadzaal');
    expect(Ori.meeting(c, meeting)['name'], 'Extra raadsvergadering');
  });

  test('edit, cancel and plan again', () async {
    final m = await c.createMeeting(
        gremium: raad().subject, name: 'X', start: DateTime(2026, 12, 1, 20));
    await c.updateMeeting(m,
        gremium: raad().subject,
        name: 'Begrotingsraad',
        start: DateTime(2026, 12, 2, 19),
        location: 'Online');
    expect(c.meeting(m)!.name, 'Begrotingsraad');
    expect(c.meeting(m)!.startsAt.day, 2);
    await c.setMeetingCancelled(m, true);
    expect(c.meeting(m)!.state, MeetingState.cancelled);
    await c.setMeetingCancelled(m, false);
    expect(c.meeting(m)!.state, MeetingState.planned);
  });

  test('agenda items are numbered in order, also after moving', () async {
    final m = await c.createMeeting(
        gremium: raad().subject, name: 'X', start: DateTime(2026, 12, 1, 20));
    final a = await c.addItem(m, name: 'Opening', kind: ItemKind.kop);
    final b = await c.addItem(m, name: 'Begroting');
    final d = await c.addItem(m, name: 'Sluiting', kind: ItemKind.kop);
    expect(c.agenda(m).map((i) => i.number), ['1', '2', '3']);
    await c.moveItem(d, -1);
    expect(c.agenda(m).map((i) => i.subject), [a, d, b]);
    expect(c.agenda(m).map((i) => i.number), ['1', '2', '3']);
    await c.updateItem(b,
        name: 'Begroting 2027',
        kind: ItemKind.hamerstuk,
        decision: 'Aangenomen');
    expect(c.item(b)!.kind, ItemKind.hamerstuk);
    expect(c.item(b)!.decision, 'Aangenomen');
    await c.deleteItem(a);
    expect(c.agenda(m).map((i) => i.number), ['1', '2']);
  });

  test('an uploaded PDF is a File under its document, read back here',
      () async {
    final m = await c.createMeeting(
        gremium: raad().subject, name: 'X', start: DateTime(2026, 12, 1, 20));
    final i = await c.addItem(m, name: 'Begroting');
    final bytes = Uint8List.fromList('%PDF-1.4 begroting'.codeUnits);
    final d = await c.addDoc(i,
        name: '', file: PickedFile('Programmabegroting 2027.pdf', bytes));
    final doc = c.doc(d)!;
    expect(doc.name, 'Programmabegroting 2027');
    final file = doc.file!;
    final r = await store.getResource(file);
    expect(r.getLink(Props.parent), d);
    expect(r.getString(Props.filename), 'Programmabegroting 2027.pdf');
    expect(await c.fileBytes(file), bytes);
  });

  test('any file can be uploaded; its type says it is not a PDF', () async {
    final m = await c.createMeeting(
        gremium: raad().subject, name: 'X', start: DateTime(2026, 12, 1, 20));
    final i = await c.addItem(m, name: 'Begroting');
    final bytes = Uint8List.fromList([1, 2, 3, 4]);
    final d = await c.addDoc(i,
        name: '', file: PickedFile('Planning raad 2027.xlsx', bytes));
    final doc = c.doc(d)!;
    expect(doc.name, 'Planning raad 2027');
    final info = c.fileOf(doc)!;
    expect(info.filename, 'Planning raad 2027.xlsx');
    expect(info.mimetype,
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    expect(info.isPdf, isFalse);
    expect(info.size, 4);
    expect(await c.fileBytes(info.subject), bytes);
  });

  test('a document is added with its link, and goes with its meeting',
      () async {
    final m = await c.createMeeting(
        gremium: raad().subject, name: 'X', start: DateTime(2026, 12, 1, 20));
    final i = await c.addItem(m, name: 'Begroting');
    final d = await c.addDoc(i,
        name: 'Programmabegroting',
        kind: DocKind.voorstel,
        url: 'https://example.org/begroting.pdf');
    expect(c.doc(d)!.url, 'https://example.org/begroting.pdf');
    await c.postRemark(d, 'Lezen voor donderdag');
    expect(c.remarks(d), hasLength(1));
    await c.deleteTree(m);
    expect(c.meeting(m), isNull);
    expect(c.item(i), isNull);
    expect(c.doc(d), isNull);
    expect(c.remarks(d), isEmpty);
    expect(await store.getResourceOrNull(d), isNull);
  });
}
