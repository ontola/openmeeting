import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:pdfrx/pdfrx.dart';

import 'models.dart';

/// The most text kept of one file, in characters: about 200 full pages. It
/// travels with the file to every device that has it.
const maxFileText = 500000;

/// The largest Word text that is unpacked, in bytes.
const _maxUnpacked = 50 * 1024 * 1024;

/// Reads the text of a file; null when it is of a kind that has none.
typedef FileTextReader = Future<String?> Function(PickedFile file);

/// The plain text of [file], to search in: a PDF (its pages apart by a form
/// feed), a Word document (.docx) or a text file. Null for any other kind,
/// and empty when there is no text in it, such as a scan. Throws when the
/// file cannot be read.
Future<String?> readFileText(PickedFile file) async {
  final text = switch (file.mimetype) {
    'application/pdf' => await _pdf(file),
    _docx => await compute(docxText, file.bytes),
    'text/plain' ||
    'text/markdown' ||
    'text/csv' =>
      utf8.decode(file.bytes, allowMalformed: true),
    _ => null,
  };
  return text == null ? null : tidyText(text);
}

const _docx =
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document';

Future<String> _pdf(PickedFile file) async {
  await pdfrxFlutterInitialize();
  final doc = await PdfDocument.openData(file.bytes, sourceName: file.name);
  try {
    final pages = <String>[];
    var length = 0;
    for (final page in doc.pages) {
      final text = (await page.loadText())?.fullText ?? '';
      pages.add(text);
      length += text.length;
      if (length > maxFileText) break;
    }
    return pages.join('\f');
  } finally {
    await doc.dispose();
  }
}

/// The paragraphs of a Word document.
String docxText(Uint8List bytes) {
  final entry = ZipDecoder().decodeBytes(bytes).findFile('word/document.xml');
  if (entry == null || entry.size > _maxUnpacked) return '';
  final xml = utf8.decode(entry.readBytes() ?? const [], allowMalformed: true);
  final out = StringBuffer();
  for (final m in _word.allMatches(xml)) {
    final text = m.group(1);
    if (text != null) {
      out.write(_unescape(text));
    } else {
      out.write(m.group(0)!.startsWith('</w:p') ? '\n' : ' ');
    }
  }
  return '$out';
}

final _word = RegExp(r'<w:t(?:\s[^>]*)?>([^<]*)</w:t>|<w:(?:tab|br)\b|</w:p>');

String _unescape(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

/// [text] with words that were split at the end of a line put together, no
/// needless white space, and at most [maxFileText] long. Page breaks stay,
/// so the page of a word can be told; a file with only those is empty.
String tidyText(String text) {
  final t = text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      // PDFium marks a hyphen at the end of a line with U+0002 or U+FFFE.
      .replaceAllMapped(
          RegExp(
              '(\\p{L})[-\u00AD\u0002\uFFFE][ \\t]*\\n?[ \\t]*(?!(?:en|of)\\b)(?=\\p{Ll})',
              unicode: true),
          (m) =>
              m[0]!.contains(RegExp('[\\n\u00AD\u0002\uFFFE]')) ? m[1]! : m[0]!)
      .replaceAll(RegExp('[\u0000\u0002\u00AD\uFFFE\uFFFF]'), '')
      .replaceAll(RegExp(r'[ \t\u00A0]+'), ' ')
      .replaceAll(RegExp(r' ?\n ?'), '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n');
  if (t.trim().isEmpty) return '';
  return t.length > maxFileText ? t.substring(0, maxFileText) : t;
}
