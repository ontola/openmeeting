import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:intl/intl.dart';
import 'package:xml/xml.dart';

/// A piece of a Word, Excel or PowerPoint file, to read in the app: what it
/// says, not how it is laid out.
sealed class OfficeBlock {
  const OfficeBlock();
}

class OfficeHeading extends OfficeBlock {
  const OfficeHeading(this.text, [this.level = 1]);
  final String text;
  final int level;
}

/// Words of one paragraph in the same style.
typedef OfficeRun = ({String text, bool bold, bool italic});

class OfficeText extends OfficeBlock {
  const OfficeText(this.runs, {this.marker = '', this.depth = 0});
  final List<OfficeRun> runs;

  /// The bullet or number before it, as the file has it.
  final String marker;
  final int depth;
  String get text => runs.map((r) => r.text).join();
}

class OfficeTable extends OfficeBlock {
  const OfficeTable(this.rows, {this.left = 0});
  final List<List<String>> rows;

  /// How many rows of the file are left out.
  final int left;
  int get columns => rows.fold(0, (n, r) => math.max(n, r.length));
}

class OfficeImage extends OfficeBlock {
  const OfficeImage(this.bytes, this.label);
  final Uint8List bytes;
  final String label;
}

/// The most cells of one table that are shown.
const maxOfficeCells = 4000;

/// The largest part that is unpacked, in bytes.
const _maxPart = 50 * 1024 * 1024;

const _office = 'application/vnd.openxmlformats-officedocument';

/// Whether [readOffice] knows files of this type.
bool isReadable(String mimetype) =>
    mimetype == '$_office.wordprocessingml.document' ||
    mimetype == '$_office.spreadsheetml.sheet' ||
    mimetype == '$_office.presentationml.presentation' ||
    mimetype == 'text/plain';

/// What the file says, top to bottom. Throws when it cannot be read.
List<OfficeBlock> readOffice((String mimetype, Uint8List bytes) file) {
  final (mimetype, bytes) = file;
  if (mimetype == 'text/plain') {
    return [
      for (final line in const LineSplitter()
          .convert(utf8.decode(bytes, allowMalformed: true)))
        if (line.trim().isNotEmpty) OfficeText([_plain(line)])
    ];
  }
  final zip = _Zip(ZipDecoder().decodeBytes(bytes));
  if (mimetype.contains('wordprocessingml')) return _Word(zip).read();
  if (mimetype.contains('spreadsheetml')) return _Excel(zip).read();
  return _slides(zip);
}

OfficeRun _plain(String text) => (text: text, bold: false, italic: false);

/// The parts of an Office file.
class _Zip {
  _Zip(this.archive);
  final Archive archive;

  Uint8List? bytes(String name) {
    final entry = archive.findFile(name);
    return entry == null || entry.size > _maxPart ? null : entry.readBytes();
  }

  XmlElement? xml(String name) {
    final b = bytes(name);
    return b == null
        ? null
        : XmlDocument.parse(utf8.decode(b, allowMalformed: true)).rootElement;
  }

  /// The parts [name] refers to, by their id in it.
  Map<String, String> rels(String name) {
    final cut = name.lastIndexOf('/') + 1;
    final dir = name.substring(0, cut);
    final root = xml('${dir}_rels/${name.substring(cut)}.rels');
    return {
      for (final r in root?.childElements ?? const <XmlElement>[])
        if (r.getAttribute('TargetMode') != 'External')
          r.getAttribute('Id') ?? '': Uri.parse('/$dir')
              .resolve(r.getAttribute('Target') ?? '')
              .path
              .substring(1),
    };
  }

  /// The picture under [from], when the app can show it.
  OfficeImage? image(XmlElement from, Map<String, String> rels, String label) {
    final id = from.all('blip').firstOrNull?.attr('embed');
    final part = rels[id];
    if (part == null ||
        !RegExp(r'\.(png|jpe?g|gif|bmp|webp)$', caseSensitive: false)
            .hasMatch(part)) {
      return null;
    }
    final b = bytes(part);
    return b == null ? null : OfficeImage(b, label);
  }
}

/// By local name: the prefixes differ between programs.
extension on XmlElement {
  XmlElement? child(String name) =>
      childElements.where((e) => e.localName == name).firstOrNull;
  Iterable<XmlElement> named(String name) =>
      childElements.where((e) => e.localName == name);
  Iterable<XmlElement> all(String name) =>
      descendantElements.where((e) => e.localName == name);
  String? attr(String name) =>
      attributes.where((a) => a.localName == name).firstOrNull?.value;

  /// `w:val` of the child called [name].
  String? val(String name) => child(name)?.attr('val');

