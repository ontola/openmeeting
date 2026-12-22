import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/office_view.dart';

/// Word, Excel and PowerPoint files as the app shows them. The fixtures were
/// made with python-docx, openpyxl and python-pptx.
void main() {
  List<OfficeBlock> read(String name) => readOffice(
      (mimetypeOf(name), File('test/fixtures/$name').readAsBytesSync()));

  String show(OfficeBlock b) => switch (b) {
        OfficeHeading() => '${'#' * b.level} ${b.text}',
        OfficeText() => '${'  ' * b.depth}${b.marker} ${b.text}'.trimRight(),
        OfficeTable() => b.rows.map((r) => r.join('|')).join(' / '),
        OfficeImage() => '[beeld]',
      };

  test('Word: headings, lists, tables and pictures', () {
    final blocks = read('lezen.docx');
    expect(blocks.map(show), [
      '# Advies fietsparkeren',
      '# Aanleiding',
      ' De raad vroeg om meer plekken bij het station.',
      '• Eerste punt',
      '• Dieper',
      '1. Stap een',
      '2. Stap twee',
      'Post|2027|2028 / Rekken|12.500|3.000 / Totaal||15.500',
      '[beeld]',
    ]);
    final runs = (blocks[2] as OfficeText).runs;
    expect(runs.where((r) => r.bold).single.text, 'meer plekken');
  });

  test('Word: numbered articles, footnotes, and no removed text', () {
    final zip = Archive();
    void add(String name, String inner) {
      final b = utf8.encode('<?xml version="1.0"?>$inner');
      zip.add(ArchiveFile(name, b.length, b));
    }

    const w = 'xmlns:w="http://w"';
    String p(String numbering, String runs) =>
        '<w:p><w:pPr>$numbering</w:pPr>$runs</w:p>';
    String num(int level) =>
        '<w:numPr><w:ilvl w:val="$level"/><w:numId w:val="7"/></w:numPr>';
    String t(String s) => '<w:r><w:t>$s</w:t></w:r>';
    add(
        'word/document.xml',
        '<w:document $w><w:body>'
            '${p('<w:pStyle w:val="Kop1"/>', t('Regels'))}'
            '${p(num(0), t('Een'))}${p(num(1), t('Lid'))}'
            '${p(num(1), t('Lid'))}${p(num(0), t('Twee'))}${p(num(1), t('Lid'))}'
            '${p('', '${t('Blijft')}<w:del><w:r><w:delText>weg</w:delText></w:r></w:del>'
                '<w:moveFrom>${t('verhuisd')}</w:moveFrom><w:ins>${t(' nieuw')}</w:ins>'
                '<w:r><w:footnoteReference w:id="2"/></w:r>')}'
            '</w:body></w:document>');
    add(
        'word/styles.xml',
        '<w:styles $w><w:style w:styleId="Kop1"><w:name w:val="heading 1"/>'
            '</w:style></w:styles>');
    add(
        'word/numbering.xml',
        '<w:numbering $w><w:abstractNum w:abstractNumId="3">'
            '<w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="decimal"/>'
            '<w:lvlText w:val="Artikel %1"/></w:lvl>'
            '<w:lvl w:ilvl="1"><w:start w:val="1"/><w:numFmt w:val="lowerLetter"/>'
            '<w:lvlText w:val="%1.%2"/></w:lvl></w:abstractNum>'
            '<w:num w:numId="7"><w:abstractNumId w:val="3"/></w:num>'
            '</w:numbering>');
    add('word/footnotes.xml',
        '<w:footnotes $w><w:footnote w:id="2">${p('', t('Bron'))}</w:footnote></w:footnotes>');
    final blocks = readOffice(
        (mimetypeOf('x.docx'), Uint8List.fromList(ZipEncoder().encode(zip))));
    expect(blocks.map(show), [
      '# Regels',
      'Artikel 1 Een',
      '  1.a Lid',
      '  1.b Lid',
      'Artikel 2 Twee',
      '  2.a Lid',
      ' Blijft nieuw[1]',
      '## Voetnoten',
      '1 Bron',
    ]);
  });

  test('Excel: sheets with amounts, shares and dates, hidden parts left out',
      () {
    expect(read('lezen.xlsx').map(show), [
      '## Begroting',
      'Post|Bedrag|Aandeel|Datum / Rekken|€ 12.500,50|25%|15-1-2027 13:30'
          ' / ||||3,14 / WAAR',
      '## Leeg',
      '',
    ]);
  });

  test('numbers the way a spreadsheet shows them', () {
    expect(showCell(1234.5, ''), '1234,5');
    expect(showCell(1234.5, '#,##0'), '1.235');
    expect(showCell(-3, '0.00;[Red]-0.00'), '-3,00');
    expect(showCell(46037, 'd mmmm yyyy'), '15-1-2026');
    expect(showCell(1, 'd-m-yyyy'), '1-1-1900');
    expect(showCell(0.5, 'h:mm'), '12:00');
    expect(showCell(5, '0 "dagen"'), '5');
  });

  test('PowerPoint: slides with their title, without the notes', () {
    expect(read('lezen.pptx').map(show), [
      '## Dia 1: Stationsplein',
      ' Meer groen',
      '  • Tien bomen',
      '## Dia 2',
      '[beeld]',
      'Kop| / |7',
    ]);
  });

  test('plain text, and a broken file', () {
    final blocks = readOffice(
        ('text/plain', Uint8List.fromList(utf8.encode('een\n\ntwee'))));
    expect(blocks.map(show), [' een', ' twee']);
    expect(
        () => readOffice((mimetypeOf('x.docx'), Uint8List.fromList([1, 2, 3]))),
        throwsA(anything));
  });

  for (final name in ['advies.docx', 'begroting.xlsx', 'presentatie.pptx']) {
    test('$name can be read', () => expect(read(name), isNotEmpty));
  }
}
