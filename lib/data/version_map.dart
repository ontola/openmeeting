import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:pdfrx/pdfrx.dart';

/// The text of one page and where each character is, in page points from the
/// top left, as annotations are stored.
class PageText {
  PageText(String text, List<Rect> boxes) {
    final out = StringBuffer();
    for (var i = 0; i < math.min(text.length, boxes.length); i++) {
      // Without white space and hyphens: a new version breaks its lines
      // elsewhere.
      if (_skip.hasMatch(text[i])) continue;
      out.write(text[i]);
      this.boxes.add(boxes[i]);
    }
    this.text = '$out';
  }

  static final _skip = RegExp('[\\s\u00AD\u0000\u0002\uFFFE\uFFFF-]');
  late final String text;
  final boxes = <Rect>[];
}

/// The text of every page of the PDF [bytes].
Future<List<PageText>> readPageTexts(Uint8List bytes) async {
  await pdfrxFlutterInitialize();
  final doc = await PdfDocument.openData(bytes, sourceName: 'versie');
  try {
    return [
      for (final page in doc.pages)
        if (await page.loadText() case final t?)
          PageText(
              t.fullText, [for (final r in t.charRects) r.toRect(page: page)])
        else
          PageText('', const []),
    ];
  } finally {
    await doc.dispose();
  }
}

/// Where something written on one version of a PDF belongs on another: with
/// the same words. Never a guess: null when those words are gone, changed, or
/// broken over lines in another way.
class VersionMap {
  VersionMap(this.from, this.to);
  final List<PageText> from, to;

  /// Where the ink over [area] on [page] goes: its new page, and how far it
  /// moves.
  (int, Offset)? ink(int page, Rect area) {
    final range = _under(page, area);
    if (range == null) return null;
    final (lo, hi) = range;
    final was = _bounds(from[page - 1], lo, hi);
    (int, Offset)? at(int lo, int hi) {
      final hit = _find(page, lo, hi);
      if (hit == null) return null;
      final (n, start) = hit;
      final old = _bounds(from[page - 1], lo, hi);
      final now = _bounds(to[n - 1], start, start + hi - lo);
      // The same words on the same lines, or the ink would cover others.
      if ((now.width - old.width).abs() > 3 + old.width * 0.03 ||
          (now.height - old.height).abs() > 3 + old.height * 0.03) {
        return null;
      }
      return (n, now.topLeft - old.topLeft);
    }

    final whole = at(lo, hi);
    if (whole != null || hi - lo < 60) return whole;
    // Around a paragraph with a word changed: its begin and end moved alike.
    final head = at(lo, lo + 25), tail = at(hi - 25, hi);
    if (head == null || tail == null || head.$1 != tail.$1) return null;
    if ((head.$2 - tail.$2).distance > 3) return null;
    return was.height > 0 ? head : null;
  }

  /// Where a comment placed at [spot] on [page] goes.
  (int, Offset)? pin(int page, Offset spot) {
    final range = _under(page, Rect.fromCircle(center: spot, radius: 1));
    if (range == null) return null;
    final hit = _find(page, range.$1, range.$2);
    if (hit == null) return null;
    final (n, start) = hit;
    final by =
        to[n - 1].boxes[start].topLeft - from[page - 1].boxes[range.$1].topLeft;
    return (n, spot + by);
  }

  /// The characters under [area], or the one beside it: a line in the margin
  /// belongs to the text next to it. From the first up to the last.
  (int, int)? _under(int page, Rect area) {
    if (page < 1 || page > from.length) return null;
    final boxes = from[page - 1].boxes;
    if (boxes.isEmpty) return null;
    final wide = area.inflate(2);
    int? lo, hi;
    for (final (i, b) in boxes.indexed) {
      if (!wide.contains(b.center)) continue;
      lo ??= i;
      hi = i + 1;
    }
    if (lo != null) return (lo, hi!);
    var best = double.infinity;
    for (final (i, b) in boxes.indexed) {
      final dy = (b.center.dy - area.center.dy).abs();
      final dx =
          math.max(0, math.max(b.left - area.right, area.left - b.right));
      // On the same line counts for more than close by.
      final d = dy * 4 + dx;
      if (dy < 40 && dx < 250 && d < best) {
        best = d;
        lo = i;
      }
    }
    return lo == null ? null : (lo, lo + 1);
  }

  /// The place in the new version of characters [lo] to [hi] of [page]: with
  /// as much of the text around them as is still there.
  (int, int)? _find(int page, int lo, int hi) {
    final text = from[page - 1].text;
    for (final around in const [40, 20, 10, 0]) {
      final a = math.max(0, lo - around);
      final b = math.min(text.length, hi + around);
      if (b - a < 12) continue;
      final hits = _all(text.substring(a, b));
      if (hits.isEmpty) continue;
      if (hits.length == 1) {
        return (hits.single.$1, hits.single.$2 + lo - a);
      }
      // The same words in more places, such as a heading on every page: only
      // when one of them did not move.
      final still = hits.where((h) =>
          h.$1 == page &&
          (to[page - 1].boxes[h.$2 + lo - a].topLeft -
                      from[page - 1].boxes[lo].topLeft)
                  .distance <
              3);
      return still.length == 1
          ? (still.single.$1, still.single.$2 + lo - a)
          : null;
    }
    return null;
  }

  List<(int, int)> _all(String words) => [
        for (final (n, p) in to.indexed)
          for (var i = p.text.indexOf(words);
              i >= 0;
              i = p.text.indexOf(words, i + 1))
            (n + 1, i),
      ];

  static Rect _bounds(PageText page, int lo, int hi) =>
      page.boxes.sublist(lo, hi).reduce((a, b) => a.expandToInclude(b));
}