  /// A switch such as `w:b`: on when it is there and not set to off.
  bool on(String name) {
    final e = child(name);
    return e != null && !const {'0', 'false', 'off'}.contains(e.attr('val'));
  }
}

// Word.

typedef _Level = ({String format, String text, int start});

class _Word {
  _Word(this.zip);
  final _Zip zip;

  late final rels = zip.rels('word/document.xml');
  late final styles = <String, XmlElement>{
    for (final s
        in zip.xml('word/styles.xml')?.named('style') ?? const <XmlElement>[])
      s.attr('styleId') ?? '': s
  };
  late final _numbering = zip.xml('word/numbering.xml');
  final _levels = <String, List<_Level>>{};
  final _counts = <String, List<int?>>{};
  final _notes = <String>[];

  List<OfficeBlock> read() {
    final body = zip.xml('word/document.xml')?.child('body');
    if (body == null) throw const FormatException('Geen Word-document');
    final out = _blocks(body);
    if (_notes.isEmpty) return out;
    final notes = {
      for (final n in zip.xml('word/footnotes.xml')?.named('footnote') ??
          const <XmlElement>[])
        n.attr('id'): n
    };
    return [
      ...out,
      const OfficeHeading('Voetnoten', 2),
      for (final (i, id) in _notes.indexed)
        OfficeText([_plain(_words(notes[id]).trim())], marker: '${i + 1}')
    ];
  }

  String _words(XmlElement? e) => e == null
      ? ''
      : [for (final p in e.all('p')) _runs(p).map((r) => r.text).join()]
          .join('\n');

  List<OfficeBlock> _blocks(XmlElement parent) {
    final out = <OfficeBlock>[];
    for (final e in parent.childElements) {
      switch (e.localName) {
        case 'p':
          out.addAll(_paragraph(e));
        case 'tbl':
          out.add(_cut([
            for (final row in e.named('tr'))
              [
                for (final cell in row.named('tc')) ...[
                  _words(cell).trim(),
                  // A merged cell takes the room of the ones it covers.
                  for (var n = int.tryParse(
                              cell.child('tcPr')?.val('gridSpan') ?? '') ??
                          1;
                      n > 1;
                      n--)
                    '',
                ]
              ]
          ]));
        case 'sdt':
          if (e.child('sdtContent') case final c?) out.addAll(_blocks(c));
        case 'ins' || 'customXml' || 'smartTag':
          out.addAll(_blocks(e));
      }
    }
    return out;
  }

  /// [style] and the ones it builds on.
  Iterable<XmlElement> _chain(String? style) sync* {
    final seen = <String>{};
    while (style != null && seen.add(style)) {
      final s = styles[style];
      if (s == null) return;
      yield s;
      style = s.val('basedOn');
    }
  }

  List<OfficeBlock> _paragraph(XmlElement p) {
    final props = p.child('pPr');
    final chain = _chain(props?.val('pStyle')).toList();
    int? heading;
    for (final s in chain) {
      final name = s.val('name')?.toLowerCase() ?? '';
      if (name == 'title') heading = 1;
      if (RegExp(r'^heading (\d)').firstMatch(name) case final m?) {
        heading = int.parse(m[1]!);
      }
      if (heading != null) break;
    }
    final runs = _runs(p);
    final text = runs.map((r) => r.text).join().trim();
    final images = [
      for (final d in p.all('drawing'))
        if (zip.image(d, rels, d.all('docPr').firstOrNull?.attr('descr') ?? '')
            case final i?)
          i
    ];
    if (text.isEmpty) return images;

    final own = props?.child('numPr');
    final styled =
        chain.map((s) => s.child('pPr')?.child('numPr')).nonNulls.firstOrNull;
    final id = own?.val('numId') ?? styled?.val('numId');
    final depth =
        int.tryParse(own?.val('ilvl') ?? styled?.val('ilvl') ?? '') ?? 0;
    final marker = id == null || id == '0' ? '' : _marker(id, depth);
    return [
      heading == null
          ? OfficeText(runs, marker: marker, depth: marker.isEmpty ? 0 : depth)
          : OfficeHeading('$marker $text'.trim(), heading),
      ...images,
    ];
  }

