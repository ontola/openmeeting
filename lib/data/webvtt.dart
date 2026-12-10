import 'models.dart';

/// The cues of a WebVTT file as transcript [Segment]s: subtitles made for a
/// recording (such as Whisper's on the LiveKit box) become the same
/// captions and searchable transcript as an ORI recording's segments.
/// Cue settings, identifiers, NOTE/STYLE blocks and markup are left out.
List<Segment> parseWebVtt(String source) {
  final blocks = source
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split(RegExp(r'\n{2,}'));
  final out = <Segment>[];
  for (final block in blocks) {
    final lines = block.split('\n').where((l) => l.trim().isNotEmpty).toList();
    final timing = lines.indexWhere((l) => l.contains('-->'));
    if (timing < 0) continue;
    final parts = lines[timing].split('-->');
    final start = _seconds(parts[0]);
    final end = _seconds(parts[1].trim().split(RegExp(r'\s+')).first);
    if (start == null || end == null) continue;
    final text = lines
        .skip(timing + 1)
        .join(' ')
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (text.isEmpty) continue;
    out.add(Segment(start: start, end: end, text: text));
  }
  return out..sort((a, b) => a.start.compareTo(b.start));
}

/// `hh:mm:ss.mmm` or `mm:ss.mmm` in seconds.
double? _seconds(String raw) {
  final parts = raw.trim().split(':');
  if (parts.length < 2 || parts.length > 3) return null;
  final nums =
      parts.map((p) => double.tryParse(p.replaceAll(',', '.'))).toList();
  if (nums.contains(null)) return null;
  var total = 0.0;
  for (final n in nums) {
    total = total * 60 + n!;
  }
  return total;
}
