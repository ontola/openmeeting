import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:intl/intl.dart';

import 'csv.dart';

/// Text in a list that opens [url], such as the title of a document.
class LinkCell {
  const LinkCell(this.text, this.url);
  final String text;
  final String url;

  /// Without a web address it is plain text.
  static Object of(String text, String url) =>
      const {'http', 'https'}.contains(Uri.tryParse(url)?.scheme)
          ? LinkCell(text, url)
          : text;
}

/// A list to save as a file. The first of [rows] is its header; a cell is
/// text, a [DateTime] (a day) or a [LinkCell].
class Listing {
  const Listing(this.title, this.rows);
  final String title;
  final List<List<Object>> rows;

  Uint8List csv() => csvBytes([
        for (final r in rows) [for (final c in r) _plain(c)]
      ]);

  /// An Excel workbook: the header stays in view and filters, days are dates.
  Uint8List xlsx() {
    final links = <(String, String)>[];
    final sheet = StringBuffer();
    final columns = rows.first.length;
    for (final (y, row) in rows.indexed) {
      sheet.write('<row r="${y + 1}">');
      for (final (x, cell) in row.indexed) {
        final at = '${_column(x)}${y + 1}';
        if (cell is DateTime) {
          // Excel counts days from 30 December 1899.
          final day = DateTime.utc(cell.year, cell.month, cell.day)
              .difference(DateTime.utc(1899, 12, 30))
              .inDays;
          sheet.write('<c r="$at" s="2"><v>$day</v></c>');
          continue;
        }
        if (cell is LinkCell) links.add((at, cell.url));
        final style = y == 0
            ? 1
            : cell is LinkCell
                ? 3
                : 0;
        // As text, never as a formula. Excel takes 32,767 characters.
        final text = _plain(cell);
        sheet.write('<c r="$at" s="$style" t="inlineStr"><is>'
            '<t xml:space="preserve">'
            '${_xml(text.length > 32000 ? '${text.substring(0, 32000)}…' : text)}'
            '</t></is></c>');
      }
      sheet.write('</row>');
    }
    final all = 'A1:${_column(columns - 1)}${rows.length}';
    return _zip({
      '[Content_Types].xml': _types({
        '/xl/workbook.xml': 'spreadsheetml.sheet.main',
        '/xl/worksheets/sheet1.xml': 'spreadsheetml.worksheet',
        '/xl/styles.xml': 'spreadsheetml.styles',
      }),
      '_rels/.rels': _rels([('officeDocument', 'xl/workbook.xml', false)]),
      'xl/workbook.xml': '<workbook xmlns="$_sheetNs" xmlns:r="$_relNs">'
          '<sheets><sheet name="Lijst" sheetId="1" r:id="r1"/></sheets>'
          // Excel keeps the area of a filter under this name.
          '<definedNames><definedName name="_xlnm._FilterDatabase" '
          'localSheetId="0" hidden="1">'
          'Lijst!\$A\$1:\$${_column(columns - 1)}\$${rows.length}'
          '</definedName></definedNames></workbook>',
      'xl/_rels/workbook.xml.rels': _rels([
        ('worksheet', 'worksheets/sheet1.xml', false),
        ('styles', 'styles.xml', false),
      ]),
      'xl/styles.xml': '<styleSheet xmlns="$_sheetNs">'
          '<numFmts count="1"><numFmt numFmtId="164" formatCode="d\\-m\\-yyyy"/>'
          '</numFmts>'
          '<fonts count="3"><font><sz val="11"/><name val="Calibri"/></font>'
          '<font><b/><sz val="11"/><name val="Calibri"/></font>'
          '<font><u/><sz val="11"/><color rgb="FF0563C1"/>'
          '<name val="Calibri"/></font></fonts>'
          '<fills count="2"><fill><patternFill patternType="none"/></fill>'
          '<fill><patternFill patternType="gray125"/></fill></fills>'
          '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/>'
          '</border></borders>'
          '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" '
          'borderId="0"/></cellStyleXfs>'
          '<cellXfs count="4">'
          '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" '
          'applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf>'
          '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" '
          'applyFont="1"/>'
          '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" '
          'applyNumberFormat="1" applyAlignment="1">'
          '<alignment horizontal="left" vertical="top"/></xf>'
          '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" '
          'applyFont="1" applyAlignment="1">'
          '<alignment vertical="top" wrapText="1"/></xf>'
          '</cellXfs><cellStyles count="1">'
          '<cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
          '</styleSheet>',
      'xl/worksheets/sheet1.xml': '<worksheet xmlns="$_sheetNs" '
          'xmlns:r="$_relNs"><sheetViews><sheetView workbookViewId="0">'
          '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" '
          'state="frozen"/></sheetView></sheetViews><cols>'
          '${[
        for (final (x, w) in _widths().indexed)
          '<col min="${x + 1}" max="${x + 1}" width="$w" customWidth="1"/>'
      ].join()}'
          '</cols><sheetData>$sheet</sheetData><autoFilter ref="$all"/>'
          '${links.isEmpty ? '' : '<hyperlinks>${[
              for (final (n, (at, _)) in links.indexed)
                '<hyperlink ref="$at" r:id="r${n + 1}"/>'
            ].join()}</hyperlinks>'}'
          '</worksheet>',
      if (links.isNotEmpty)
        'xl/worksheets/_rels/sheet1.xml.rels':
            _rels([for (final (_, url) in links) ('hyperlink', url, true)]),
    });
  }

  /// A Word document: the title, and the list as a table on lying pages.
  Uint8List docx() {
    final links = <String>[];
    final table = StringBuffer();
    final widths = _widths();
    final sum = widths.fold(0, (a, b) => a + b);
    // The width between the margins, in twentieths of a point.
    final sizes = [for (final w in widths) (w * 14570) ~/ sum];
    for (final (y, row) in rows.indexed) {
      table.write('<w:tr><w:trPr><w:cantSplit/>'
          '${y == 0 ? '<w:tblHeader/>' : ''}</w:trPr>');
      for (final (x, cell) in row.indexed) {
        table.write('<w:tc><w:tcPr><w:tcW w:w="${sizes[x]}" w:type="dxa"/>'
            '${y == 0 ? '<w:shd w:val="clear" w:fill="EEEEEE"/>' : ''}'
            '</w:tcPr>');
        final style = y == 0
            ? '<w:rPr><w:b/></w:rPr>'
            : cell is LinkCell
                ? '<w:rPr><w:color w:val="0563C1"/><w:u w:val="single"/></w:rPr>'
                : '';
        for (final line in _plain(cell).split('\n')) {
          final run = '<w:r>$style'
              '<w:t xml:space="preserve">${_xml(line)}</w:t></w:r>';
          if (cell is LinkCell) links.add(cell.url);
          table.write('<w:p>${cell is LinkCell ? '<w:hyperlink '
              'r:id="r${links.length + 1}">$run</w:hyperlink>' : run}</w:p>');
        }
        table.write('</w:tc>');
      }
      table.write('</w:tr>');
    }
    const edges = ['top', 'left', 'bottom', 'right', 'insideH', 'insideV'];
    return _zip({
      '[Content_Types].xml': _types({
        '/word/document.xml': 'wordprocessingml.document.main',
        '/word/styles.xml': 'wordprocessingml.styles',
      }),
      '_rels/.rels': _rels([('officeDocument', 'word/document.xml', false)]),
      'word/_rels/document.xml.rels': _rels([
        ('styles', 'styles.xml', false),
        for (final url in links) ('hyperlink', url, true),
      ]),
      'word/styles.xml': '<w:styles xmlns:w="$_wordNs"><w:docDefaults>'
          '<w:rPrDefault><w:rPr><w:rFonts w:ascii="Calibri" '
          'w:hAnsi="Calibri" w:cs="Calibri"/><w:sz w:val="20"/>'
          '<w:lang w:val="nl-NL"/></w:rPr></w:rPrDefault></w:docDefaults>'
          '<w:style w:type="paragraph" w:default="1" w:styleId="Normal">'
          '<w:name w:val="Normal"/></w:style>'
          '<w:style w:type="paragraph" w:styleId="Heading1">'
          '<w:name w:val="heading 1"/><w:basedOn w:val="Normal"/>'
          '<w:pPr><w:spacing w:after="200"/><w:outlineLvl w:val="0"/></w:pPr>'
          '<w:rPr><w:b/><w:sz w:val="32"/></w:rPr></w:style></w:styles>',
      'word/document.xml': '<w:document xmlns:w="$_wordNs" '
          'xmlns:r="$_relNs"><w:body>'
          '<w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>'
          '${_xml(title)}</w:t></w:r></w:p>'
          '<w:tbl><w:tblPr><w:tblW w:w="14570" w:type="dxa"/><w:tblBorders>'
          '${[
        for (final e in edges)
          '<w:$e w:val="single" w:sz="4" w:space="0" w:color="BBBBBB"/>'
      ].join()}'
          '</w:tblBorders><w:tblLayout w:type="fixed"/><w:tblCellMar>'
          '<w:left w:w="80" w:type="dxa"/><w:right w:w="80" w:type="dxa"/>'
          '</w:tblCellMar></w:tblPr><w:tblGrid>'
          '${[for (final s in sizes) '<w:gridCol w:w="$s"/>'].join()}'
          '</w:tblGrid>$table</w:tbl><w:p/>'
          '<w:sectPr><w:pgSz w:w="16838" w:h="11906" w:orient="landscape"/>'
          '<w:pgMar w:top="1134" w:right="1134" w:bottom="1134" '
          'w:left="1134" w:header="567" w:footer="567" w:gutter="0"/>'
          '</w:sectPr></w:body></w:document>',
    });
  }

  /// The width of each column in characters, by its longest cell.
  List<int> _widths() => [
        for (var x = 0; x < rows.first.length; x++)
          rows
              .fold(
                  0,
                  (w, r) => switch (_plain(r[x]).length + 3) {
                        final n when n > w => n,
                        _ => w
                      })
              .clamp(12, 50)
      ];
}