  List<OfficeRun> _runs(XmlElement p) {
    final out = <OfficeRun>[];
    void walk(XmlElement e, bool bold, bool italic) {
      switch (e.localName) {
        // Not in the text any more, or there twice.
        case 'del' || 'moveFrom' || 'Fallback' || 'instrText' || 'pPr' || 'rPr':
          return;
        case 'p' when e != p:
          // A text box.
          out.add(_plain('\n'));
        case 'r':
          final r = e.child('rPr');
          bold = r?.on('b') ?? false;
          italic = r?.on('i') ?? false;
          if (r?.on('vanish') ?? false) return;
        case 't':
          out.add((text: e.innerText, bold: bold, italic: italic));
          return;
        case 'tab':
          out.add(_plain(' '));
        case 'br' || 'cr':
          out.add(_plain('\n'));
        case 'noBreakHyphen':
          out.add(_plain('-'));
        case 'footnoteReference':
          _notes.add(e.attr('id') ?? '');
          out.add(_plain('[${_notes.length}]'));
      }
      for (final c in e.childElements) {
        walk(c, bold, italic);
      }
    }

    walk(p, false, false);
    return out;
  }

  List<_Level> _levelsOf(String numId) => _levels[numId] ??= () {
        final all = _numbering;
        final num = all
            ?.named('num')
            .where((n) => n.attr('numId') == numId)
            .firstOrNull;
        final abstract = all
            ?.named('abstractNum')
            .where((a) => a.attr('abstractNumId') == num?.val('abstractNumId'))
            .firstOrNull;
        return [
          for (final (i, l)
              in (abstract?.named('lvl') ?? const <XmlElement>[]).indexed)
            (
              format: l.val('numFmt') ?? 'decimal',
              text: l.val('lvlText') ?? '',
              start: int.tryParse(num?.named('lvlOverride')
                          .where((o) => o.attr('ilvl') == '$i')
                          .firstOrNull
                          ?.val('startOverride') ??
                      l.val('start') ??
                      '') ??
                  1,
            )
        ];
      }();

  /// The bullet or number of the next paragraph in list [numId].
  String _marker(String numId, int depth) {
    final levels = _levelsOf(numId);
    final level = levels.elementAtOrNull(depth);
    if (level == null || level.format == 'none') return '';
    if (level.format == 'bullet') return '•';
    final counts = _counts[numId] ??= List.filled(levels.length, null);
    counts[depth] = (counts[depth] ?? level.start - 1) + 1;
    counts.fillRange(depth + 1, counts.length, null);
    return level.text.replaceAllMapped(RegExp(r'%(\d)'), (m) {
      final i = int.parse(m[1]!) - 1;
      final l = levels.elementAtOrNull(i);
      return l == null ? '' : _numeral(counts[i] ?? l.start, l.format);
    });
  }
}

String _numeral(int n, String format) {
  String letters() =>
      String.fromCharCode(97 + (n - 1) % 26) * ((n - 1) ~/ 26 + 1);
  String roman() {
    var left = n;
    final out = StringBuffer();
    for (final (v, s) in const [
      (1000, 'm'), (900, 'cm'), (500, 'd'), (400, 'cd'), (100, 'c'), //
      (90, 'xc'), (50, 'l'), (40, 'xl'), (10, 'x'), (9, 'ix'), (5, 'v'),
      (4, 'iv'), (1, 'i'),
    ]) {
      for (; left >= v; left -= v) {
        out.write(s);
      }
    }
    return '$out';
  }

  if (n < 1) return '$n';
  return switch (format) {
    'lowerLetter' => letters(),
    'upperLetter' => letters().toUpperCase(),
    'lowerRoman' => roman(),
    'upperRoman' => roman().toUpperCase(),
    'decimalZero' => '$n'.padLeft(2, '0'),
    _ => '$n',
  };
}

/// [rows] without empty ones at the end, and at most [maxOfficeCells].
OfficeTable _cut(List<List<String>> rows) {
  var end = rows.length;
  while (end > 0 && rows[end - 1].every((c) => c.isEmpty)) {
    end--;
  }
  final columns = rows.take(end).fold(1, (n, r) => math.max(n, r.length));
  final shown = math.min(end, math.max(1, maxOfficeCells ~/ columns));
  return OfficeTable(rows.sublist(0, shown), left: end - shown);
}

// Excel.

class _Excel {
  _Excel(this.zip);
  final _Zip zip;

  late final _shared = [
    for (final s
        in zip.xml('xl/sharedStrings.xml')?.named('si') ?? const <XmlElement>[])
      _text(s)
  ];

  /// The number format of each cell style.
  late final List<String> _formats = () {
    final root = zip.xml('xl/styles.xml');
    final own = {
      for (final f
          in root?.child('numFmts')?.childElements ?? const <XmlElement>[])
        f.attr('numFmtId'): f.attr('formatCode') ?? ''
    };
    return [
      for (final x
          in root?.child('cellXfs')?.childElements ?? const <XmlElement>[])
        own[x.attr('numFmtId')] ?? _builtIn[x.attr('numFmtId')] ?? ''
    ];
  }();

