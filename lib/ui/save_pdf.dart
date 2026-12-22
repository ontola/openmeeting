import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../data/annotations.dart';
import '../data/council.dart';
import '../data/models.dart';
import '../data/pdf_export.dart';
import 'common.dart';
import 'theme.dart';

/// Whether [doc] may leave the app as a file. Not when the clerk took that
/// away, and not what is geheim: outside the
/// app nothing guards who reads it.
bool canSavePdf(Council c, String doc) {
  final d = c.doc(doc);
  return d != null && c.mayDownload && c.secrecyOfDoc(d) != Secrecy.geheim;
}

/// What is written on [doc] for [audiences]: strokes, and comments by page with
/// those on the whole document last. What was written on an earlier version
/// comes with its place in [carried]; a comment without one goes last.
(List<PdfInk>, List<PdfNote>) pdfMarks(
    Council c, String doc, Set<Audience> audiences,
    {CarriedMarks? carried}) {
  final ink = <PdfInk>[];
  final notes = <PdfNote>[];
  String label(String? name, Audience to) => to.group == null
      ? '${name ?? 'Onbekend'} (${to.channel.label.toLowerCase()})'
      : '${name ?? 'Onbekend'} (gedeeld)';
  void add(Annotations a, int page, List<CanvasStroke> strokes) {
    if (!audiences.contains(a.to)) return;
    final who = label(c.member(a.author)?.name, a.to);
    for (final s in strokes) {
      s.isNote
          ? notes.add(
              PdfNote(page: page, at: s.path.first, author: who, text: s.text!))
          : ink.add(PdfInk(page, s, who));
    }
  }

  for (final a in c.annotationsOn(doc)) {
    add(a, a.page, a.strokes);
  }
  if (carried != null) {
    for (final (a, page, strokes) in carried.others) {
      add(a, page, strokes);
    }
    for (final (a, _, page, stroke) in carried.mine) {
      add(a, page, [stroke]);
    }
  }
  final d = c.doc(doc);
  for (final r in c.remarks(doc)) {
    if (!audiences.contains(r.to)) continue;
    final spot =
        d != null && c.isOnOldVersion(d, r) ? carried?.spots[r.id] : r.spot;
    notes.add(PdfNote(
        page: spot?.page ?? 0,
        at: spot == null ? null : Offset(spot.x, spot.y),
        author: label((r.mine ? c.me : r.member)?.name, r.to),
        text: r.plain,
        when: r.at));
  }
  // Stable for one spot after the other: page, then from top to bottom.
  final order = {for (final (i, n) in notes.indexed) n: i};
  notes.sort((a, b) {
    if ((a.at == null) != (b.at == null)) return a.at == null ? 1 : -1;
    final page = a.page.compareTo(b.page);
    if (page != 0) return page;
    final y = (a.at?.dy ?? 0).compareTo(b.at?.dy ?? 0);
    return y != 0 ? y : order[a]!.compareTo(order[b]!);
  });
  return (ink, notes);
}

/// Saves [doc] as a PDF, with the annotations the member picks. [read] gives
/// its bytes as PDFium saves them.
Future<void> showSavePdf(
    BuildContext context, String doc, Future<Uint8List> Function() read,
    {CarriedMarks? carried}) async {
  final c = context.council;
  final d = c.doc(doc);
  if (d == null) return;
  int count(Audience to) {
    final (ink, notes) = pdfMarks(c, doc, {to}, carried: carried);
    return ink.length + notes.length;
  }

  final counts = {
    for (final to in {
      for (final a in c.annotations(doc)) a.to,
      for (final r in c.remarks(doc)) r.to,
    }.toList()
      ..sort((a, b) => a.channel.index.compareTo(b.channel.index)))
      if (count(to) case final n when n > 0) to: n
  };
  final chosen = {
    if (counts.containsKey(Audience.prive)) Audience.prive,
  };
  final ok = counts.isEmpty ||
      await showDialog<bool>(
            context: context,
            builder: (context) => StatefulBuilder(
              builder: (context, setState) => AlertDialog(
                title: const Text('Opslaan als PDF'),
                content: SizedBox(
                  width: 420,
                  child: SingleChildScrollView(
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text('Welke aantekeningen gaan mee?'),
                          const SizedBox(height: 8),
                          for (final e in counts.entries)
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(c.audienceLabel(e.key)),
                              subtitle: Text(e.value == 1
                                  ? '1 aantekening'
                                  : '${e.value} aantekeningen'),
                              value: chosen.contains(e.key),
                              onChanged: (on) => setState(() => on ?? false
                                  ? chosen.add(e.key)
                                  : chosen.remove(e.key)),
                            ),
                          const SizedBox(height: 8),
                          Text(
                              'Wie het bestand krijgt, kan alles lezen wat je '
                              'hier aanvinkt.',
                              style: TextStyle(
                                  color: context.om.muted, fontSize: 13)),
                        ]),
                  ),
                ),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Annuleren')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Opslaan')),
                ],
              ),
            ),
          ) ==
          true;
  if (!ok || !context.mounted) return;
  await act(context, () async {
    final (ink, notes) = pdfMarks(c, doc, chosen, carried: carried);
    final bytes =
        annotatePdf(await read(), ink: ink, notes: notes, title: d.name);
    // Not every file system takes these in a name.
    final name = d.name.replaceAll(RegExp(r'[\\/:*?"<>|]+'), ' ').trim();
    await FilePicker.saveFile(
        dialogTitle: 'PDF opslaan',
        fileName: '${name.isEmpty ? 'stuk' : name}.pdf',
        bytes: bytes);
  });
}
