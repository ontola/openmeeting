import 'dart:convert';
import 'dart:io';

import 'package:atomic_store_flutter/atomic_store_flutter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:openmeeting/boot_node.dart' show fetchObv;
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/obv.dart';
import 'package:path_provider/path_provider.dart';

/// On a real Atomic node (the Rust store, on this device): load a
/// municipality from openbesluitvorming.nl, write a vote, a ballot and a caucus
/// comment, and read them back after a restart. A restart is a second process,
/// so this runs twice:
///
///     flutter test integration_test/node_test.dart -d macos --dart-define=PHASE=write
///     flutter test integration_test/node_test.dart -d macos --dart-define=PHASE=check
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const phase = String.fromEnvironment('PHASE', defaultValue: 'write');
  const org = String.fromEnvironment('ORG', defaultValue: 'houten');

  testWidgets('writes persist on a real node ($phase)', (tester) async {
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/node_test');
    final state = File('${dir.path}/state.json');
    if (phase == 'write' && dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    final saved = state.existsSync() ? jsonDecode(state.readAsStringSync()) as Map<String, dynamic> : null;

    await AtomicFlutter.init();
    final node = await AtomicFlutter.open(
      path: '${dir.path}/test.db',
      agentSecret: saved?['secret'] as String?,
      agentName: 'Testraadslid',
      secretStore: MemoryAgentSecrets(),
      startPeers: false,
    );

    if (phase == 'write') {
      final loader = ObvLoader(fetchObv);
      final source = (await loader.sources()).firstWhere((s) => s.key == org);
      final load = await loader.load(node.store, source, me: 'Testraadslid');
      final c = Council(node.store, load.drives);
      await c.load();
      final docs = [
        for (final m in c.myMeetings)
          for (final i in c.agenda(m.subject)) ...c.docs(i.subject)
      ];
      expect(docs, isNotEmpty);
      final doc = docs.firstWhere((d) => d.kind != DocKind.motie);
      final vote = await c.openVote(doc.subject);
      await c.castBallot(vote.subject, Choice.voor);
      await c.postRemark(doc.subject, 'Testopmerking voor de fractie');
      expect(c.myBallot(vote.subject)?.choice, Choice.voor);
      final back = await node.store.getResourceOrNull(vote.subject, fresh: true);
      // ignore: avoid_print
      print('READBACK vote ${back?.subject}; doc children ${await node.store.backend.childSubjects(doc.subject)}; '
          'caucus children ${(await node.store.backend.childSubjects(load.drives.caucus)).length}');
      await Future<void>.delayed(const Duration(seconds: 3));
      state.writeAsStringSync(jsonEncode({
        'secret': node.identity.secret,
        'council': load.drives.council,
        'caucus': load.drives.caucus,
        'me': load.drives.me,
        'doc': doc.subject,
        'vote': vote.subject,
        'meetings': c.myMeetings.length,
        'docs': docs.length,
      }));
      // ignore: avoid_print
      print('WROTE ${c.myMeetings.length} meetings, ${docs.length} documents; vote ${vote.subject}');
      c.dispose();
    } else {
      expect(saved, isNotNull, reason: 'run PHASE=write first');
      final drives = CouncilDrives(
          council: saved!['council'] as String, caucus: saved['caucus'] as String, me: saved['me'] as String);
      final c = Council(node.store, drives);
      await c.load();
      expect(c.myMeetings, hasLength(saved['meetings'] as int));
      final doc = saved['doc'] as String;
      final direct = await node.store.getResourceOrNull(saved['vote'] as String);
      // ignore: avoid_print
      print('DOC ${c.doc(doc)?.name}; children ${await node.store.backend.childSubjects(doc)}; '
          'vote direct ${direct?.subject} parent ${direct?.getLink('https://atomicdata.dev/properties/parent')}; '
          'comments ${c.remarks(doc).length}; caucus children ${(await node.store.backend.childSubjects(drives.caucus)).length}');
      final vote = c.votes(saved['doc'] as String).single;
      expect(vote.subject, saved['vote']);
      expect(c.myBallot(vote.subject)?.choice, Choice.voor);
      expect(c.remarks(saved['doc'] as String).last.plain, 'Testopmerking voor de fractie');
      // ignore: avoid_print
      print('CHECKED ${c.myMeetings.length} meetings, ballot and comment persisted');
      c.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