  late final bool _from1904;

  /// The words of a string, without the phonetic guide some have.
  static String _text(XmlElement e) => [
        for (final c in e.childElements)
          if (c.localName == 't')
            c.innerText
          else if (c.localName == 'r')
            c.child('t')?.innerText ?? ''
      ].join();

  List<OfficeBlock> read() {
    final book = zip.xml('xl/workbook.xml');
    if (book == null) throw const FormatException('Geen Excel-bestand');
    _from1904 = const {'1', 'true'}
        .contains(book.child('workbookPr')?.attr('date1904'));
    final rels = zip.rels('xl/workbook.xml');
    final sheets = [
      for (final s
          in book.child('sheets')?.childElements ?? const <XmlElement>[])
        if ((s.attr('state') ?? 'visible') == 'visible') s
    ];
    return [
      for (final s in sheets) ...[
        OfficeHeading(s.getAttribute('name') ?? '', 2),
        _sheet(zip.xml(rels[s.attributes
                .where((a) => a.localName == 'id' && a.name.prefix != null)
                .firstOrNull
                ?.value] ??
            '')),
      ]
    ];
  }

  OfficeTable _sheet(XmlElement? sheet) {
    final hidden = <int>{
      for (final c
          in sheet?.child('cols')?.childElements ?? const <XmlElement>[])
        if (const {'1', 'true'}.contains(c.attr('hidden')))
          for (var i = int.parse(c.attr('min') ?? '1');
              i <= math.min(int.parse(c.attr('max') ?? '1'), 16384);
              i++)
            i - 1
    };
    final rows = <List<String>>[];
    for (final row
        in sheet?.child('sheetData')?.childElements ?? const <XmlElement>[]) {
      if (const {'1', 'true'}.contains(row.attr('hidden'))) continue;
      final cells = <int, String>{};
      var at = -1;
      for (final c in row.childElements) {
        at = _column(c.attr('r')) ?? at + 1;
        final text = _cell(c);
        if (text.isNotEmpty) cells[at] = text;
      }
      // Empty rows apart are one empty row.
      if (cells.isEmpty && (rows.isEmpty || rows.last.isEmpty)) continue;
      final last = cells.keys.fold(-1, math.max);
      rows.add([
        for (var i = 0; i <= math.min(last, 199); i++)
          if (!hidden.contains(i)) cells[i] ?? ''
      ]);
    }
    return _cut(rows);
  }

  static int? _column(String? ref) {
    final letters = RegExp('^[A-Z]+').stringMatch(ref ?? '');
    return letters == null
        ? null
        : letters.codeUnits.fold(0, (n, c) => n * 26 + c - 64) - 1;
  }

  String _cell(XmlElement c) {
    final v = c.child('v')?.innerText ?? '';
    switch (c.attr('t')) {
      case 's':
        return _shared.elementAtOrNull(int.tryParse(v) ?? -1) ?? '';
      case 'inlineStr':
        return switch (c.child('is')) { final s? => _text(s), null => '' };
      case 'b':
        return v == '1' ? 'WAAR' : 'ONWAAR';
      case 'str' || 'e' || 'd':
        return v;
    }
    final n = double.tryParse(v);
    if (n == null) return v;
    return showCell(
        n, _formats.elementAtOrNull(int.tryParse(c.attr('s') ?? '') ?? 0) ?? '',
        from1904: _from1904);
  }

  static const _builtIn = {
    '1': '0', '2': '0.00', '3': '#,##0', '4': '#,##0.00', //
    '9': '0%', '10': '0.00%', '14': 'dd-mm-yyyy', '15': 'd-mmm-yy',
    '16': 'd-mmm', '17': 'mmm-yy', '18': 'h:mm', '19': 'h:mm:ss',
    '20': 'h:mm', '21': 'h:mm:ss', '22': 'd-m-yyyy h:mm', '37': '#,##0',
    '38': '#,##0', '39': '#,##0.00', '40': '#,##0.00', '41': '#,##0',
    '42': '€ #,##0', '43': '#,##0.00', '44': '€ #,##0.00', '45': 'mm:ss',
    '46': 'h:mm:ss', '47': 'mm:ss',
  };
}

