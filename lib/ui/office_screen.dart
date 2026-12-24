import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';

import '../data/office_view.dart';
import 'common.dart';
import 'pdf_screen.dart' show FileBytes;
import 'theme.dart';

/// A Word, Excel, PowerPoint or text file to read in the app: the text,
/// tables and pictures, on any width.
class OfficeScreen extends StatelessWidget {
  const OfficeScreen(
      {super.key,
      required this.title,
      required this.file,
      required this.mimetype});
  final String title;

  /// The File to show.
  final String file;
  final String mimetype;

  static Route<void> route(String title, String file, String mimetype) =>
      MaterialPageRoute(
          builder: (_) =>
              OfficeScreen(title: title, file: file, mimetype: mimetype));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: FileBytes(
          file: file,
          waiting: const _Note('Het bestand komt nog binnen…'),
          builder: (context, bytes) =>
              _Pages(key: ValueKey(file), mimetype: mimetype, bytes: bytes),
        ),
      );
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(text,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.om.muted)),
        ),
      );
}

class _Pages extends StatefulWidget {
  const _Pages({super.key, required this.mimetype, required this.bytes});
  final String mimetype;
  final Uint8List bytes;
  @override
  State<_Pages> createState() => _PagesState();
}

class _PagesState extends State<_Pages> {
  late final Future<List<OfficeBlock>> _blocks =
      compute(readOffice, (widget.mimetype, widget.bytes));

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _blocks,
        builder: (context, s) {
          if (s.hasError) {
            return const _Note('Dit bestand kan de app niet lezen. '
                'Sla het op om het in een ander programma te openen.');
          }
          final blocks = s.data;
          if (blocks == null) return const _Note('Het bestand wordt geopend…');
          if (blocks.isEmpty) return const _Note('Dit bestand is leeg.');
          return OfficeView(blocks);
        },
      );
}

/// What a file says, top to bottom.
class OfficeView extends StatelessWidget {
  const OfficeView(this.blocks, {super.key});
  final List<OfficeBlock> blocks;

  @override
  Widget build(BuildContext context) => SelectionArea(
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 48),
          itemCount: blocks.length + 1,
          itemBuilder: (context, i) => Readable(
            child: i == 0
                ? Container(
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                        'Zonder de opmaak van het origineel. Grafieken en '
                        'andere tekeningen kunnen ontbreken.',
                        style:
                            TextStyle(color: context.om.muted, fontSize: 13)),
                  )
                : Align(
                    alignment: Alignment.centerLeft,
                    child: _block(context, blocks[i - 1])),
          ),
        ),
      );

  Widget _block(BuildContext context, OfficeBlock b) {
    final text = Theme.of(context).textTheme;
    return switch (b) {
      OfficeHeading(:final level) => Padding(
          padding: EdgeInsets.only(top: level < 3 ? 20 : 12, bottom: 6),
          child: Heading(Text(b.text,
              style: switch (level) {
                1 => text.headlineSmall,
                2 => text.titleLarge,
                _ => text.titleMedium,
              })),
        ),
      OfficeText() => Padding(
          padding:
              EdgeInsets.only(left: 16.0 * math.min(b.depth, 4), bottom: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (b.marker.isNotEmpty) ...[
              Text(b.marker, style: text.bodyLarge),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text.rich(
                  TextSpan(children: [
                    for (final r in b.runs)
                      TextSpan(
                          text: r.text,
                          style: TextStyle(
                              fontWeight: r.bold ? FontWeight.w700 : null,
                              fontStyle: r.italic ? FontStyle.italic : null)),
                  ]),
                  style: text.bodyLarge),
            ),
          ]),
        ),
      OfficeTable() => _Table(b),
      OfficeImage() => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 480),
            child: Image.memory(b.bytes,
                fit: BoxFit.contain,
                alignment: Alignment.centerLeft,
                semanticLabel: b.label.isEmpty ? 'Afbeelding' : b.label,
                errorBuilder: (c, e, s) => const SizedBox.shrink()),
          ),
        ),
    };
  }
}

/// A table that scrolls sideways when it is wider than the screen.
class _Table extends StatefulWidget {
  const _Table(this.table);
  final OfficeTable table;
  @override
  State<_Table> createState() => _TableState();
}

class _TableState extends State<_Table> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    final rows = widget.table.rows;
    final columns = widget.table.columns;
    if (columns == 0) {
      return Text('Dit blad is leeg.', style: TextStyle(color: om.muted));
    }
    // By the longest line, so nothing has to be measured.
    final size = MediaQuery.textScalerOf(context).scale(14);
    double width(int c) {
      final longest = rows.fold(
          0,
          (n, r) => c < r.length
              ? r[c].split('\n').fold(n, (n, l) => math.max(n, l.length))
              : n);
      return (longest * size * 0.62 + 20).clamp(size * 3, size * 20);
    }

    final number = RegExp(r'^(€ )?-?[\d.,]+%?$');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Scrollbar(
          controller: _scroll,
          thumbVisibility: true,
          child: SingleChildScrollView(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(bottom: 12),
            child: Table(
              border: TableBorder.all(color: om.line),
              columnWidths: {
                for (var c = 0; c < columns; c++) c: FixedColumnWidth(width(c))
              },
              children: [
                for (final (i, r) in rows.indexed)
                  TableRow(
                    decoration: BoxDecoration(color: i == 0 ? om.card : null),
                    children: [
                      for (var c = 0; c < columns; c++)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 6),
                          child: Text(r.elementAtOrNull(c) ?? '',
                              textAlign:
                                  number.hasMatch(r.elementAtOrNull(c) ?? '')
                                      ? TextAlign.right
                                      : null,
                              style: TextStyle(
                                  fontSize: 14,
                                  color: om.ink,
                                  fontWeight: i == 0 ? FontWeight.w600 : null)),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        if (widget.table.left > 0)
          Text(
              'Er zijn nog ${widget.table.left} rijen. '
              'Sla het bestand op om alles te zien.',
              style: TextStyle(color: om.muted)),
      ]),
    );
  }
}
