import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/file_text.dart';
import 'package:openmeeting/data/listing.dart';

String part(Uint8List zip, String name) =>
    utf8.decode(ZipDecoder().decodeBytes(zip).findFile(name)!.readBytes()!);

void main() {
  final list = Listing('Moties & meer', [
    ['Datum', 'Titel', 'Tekst'],
    [
      DateTime(2026, 12, 22, 23, 30),
      LinkCell.of('Motie <één>', 'https://voorbeeld.nl/a?b=1&c=2'),
      '=1+1\nregel 2\u0002',
    ],
    ['', LinkCell.of('Zonder adres', 'did:ad:x'), 'x' * 40000],
  ]);

  test('an Excel file with dates, links and no formulas', () {
    final zip = list.xlsx();
    final sheet = part(zip, 'xl/worksheets/sheet1.xml');
    // 22 December 2026, as Excel counts it.
    expect(sheet, contains('<c r="A2" s="2"><v>46378</v></c>'));
    expect(sheet, contains('Motie &lt;één&gt;'));
    expect(sheet, contains('=1+1\nregel 2</t>'));
    expect(sheet, isNot(contains('<f>')));
    expect(sheet, contains('<hyperlink ref="B2" r:id="r1"/>'));
    expect(sheet, isNot(contains('ref="B3"')));
    expect(sheet, contains('<autoFilter ref="A1:C3"/>'));
    expect(part(zip, 'xl/worksheets/_rels/sheet1.xml.rels'),
        contains('Target="https://voorbeeld.nl/a?b=1&amp;c=2"'));
  });

  test('a Word file with the same list', () {
    final zip = list.docx();
    expect(docxText(zip),
        startsWith('Moties & meer\nDatum\nTitel\nTekst\n22-12-2026\n'));
    expect(part(zip, 'word/document.xml'), contains('<w:hyperlink r:id="r2">'));
    expect(
        part(zip, 'word/_rels/document.xml.rels'),
        contains('Id="r2" Type="http://schemas.openxmlformats.org/'
            'officeDocument/2006/relationships/hyperlink"'));
    if (Platform.environment['LISTING_OUT'] case final dir?) {
      File('$dir/lijst.docx').writeAsBytesSync(zip);
      File('$dir/lijst.xlsx').writeAsBytesSync(list.xlsx());
    }
  });
}