/// [n] as a spreadsheet shows it in number format [format], the Dutch way.
String showCell(double n, String format, {bool from1904 = false}) {
  // Of "positive;negative;zero" only the first; without quoted text.
  final code = format
      .split(';')
      .first
      .replaceAll(RegExp(r'"[^"]*"|\\.|_.|\*.'), '')
      .replaceAll(RegExp(r'\[(?!\$|h|m|s)[^\]]*\]', caseSensitive: false), '');
  final bare = code.replaceAll(RegExp(r'\[\$[^\]]*\]'), '').toLowerCase();
  final day = bare.contains('d') || bare.contains('y') || bare.contains('mmm');
  final time = bare.contains('h') || bare.contains('s');
  if ((day || time) && !bare.contains('general') && n >= 0) {
    // Excel counts days, and thinks 1900 was a leap year.
    final days = n.floor();
    final minutes = ((n - days) * 24 * 60).round();
    final at = from1904
        ? DateTime.utc(1904, 1, 1 + days, 0, minutes)
        : DateTime.utc(1899, 12, (days < 60 ? 31 : 30) + days, 0, minutes);
    final clock = '${at.hour}:${'${at.minute}'.padLeft(2, '0')}';
    final date = bare.contains('d')
        ? '${at.day}-${at.month}-${at.year}'
        : bare.contains('m')
            ? '${at.month}-${at.year}'
            : '${at.year}';
    return [if (day) date, if (time) clock].join(' ');
  }
  final percent = code.contains('%');
  final decimals = RegExp(r'\.([0#?]+)').firstMatch(code)?[1]?.length;
  final whole = !code.contains('.') && code.contains('0');
  final number = NumberFormat.decimalPattern('nl')
    ..minimumFractionDigits = decimals ?? 0
    ..maximumFractionDigits = decimals ?? (whole ? 0 : 10);
  if (!code.contains(',')) number.turnOffGrouping();
  final text = number.format(percent ? n * 100 : n);
  return '${format.contains('€') ? '€ ' : ''}$text${percent ? '%' : ''}';
}

// PowerPoint.

/// The slides in the order they are shown. The speaker's notes stay out:
/// those are often not meant for the reader.
List<OfficeBlock> _slides(_Zip zip) {
  const main = 'ppt/presentation.xml';
  final show = zip.xml(main);
  if (show == null) throw const FormatException('Geen presentatie');
  final rels = zip.rels(main);
  final out = <OfficeBlock>[];
  var n = 0;
  for (final id
      in show.child('sldIdLst')?.childElements ?? const <XmlElement>[]) {
    final part = rels[id.attributes
        .where((a) => a.localName == 'id' && a.name.prefix != null)
        .firstOrNull
        ?.value];
    final slide = part == null ? null : zip.xml(part);
    if (slide == null) continue;
    n++;
    // Not shown in the presentation itself.
    if (slide.attr('show') == '0') continue;
    final pictures = zip.rels(part!);
    var title = '';
    final blocks = <OfficeBlock>[];
    for (final e in slide.descendantElements) {
      // The same shape again, for older programs.
      if (e.ancestorElements.any((a) => a.localName == 'Fallback')) continue;
      switch (e.localName) {
        case 'sp':
          final body = e.child('txBody');
          final kind = e.all('ph').firstOrNull?.attr('type') ?? '';
          if (body == null || const {'sldNum', 'dt', 'ftr'}.contains(kind)) {
            continue;
          }
          final texts = [
            for (final p in body.named('p'))
              if (_slideText(p) case final t when t.text.trim().isNotEmpty) t
          ];
          if (title.isEmpty && (kind == 'title' || kind == 'ctrTitle')) {
            title = texts.map((t) => t.text).join(' ').trim();
          } else {
            blocks.addAll(texts);
          }
        case 'tbl':
          blocks.add(_cut([
            for (final row in e.named('tr'))
              [
                for (final cell in row.named('tc'))
                  [for (final p in cell.all('p')) _slideText(p).text].join('\n')
              ]
          ]));
        case 'pic':
          final label = e.all('cNvPr').firstOrNull?.attr('descr') ?? '';
          if (zip.image(e, pictures, label) case final i?) blocks.add(i);
      }
    }
    out
      ..add(OfficeHeading(title.isEmpty ? 'Dia $n' : 'Dia $n: $title', 2))
      ..addAll(blocks);
  }
  return out;
}

OfficeText _slideText(XmlElement p) {
  final props = p.child('pPr');
  final depth = int.tryParse(props?.attr('lvl') ?? '') ?? 0;
  return OfficeText([
    for (final r in p.childElements)
      if (r.localName == 'br')
        _plain('\n')
      else if (r.child('t') case final t?)
        (
          text: t.innerText,
          bold: r.child('rPr')?.attr('b') == '1',
          italic: r.child('rPr')?.attr('i') == '1'
        )
  ],
      marker: depth > 0 || props?.child('buChar') != null ? '•' : '',
      depth: depth);
}
