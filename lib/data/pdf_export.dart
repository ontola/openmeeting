import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Offset;

import 'annotations.dart';

/// Writes annotations into a PDF as real PDF annotations, so any reader shows
/// them and the text of the document stays text. A comment gets a number on
/// its spot, and the comments are listed on pages at the end, as a printer
/// does not print pop-ups.

/// What goes on one page: strokes and comments, in points from the top left
/// of the page as shown.
class PdfNote {
  const PdfNote(
      {required this.page,
      required this.author,
      required this.text,
      this.at,
      this.when});

  /// 1 for the first; ignored without [at], a comment on the whole document.
  final int page;
  final Offset? at;

  /// Shown with the text: the name, and who can read it in the app.
  final String author;
  final String text;
  final DateTime? when;
}

class PdfInk {
  const PdfInk(this.page, this.stroke, this.author);
  final int page;
  final CanvasStroke stroke;
  final String author;
}

/// [pdf] with [ink] and [notes]. [pdf] has to be as PDFium saves it
/// (`PdfDocument.encodePdf`): one plain table of objects. Its own bytes stay
/// as they are; what is new is appended.
Uint8List annotatePdf(Uint8List pdf,
    {List<PdfInk> ink = const [],
    List<PdfNote> notes = const [],
    String title = ''}) {
  if (ink.isEmpty && notes.isEmpty) return pdf;
  final file = _Pdf(pdf);
  final pages = file.pages();
  final annots = <int, List<int>>{};
  final font = file.add('<</Type/Font/Subtype/Type1/BaseFont/Helvetica'
      '/Encoding/WinAnsiEncoding>>');

  // Markers first, so pen lines and numbers are on top of them.
  final strokes = [
    ...ink.where((i) => i.stroke.isMarker),
    ...ink.where((i) => !i.stroke.isMarker && !i.stroke.isNote),
  ];
  for (final i in strokes) {
    if (i.page < 1 || i.page > pages.length) continue;
    final page = pages[i.page - 1];
    final s = i.stroke;
    final path = [for (final p in s.path) page.toUser(p)];
    final rgb =
        [16, 8, 0].map((b) => _n(((s.color >>> b) & 0xFF) / 255)).join(' ');
    final alpha = _n((s.color >>> 24) / 255);
    final box = _box(path, s.width);
    final draw = StringBuffer('/G gs $rgb RG ${_n(s.width)} w 1 J 1 j ')
      ..write('${_p(path.first)} m ');
    for (final p in path.skip(1)) {
      draw.write('${_p(p)} l ');
    }
    if (path.length == 1) draw.write('${_p(path.first)} l ');
    draw.write('S');
    final look = file.addStream(
        '/Type/XObject/Subtype/Form/BBox[$box]/Resources<</ExtGState<</G'
        '<</CA $alpha/BM/${s.isMarker ? 'Multiply' : 'Normal'}>>>>>>'
        '${s.isMarker ? '/Group<</S/Transparency>>' : ''}',
        latin1.encode('$draw'));
    (annots[i.page] ??= []).add(
        file.add('<</Type/Annot/Subtype/Ink/F 4/Rect[$box]/C[$rgb]/CA $alpha'
            '/BS<</W ${_n(s.width)}>>/InkList[[${path.map(_p).join(' ')}]]'
            '/T ${_text(i.author)}/AP<</N $look 0 R>>>>'));
  }

  for (final (k, note) in notes.indexed) {
    final at = note.at;
    if (at == null || note.page < 1 || note.page > pages.length) continue;
    final page = pages[note.page - 1];
    final c = page.toUser(at);
    final label = '${k + 1}';
    final half = 6.0 + 2.5 * label.length;
    final box = '${_n(c.dx - half)} ${_n(c.dy - 8)} '
        '${_n(c.dx + half)} ${_n(c.dy + 8)}';
    final look = file.addStream(
        '/Type/XObject/Subtype/Form/BBox[0 0 ${_n(half * 2)} 16]'
        '/Matrix[${page.upright}]'
        '/Resources<</Font<</F $font 0 R>>>>',
        latin1.encode('1 0.95 0.6 rg 0.2 0.2 0.2 RG 1 w '
            '0.5 0.5 ${_n(half * 2 - 1)} 15 re B 0 0 0 rg '
            'BT /F 9 Tf ${_n(half - 2.5 * label.length)} 5 Td ($label) Tj ET'));
    (annots[note.page] ??= [])
        .add(file.add('<</Type/Annot/Subtype/Text/F 4/Name/Comment/Rect[$box]'
            '/C[1 0.95 0.6]/T ${_text(note.author)}'
            '/Contents ${_text(note.text)}'
            '${note.when == null ? '' : '/M ${_date(note.when!)}'}'
            '/AP<</N $look 0 R>>>>'));
  }

  annots.forEach((n, added) {
    final page = pages[n - 1];
    final had = file.array(page.dict['Annots']);
    page.dict['Annots'] =
        '[${[...had, for (final a in added) '$a 0 R'].join(' ')}]';
    file.replace(page.object, page.dict);
  });
  if (notes.isNotEmpty) _list(file, notes, font, title);
  return file.save();
}

