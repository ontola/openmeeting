import 'package:atomic_embed/web.dart';
import 'package:atomic_sync/atomic_sync.dart';
import 'package:flutter/material.dart';

import '../../data/council.dart';
import '../common.dart';
import 'doc_editor_none.dart' as none;

/// The Atomic document editor in a browser: the same page as in the app, in
/// an iframe with a store of its own in this tab. Writing works and stays
/// while the tab is open; it does not sync with the tablets. So it is only
/// for the demo: the signed-in web app has no [writing] and says so.
class DocEditor extends StatelessWidget {
  const DocEditor({super.key, required this.subject, required this.writing});
  final String subject;
  final CoWriting? writing;

  @override
  Widget build(BuildContext context) {
    if (writing == null) {
      return none.DocEditor(subject: subject, writing: writing);
    }
    final r = context.council.resource(subject);
    seedMemoryResource(subject, {
      Props.isA: r?.classes.toList() ?? [Classes.documentV2],
      if (r?.name != null) Props.name: r!.name,
      if (r?.parent != null) Props.parent: r!.parent,
    });
    return MemoryDocumentView(key: ValueKey(subject), subject: subject);
  }
}
