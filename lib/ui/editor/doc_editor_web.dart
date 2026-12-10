import 'package:atomic_embed/web.dart';
import 'package:atomic_store/atomic_store.dart';
import 'package:flutter/material.dart';

import '../../data/council.dart';
import '../common.dart';

/// The Atomic document editor in a browser: the same page as in the app, in
/// an iframe with a store of its own in this tab. Writing works and stays
/// while the tab is open; it does not sync with the tablets.
class DocEditor extends StatelessWidget {
  const DocEditor({super.key, required this.subject, required this.writing});
  final String subject;
  final CoWriting? writing;

  @override
  Widget build(BuildContext context) {
    final r = context.council.resource(subject);
    seedMemoryResource(subject, {
      Props.isA: r?.classes.toList() ?? [Classes.documentV2],
      if (r?.name != null) Props.name: r!.name,
      if (r?.parent != null) Props.parent: r!.parent,
    });
    return MemoryDocumentView(key: ValueKey(subject), subject: subject);
  }
}
