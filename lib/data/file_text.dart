import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:pdfrx/pdfrx.dart';

import 'models.dart';
import 'ocr.dart';

/// The most text kept of one file, in characters: about 200 full pages. It
/// travels with the file to every device that has it.
const maxFileText = 500000;

/// The largest Word text that is unpacked, in bytes.
const _maxUnpacked = 50 * 1024 * 1024;

/// Reads the text of a file; null when it is of a kind that has none.
typedef FileTextReader = Future<String?> Function(PickedFile file);

/// The plain text of [file], to search in: a PDF (its pages apart by a form
/// feed), a Word document (.docx), a spreadsheet (.xlsx), a presentation
/// (.pptx, its slides as pages) or a text file. Scanned pages and pictures are
/// read with [ocr]. Null for any other kind, and empty when there is no text
/// in it: [noTextSeen] when that was looked at with [ocr]. Throws when the file
/// cannot be read.
Future<String?> readFileText(PickedFile file,
    {PictureReader ocr = recognizeText}) async {
  final text = switch (file.mimetype) {
    'application/pdf' => await _pdf(file, ocr),
    _docx => await compute(docxText, file.bytes),
    _xlsx => await compute(xlsxText, file.bytes),
    _pptx => await compute(pptxText, file.bytes),
    'text/plain' ||
    'text/markdown' ||
    'text/csv' =>
      tidyText(utf8.decode(file.bytes, allowMalformed: true)),
    final m when m.startsWith('image/') => _seen(await ocr(file.bytes)),
    _ => null,
  };
  if (text == null || text == noTextSeen) return text;
  return tidyText(text);
}

/// Kept as the text of a scan without any words, so it is not looked at again.
/// An empty text is: the file has none, but maybe a picture of it.
const noTextSeen = ' ';

String? _seen(String? read) =>
    read != null && read.trim().isEmpty ? noTextSeen : read;

/// A page with fewer letters than this may be a scan with a stamp or a page
/// number on it.
const _scanLetters = 40;

/// The most scanned pages read of one file. A page can take a second.
const _maxScans = 200;

const _docx =
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document';

const _xlsx =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
const _pptx =
    'application/vnd.openxmlformats-officedocument.presentationml.presentation';

Future<String> _pdf(PickedFile file, PictureReader ocr) async {
  await pdfrxFlutterInitialize();
  final doc = await PdfDocument.openData(file.bytes, sourceName: file.name);
  try {
    final pages = <String>[];
    var length = 0, scans = 0;
    var canRead = true;
    Object? failed;
    for (final page in doc.pages) {
      var text = (await page.loadText())?.fullText ?? '';
      if (canRead &&
          scans < _maxScans &&
          text.replaceAll(RegExp(r'\s'), '').length < _scanLetters) {
        try {
          final read = await _scan(page, ocr);
          canRead = read != null;
          if (canRead) scans++;
          if (read != null && read.length > text.length) text = read;
        } catch (e) {
          failed = e;
        }
      }
      pages.add(text);
      length += text.length;
      if (length > maxFileText) break;
    }
    if (pages.every((p) => p.trim().isEmpty)) {
      // Not "no text": the next time may go well.
      if (failed != null) throw failed;
      if (scans > 0) return noTextSeen;
    }
    return pages.join('\f');
  } finally {
    await doc.dispose();
  }
}

/// The words on a picture of [page], at 200 dots per inch.
Future<String?> _scan(PdfPage page, PictureReader ocr) async {
  // A drawing can be a square metre: no side over 4000 dots.
  final scale = math.min(200 / 72, 4000 / math.max(page.width, page.height));
  final shown = await page.render(
      fullWidth: page.width * scale, fullHeight: page.height * scale);
  if (shown == null) return '';
  final ui.Image image;
  try {
    image = await shown.createImage();
  } finally {
    shown.dispose();
  }
  try {
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    return await ocr(png!.buffer.asUint8List());
  } finally {
    image.dispose();
  }
}