final _day = DateFormat('d-M-y');

String _plain(Object cell) => switch (cell) {
      DateTime d => _day.format(d),
      LinkCell l => l.text,
      _ => '$cell',
    };

const _office = 'http://schemas.openxmlformats.org';
const _sheetNs = '$_office/spreadsheetml/2006/main';
const _wordNs = '$_office/wordprocessingml/2006/main';
const _relNs = '$_office/officeDocument/2006/relationships';

/// A for 0, Z for 25, AA for 26.
String _column(int x) =>
    (x < 26 ? '' : _column(x ~/ 26 - 1)) + String.fromCharCode(65 + x % 26);

/// [s] for in XML, without the control characters XML does not have.
String _xml(String s) => const HtmlEscape(HtmlEscapeMode.attribute)
    .convert(s.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), ''));

String _types(Map<String, String> parts) =>
    '<Types xmlns="$_office/package/2006/content-types">'
    '<Default Extension="rels" '
    'ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
    '<Default Extension="xml" ContentType="application/xml"/>'
    '${[
      for (final MapEntry(:key, :value) in parts.entries)
        '<Override PartName="$key" ContentType='
            '"application/vnd.openxmlformats-officedocument.$value+xml"/>'
    ].join()}</Types>';

/// Relations r1, r2 and so on: their type, target, and whether that is a web
/// address.
String _rels(List<(String, String, bool)> to) =>
    '<Relationships xmlns="$_office/package/2006/relationships">'
    '${[
      for (final (n, (type, target, external)) in to.indexed)
        '<Relationship Id="r${n + 1}" Type="$_relNs/$type" '
            'Target="${_xml(target)}"'
            '${external ? ' TargetMode="External"' : ''}/>'
    ].join()}</Relationships>';

Uint8List _zip(Map<String, String> files) {
  final zip = Archive();
  for (final MapEntry(:key, :value) in files.entries) {
    zip.addFile(ArchiveFile.bytes(
        key,
        utf8.encode('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
            '$value')));
  }
  return ZipEncoder().encodeBytes(zip);
}
