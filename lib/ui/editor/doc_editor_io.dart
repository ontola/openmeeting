import 'package:atomic_embed/atomic_embed.dart';
import 'package:flutter/material.dart';

import '../../data/council.dart';
import 'doc_editor_none.dart' as none;

/// The Atomic document editor, reading and writing this device's store: what
/// one caucus member types shows up live for the others.
class DocEditor extends StatelessWidget {
  const DocEditor({super.key, required this.subject, required this.writing});
  final String subject;
  final CoWriting? writing;

  @override
  Widget build(BuildContext context) {
    final w = writing;
    if (w == null) return none.DocEditor(subject: subject, writing: null);
    return AtomicDocumentView(
        key: ValueKey(subject), subject: subject, call: w.embedCall);
  }
}
