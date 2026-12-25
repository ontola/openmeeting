import 'package:atomic_embed/web.dart';
import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter/material.dart';

import 'data/council.dart';
import 'data/file_text.dart';
import 'data/meldingen.dart';
import 'data/seed.dart';
import 'ui/app.dart';

/// The web: the demo municipality held in memory. There is no native Atomic
/// node in a browser.
Future<void> boot([List<String> args = const []]) async =>
    runApp(OpenMeetingApp(council: await demoCouncil()));

/// A fresh demo municipality in memory: gone when the page closes.
Future<Council> demoCouncil() async {
  // The demo starts afresh: the editor's documents of an earlier load go too.
  clearMemoryResources();
  final backend = InMemoryBackend();
  final store = Store(backend: backend);
  final drives = await seedDemo(store);
  // In memory the agent is the member card: comments are signed as me.
  backend.agent = drives.me;
  final council = Council(store, drives,
      writing: _DemoWriting(store), readText: readFileText);
  await council.load();
  // My own drive with its Inbox, and a few notifications as the server
  // writes them, so the demo shows what a member is told.
  final home = (await store.createDrive('Mijn drive')).subject;
  final meldingen = Meldingen(store, home, drives: () => council.followDrives);
  council.meldingen = meldingen;
  await meldingen.load();
  await seedNotifications(store, meldingen, council);
  return council;
}

/// Documents in memory: listed, linked and filed like in the app. The editor
/// keeps their text in its own store in this tab (doc_editor_web.dart).
class _DemoWriting implements CoWriting {
  _DemoWriting(this.store);
  final Store store;

  @override
  Future<String> createDocument(String parent, String name, String text) async {
    final r = store.newResource(
        parent: parent, isA: [Classes.documentV2], props: {Props.name: name});
    await r.save();
    // The editor writes the template into the document when it first opens.
    seedMemoryResource(
        r.subject,
        {
          Props.isA: [Classes.documentV2],
          Props.name: name,
          Props.parent: parent,
        },
        text: text);
    return r.subject;
  }

  @override
  Future<String> createDocumentFrom(
          String parent, String name, String source) =>
      createDocument(parent, name, '');

  @override
  Future<String> embedCall(String method, String argsJson) async => 'null';
}