/// Appends pages that list [notes].
void _list(_Pdf file, List<PdfNote> notes, int font, String title) {
  const width = 595.0, height = 842.0, margin = 56.0, size = 10.5, lead = 15.0;
  // An average Helvetica letter is about half as wide as it is high.
  final perLine = ((width - 2 * margin) / (size * 0.52)).floor();
  final lines = <(String, bool)>[
    ('Aantekeningen', true),
    if (title.isNotEmpty) ...[
      for (final l in _wrap(title, perLine)) (l, false),
    ],
    ('', false),
    for (final (k, n) in notes.indexed) ...[
      (
        '${k + 1}. ${n.at == null ? 'Bij het hele stuk' : 'Blz. ${n.page}'}, '
            '${n.author}',
        true
      ),
      for (final l in _wrap(n.text, perLine)) (l, false),
      ('', false),
    ],
  ];
  final perPage = ((height - 2 * margin) / lead).floor();
  final (root, tree) = file.root();
  final made = <int>[];
  for (var i = 0; i < lines.length; i += perPage) {
    final draw = StringBuffer('BT ${_n(margin)} ${_n(height - margin)} Td '
        '${_n(lead)} TL ');
    for (final (l, bold) in lines.skip(i).take(perPage)) {
      // Bold without a second font: the outline is drawn as well.
      draw.write('/F ${_n(size)} Tf ${bold ? '2 Tr 0.3 w' : '0 Tr'} '
          '(${_winAnsi(l)}) Tj T* ');
    }
    draw.write('ET');
    final content = file.addStream('', latin1.encode('$draw'));
    made.add(file.add('<</Type/Page/Parent $root 0 R'
        '/MediaBox[0 0 ${_n(width)} ${_n(height)}]/Rotate 0'
        '/Resources<</Font<</F $font 0 R>>>>/Contents $content 0 R>>'));
  }
  tree['Kids'] = '[${[
    ...file.array(tree['Kids']),
    for (final m in made) '$m 0 R'
  ].join(' ')}]';
  tree['Count'] = '${int.parse(tree['Count']!) + made.length}';
  file.replace(root, tree);
}

List<String> _wrap(String text, int width) => [
      for (final paragraph in text.split('\n'))
        ...() {
          final out = <String>[];
          var line = '';
          for (var word in paragraph.split(RegExp(r'\s+'))) {
            while (word.length > width) {
              if (line.isNotEmpty) out.add(line);
              line = '';
              out.add(word.substring(0, width));
              word = word.substring(width);
            }
            if (line.isNotEmpty && line.length + 1 + word.length > width) {
              out.add(line);
              line = word;
            } else {
              line = line.isEmpty ? word : '$line $word';
            }
          }
          return out..add(line);
        }()
    ];

String _n(double v) {
  final s = v.toStringAsFixed(3);
  return s.replaceFirst(RegExp(r'\.?0+$'), '');
}

String _p(Offset p) => '${_n(p.dx)} ${_n(p.dy)}';

String _box(List<Offset> path, double width) {
  var l = path.first.dx, r = l, b = path.first.dy, t = b;
  for (final p in path) {
    if (p.dx < l) l = p.dx;
    if (p.dx > r) r = p.dx;
    if (p.dy < b) b = p.dy;
    if (p.dy > t) t = p.dy;
  }
  return '${_n(l - width)} ${_n(b - width)} ${_n(r + width)} ${_n(t + width)}';
}

/// A PDF text string, in UTF-16 so every name is right.
String _text(String s) => '<FEFF${[
      for (final u in s.codeUnits) u.toRadixString(16).padLeft(4, '0')
    ].join()}>';

String _date(DateTime at) {
  final u = at.toUtc();
  String two(int n) => '$n'.padLeft(2, '0');
  return '(D:${u.year}${two(u.month)}${two(u.day)}'
      '${two(u.hour)}${two(u.minute)}${two(u.second)}Z)';
}

