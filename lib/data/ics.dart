import 'dart:convert';
import 'dart:typed_data';

import 'council.dart';
import 'models.dart';

/// [m] as a file for a calendar app (iCalendar, RFC 5545). The same meeting
/// keeps its id, so a later file changes it there, and one with [remove]
/// takes it out. What is besloten or geheim goes without its name and place:
/// the app cannot guard another calendar.
Uint8List icsBytes(Council c, Meeting m, {bool remove = false, DateTime? now}) {
  final at = now ?? DateTime.now();
  final public = c.isPublic(m.r);
  final off = remove || m.state == MeetingState.cancelled;
  final lines = [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Ontola//OpenMeeting//NL',
    'METHOD:${remove ? 'CANCEL' : 'PUBLISH'}',
    'BEGIN:VEVENT',
    'UID:${_text(m.subject)}',
    'DTSTAMP:${_utc(at)}',
    // A later file wins from an earlier one.
    'SEQUENCE:${at.millisecondsSinceEpoch ~/ 60000}',
    'DTSTART:${_utc(m.startsAt)}',
    'DTEND:${_utc(m.endsAt ?? m.startsAt.add(const Duration(hours: 2)))}',
    'SUMMARY:${_text(public ? m.name : 'Besloten bijeenkomst')}',
    if (public && m.location.isNotEmpty) 'LOCATION:${_text(m.location)}',
    if (public && m.description.isNotEmpty)
      'DESCRIPTION:${_text(m.description)}',
    'STATUS:${off ? 'CANCELLED' : 'CONFIRMED'}',
    'END:VEVENT',
    'END:VCALENDAR',
  ];
  return utf8.encode(lines.map((l) => '${_fold(l)}\r\n').join());
}

String _utc(DateTime t) {
  final s = t.toUtc().toIso8601String().replaceAll(RegExp('[-:]'), '');
  return '${s.substring(0, 15)}Z';
}

String _text(String s) => s
    .replaceAll(r'\', r'\\')
    .replaceAll(';', r'\;')
    .replaceAll(',', r'\,')
    .replaceAll(RegExp(r'\r\n?|\n'), r'\n');

/// A line is at most 75 bytes; the rest goes on, after a space.
String _fold(String line) {
  final out = StringBuffer();
  var bytes = 0;
  for (final rune in line.runes) {
    final ch = String.fromCharCode(rune);
    final size = utf8.encode(ch).length;
    if (bytes + size > 75) {
      out.write('\r\n ');
      bytes = 1;
    }
    out.write(ch);
    bytes += size;
  }
  return '$out';
}