/// The words of [markdown], without its marks, to search in.
String plainMarkdown(String markdown) {
  final text = tidyText(markdown
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ')
      .replaceAllMapped(RegExp(r'!?\[([^\]]*)\]\([^)\s]*\)'), (m) => m[1]!)
      .replaceAll(
          RegExp(r'^[ \t]*\|?[ \t:|-]*-{3,}[ \t:|-]*$', multiLine: true), '')
      .replaceAll(RegExp(r'^[ \t]*(#{1,6}|>|[*+-])[ \t]+', multiLine: true), '')
      .replaceAll(RegExp(r'\*{1,3}|_{2,3}|`+'), '')
      .replaceAll(
          RegExp(r'(?<![\p{L}\p{N}])_|_(?![\p{L}\p{N}])', unicode: true), '')
      .replaceAll(RegExp(r'[ \t]*\|[ \t]*'), ' '));
  return text.length <= maxFileText ? text : text.substring(0, maxFileText);
}

/// The paragraphs of a Word document.
String docxText(Uint8List bytes) {
  final xml = _part(ZipDecoder().decodeBytes(bytes), 'word/document.xml');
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

/// The XML of one part of an Office file; empty when it is not there.
String _part(Archive zip, String name) {
  final entry = zip.findFile(name);
  if (entry == null || entry.size > _maxUnpacked) return '';
  return utf8.decode(entry.readBytes() ?? const [], allowMalformed: true);
}

/// The parts of [zip] called [prefix], a number and `.xml`, in that order.
List<String> _numbered(Archive zip, String prefix) {
  final name = RegExp('^${RegExp.escape(prefix)}(\\d+)\\.xml\$');
  final found = <(int, String)>[
    for (final f in zip.files)
      if (name.firstMatch(f.name) case final m?) (int.parse(m[1]!), f.name),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final f in found) f.$2];
}

/// The cells of a spreadsheet, a row on each line: texts and numbers as they
/// are stored, so a date is only found as the number Excel keeps for it.
String xlsxText(Uint8List bytes) {
  final zip = ZipDecoder().decodeBytes(bytes);
  final shared = [
    for (final m in _shared.allMatches(_part(zip, 'xl/sharedStrings.xml')))
      _texts(m[1]!),
  ];
  final out = StringBuffer();
  for (final m in _sheet.allMatches(_part(zip, 'xl/workbook.xml'))) {
    out.writeln(_unescape(m[1]!));
  }
  for (final sheet in _numbered(zip, 'xl/worksheets/sheet')) {
    for (final m in _cell.allMatches(_part(zip, sheet))) {
      if (m[2] == null) {
        out.writeln();
        continue;
      }
      final value = _value.firstMatch(m[2]!)?[1];
      final text = value == null
          ? _texts(m[2]!)
          : (m[1] ?? '').contains('t="s"')
              ? shared.elementAtOrNull(int.tryParse(value) ?? -1) ?? ''
              : _unescape(value);
      if (text.isNotEmpty) out.write('$text ');
      if (out.length > maxFileText) return '$out';
    }
    out.writeln();
  }
  return '$out';
}

final _shared = RegExp(r'<si>(.*?)</si>', dotAll: true);
final _sheet = RegExp(r'<sheet\s[^>]*?name="([^"]*)"');
final _cell = RegExp(r'<c\b([^>]*[^/>])?>(.*?)</c>|</row>', dotAll: true);
final _value = RegExp(r'<v>([^<]*)</v>');
final _run = RegExp(r'<t(?:\s[^>]*)?>([^<]*)</t>');
String _texts(String xml) =>
    [for (final m in _run.allMatches(xml)) _unescape(m[1]!)].join();

/// The slides of a presentation, each a page, with the speaker's notes left
/// out: those are often not meant for the reader.
String pptxText(Uint8List bytes) {
  final zip = ZipDecoder().decodeBytes(bytes);
  return [
    for (final slide in _numbered(zip, 'ppt/slides/slide'))
      [
        for (final m in _slide.allMatches(_part(zip, slide)))
          m[1] == null ? '\n' : _unescape(m[1]!),
      ].join(),
  ].join('\f');
}

final _slide = RegExp(r'<a:t(?:\s[^>]*)?>([^<]*)</a:t>|</a:p>|<a:br\b');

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
