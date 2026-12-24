import 'dart:convert';
import 'dart:typed_data';

/// [rows] as a CSV file that a Dutch Excel opens in columns: semicolons and
/// a byte order mark.
Uint8List csvBytes(List<List<String>> rows) => Uint8List.fromList(
    [0xEF, 0xBB, 0xBF, ...utf8.encode(rows.map(_row).join('\r\n'))]);

String _row(List<String> cells) => cells.map(_cell).join(';');

String _cell(String s) {
  // A spreadsheet runs a cell that starts like a formula; as text it cannot.
  final safe = RegExp(r'^[=+\-@\t\r]').hasMatch(s) ? "'$s" : s;
  return RegExp(r'[;"\r\n]').hasMatch(safe)
      ? '"${safe.replaceAll('"', '""')}"'
      : safe;
}