/// [s] for the standard font of a PDF: Western European letters. Others get
/// the letter closest to them, or a question mark.
String _winAnsi(String s) {
  const near = {
    'ş': 's', 'Ş': 'S', 'ı': 'i', 'İ': 'I', 'ğ': 'g', 'Ğ': 'G', //
    'č': 'c', 'Č': 'C', 'ć': 'c', 'Ć': 'C', 'ł': 'l', 'Ł': 'L',
    'ń': 'n', 'ą': 'a', 'ę': 'e', 'ś': 's', 'ź': 'z', 'ż': 'z',
    'ř': 'r', 'ě': 'e', 'đ': 'd', 'ő': 'o', 'ű': 'u',
  };
  const high = {
    '€': 0x80, '…': 0x85, 'š': 0x9A, 'Š': 0x8A, 'ž': 0x9E, 'Ž': 0x8E, //
    '‘': 0x91, '’': 0x92, '“': 0x93, '”': 0x94, '•': 0x95,
    '\u2013': 0x96, '\u2014': 0x97,
  };
  final out = StringBuffer();
  for (final rune in s.runes) {
    final c = String.fromCharCode(rune);
    final code = high[c] ??
        (rune >= 0x20 && rune < 0x7F || rune >= 0xA0 && rune <= 0xFF
            ? rune
            : (near[c] ?? '?').codeUnitAt(0));
    if (code == 0x28 || code == 0x29 || code == 0x5C) out.write(r'\');
    out.writeCharCode(code);
  }
  return '$out';
}

class _Page {
  _Page(this.object, this.dict, this.box, this.rotate);
  final int object;
  final Map<String, String> dict;

  /// Left, bottom, right, top of what is shown, in the page's own points.
  final List<double> box;
  final int rotate;

  Offset toUser(Offset p) => switch (rotate) {
        90 => Offset(box[0] + p.dy, box[1] + p.dx),
        180 => Offset(box[2] - p.dx, box[1] + p.dy),
        270 => Offset(box[2] - p.dy, box[3] - p.dx),
        _ => Offset(box[0] + p.dx, box[3] - p.dy),
      };

  /// The matrix that keeps a label upright on a page shown turned.
  String get upright => switch (rotate) {
        90 => '0 1 -1 0 0 0',
        180 => '-1 0 0 -1 0 0',
        270 => '0 -1 1 0 0 0',
        _ => '1 0 0 1 0 0',
      };
}

/// Just enough of a PDF to append to it.
class _Pdf {
  _Pdf(this._bytes) : _s = latin1.decode(_bytes) {
    final start = _s.lastIndexOf('startxref');
    _xref = start < 0
        ? -1
        : int.tryParse(
                _s.substring(start + 9).trim().split(RegExp(r'\s')).first) ??
            -1;
    if (_xref < 0 || !_s.startsWith('xref', _xref)) {
      throw const FormatException('Deze PDF kan niet worden bewerkt');
    }
    final trailer = _s.indexOf('trailer', _xref);
    for (final part
        in RegExp(r'(\d+) (\d+)\s*[\r\n]+((?:\d{10} \d{5} [nf]\s*)*)')
            .allMatches(_s.substring(_xref + 4, trailer))) {
      var n = int.parse(part[1]!);
      for (final e in RegExp(r'(\d{10}) \d{5} ([nf])').allMatches(part[3]!)) {
        if (e[2] == 'n') _at[n] = int.parse(e[1]!);
        n++;
      }
    }
    _trailer = _dict(trailer + 7);
    _next = int.parse(_trailer['Size']!);
  }

  final Uint8List _bytes;
  final String _s;
  late final int _xref;
  late final Map<String, String> _trailer;
  late int _next;
  final _at = <int, int>{};
  final _new = <int, List<int>>{};

  int add(String body) {
    _new[_next] = latin1.encode(body);
    return _next++;
  }

  int addStream(String dict, List<int> data) {
    _new[_next] = [
      ...latin1.encode('<<$dict/Length ${data.length}>>stream\n'),
      ...data,
      ...latin1.encode('\nendstream'),
    ];
    return _next++;
  }

  void replace(int object, Map<String, String> dict) =>
      _new[object] = latin1.encode('<<${[
        for (final e in dict.entries) '/${e.key} ${e.value}'
      ].join()}>>');

  /// The object number of the page tree's root, and its dictionary.
  (int, Map<String, String>) root() {
    final pages = _ref(_object(_ref(_trailer['Root'])!)['Pages'])!;
    return (pages, _object(pages));
  }

  List<_Page> pages() {
    final out = <_Page>[];
    void walk(int n, Map<String, String> inherited, int depth) {
      if (depth > 40) return;
      final d = _object(n);
      final all = {...inherited, ...d};
      if (d.containsKey('Kids')) {
        final down = {
          for (final k in ['MediaBox', 'CropBox', 'Rotate'])
            if (all[k] != null) k: all[k]!
        };
        for (final k in array(d['Kids'])) {
          walk(_ref(k)!, down, depth + 1);
        }
        return;
      }
      List<double>? box(String key) {
        final v = [
          for (final x in array(all[key])) double.tryParse(_value(x)) ?? 0
        ];
        if (v.length != 4) return null;
        return [
          v[0] < v[2] ? v[0] : v[2],
          v[1] < v[3] ? v[1] : v[3],
          v[0] < v[2] ? v[2] : v[0],
          v[1] < v[3] ? v[3] : v[1],
        ];
      }

      final media = box('MediaBox') ?? [0, 0, 612, 792];
      final crop = box('CropBox') ?? media;
      out.add(_Page(
          n,
          d,
          [
            crop[0] > media[0] ? crop[0] : media[0],
            crop[1] > media[1] ? crop[1] : media[1],
            crop[2] < media[2] ? crop[2] : media[2],
            crop[3] < media[3] ? crop[3] : media[3],
          ],
          (double.tryParse(_value(all['Rotate'] ?? '0')) ?? 0).round() % 360));
    }

    walk(root().$1, const {}, 0);
    return out;
  }

  /// The parts of an array, also when [v] refers to one.
  List<String> array(String? v) {
    if (v == null) return const [];
    final s = _value(v).trim();
    if (!s.startsWith('[')) return const [];
    final out = <String>[];
    var i = 1;
    while (true) {
      i = _skip(s, i);
      if (i >= s.length || s[i] == ']') return out;
      final end = _end(s, i);
      out.add(s.substring(i, end));
      i = end;
    }
  }

  static int? _ref(String? v) {
    final m = v == null ? null : RegExp(r'^\s*(\d+)\s+\d+\s+R').firstMatch(v);
    return m == null ? null : int.parse(m[1]!);
  }

  /// [v], or what it refers to.
  String _value(String v) {
    final n = _ref(v);
    if (n == null) return v;
    final start = _skip(_s, _s.indexOf('obj', _at[n]!) + 3);
    return _s.substring(start, _end(_s, start));
  }

  Map<String, String> _object(int n) => _dict(_s.indexOf('obj', _at[n]!) + 3);

  Map<String, String> _dict(int from) {
    final out = <String, String>{};
    var i = _skip(_s, from);
    if (!_s.startsWith('<<', i)) {
      throw const FormatException('Deze PDF kan niet worden bewerkt');
    }
    i += 2;
    while (true) {
      i = _skip(_s, i);
      if (_s.startsWith('>>', i)) return out;
      final key = _end(_s, i);
      final start = _skip(_s, key);
      final end = _end(_s, start);
      out[_s.substring(i + 1, key)] = _s.substring(start, end);
      i = end;
    }
  }

  static bool _space(String c) => ' \n\r\t\f\u0000'.contains(c);

  static int _skip(String s, int i) {
    while (i < s.length && _space(s[i])) {
      i++;
    }
    return i;
  }

  static final _reference = RegExp(r'\d+\s+\d+\s+R(?![A-Za-z])');
  static final _delimiter = RegExp(r'[\s\u0000()<>\[\]{}/%]');

  /// Where the value that starts at [i] ends.
  static int _end(String s, int i) {
    if (i >= s.length) throw const FormatException('Onverwacht einde');
    if (s.startsWith('<<', i) || s[i] == '[') {
      final close = s[i] == '[' ? ']' : '>>';
      var j = i + (s[i] == '[' ? 1 : 2);
      while (true) {
        j = _skip(s, j);
        if (s.startsWith(close, j)) return j + close.length;
        j = _end(s, j);
      }
    }
    if (s[i] == '<') return s.indexOf('>', i) + 1;
    if (s[i] == '(') {
      var depth = 0;
      for (var j = i; j < s.length; j++) {
        if (s[j] == r'\') {
          j++;
        } else if (s[j] == '(') {
          depth++;
        } else if (s[j] == ')' && --depth == 0) {
          return j + 1;
        }
      }
      throw const FormatException('Onverwacht einde');
    }
    final ref = _reference.matchAsPrefix(s, i);
    if (ref != null) return ref.end;
    final next = s.indexOf(_delimiter, i + 1);
    return next < 0 ? s.length : next;
  }

  Uint8List save() {
    final out = BytesBuilder()..add(_bytes);
    if (_bytes.last != 10) out.addByte(10);
    final table = StringBuffer('xref\n');
    for (final n in _new.keys.toList()..sort()) {
      table.write('$n 1\n${'${out.length}'.padLeft(10, '0')} 00000 n \n');
      out
        ..add(latin1.encode('$n 0 obj\n'))
        ..add(_new[n]!)
        ..add(latin1.encode('\nendobj\n'));
    }
    final at = out.length;
    final trailer = {..._trailer, 'Size': '$_next', 'Prev': '$_xref'};
    out.add(latin1.encode('${table}trailer\n<<'
        '${[for (final e in trailer.entries) '/${e.key} ${e.value}'].join()}'
        '>>\nstartxref\n$at\n%%EOF\n'));
    return out.takeBytes();
  }
}
