import 'dart:ui';

/// One element of an annotation canvas, in the JSON shape of Atomic Canvas
/// (`browser/lib/src/canvas-strokes.ts`): a pen or marker stroke, or a note
/// (`kind: 'text'`, anchored at its single path point).
///
/// Coordinates are PDF points of the page (72 per inch, origin top left), so
/// they do not depend on the zoom or the screen.
class CanvasStroke {
  const CanvasStroke({
    required this.color,
    required this.width,
    required this.path,
    this.text,
    this.size,
  });

  /// A note: [text] at [at].
  factory CanvasStroke.note(Offset at, String text, {int color = noteColor}) =>
      CanvasStroke(
          color: color, width: hairline, path: [at], text: text, size: 11);

  /// ARGB, as Atomic Canvas and Flutter's `Color.value`.
  final int color;
  final double width;
  final List<Offset> path;

  /// For a note: its text; null for a stroke.
  final String? text;
  final double? size;

  bool get isNote => text != null;

  /// A marker stroke: see-through, drawn under the text.
  bool get isMarker => !isNote && (color >>> 24) < 0xFF;

  /// The page area it covers, without its width.
  Rect get bounds => path
      .skip(1)
      .fold(path.first & Size.zero, (r, p) => r.expandToInclude(p & Size.zero));

  CanvasStroke shifted(Offset by) => CanvasStroke(
      color: color,
      width: width,
      path: [for (final p in path) p + by],
      text: text,
      size: size);

  static const hairline = 0.01;
  static const noteColor = 0xFFF2C94C;

  Map<String, Object?> toJson() => {
        'color': color,
        'width': width,
        'path': [
          for (final p in path) [_round(p.dx), _round(p.dy)]
        ],
        if (isNote) ...{'kind': 'text', 'text': text, 'size': size ?? 11},
      };

  static double _round(double v) => (v * 10).roundToDouble() / 10;

  /// Null for anything Atomic Canvas would not draw either.
  static CanvasStroke? fromJson(Object? json) {
    if (json is! Map) return null;
    final color = json['color'];
    final width = json['width'];
    final path = json['path'];
    if (color is! num || width is! num || path is! List) return null;
    final points = [
      for (final p in path)
        if (p is List && p.length >= 2 && p[0] is num && p[1] is num)
          Offset((p[0] as num).toDouble(), (p[1] as num).toDouble())
    ];
    if (points.isEmpty) return null;
    final note = json['kind'] == 'text' && json['text'] is String;
    return CanvasStroke(
      color: color.toInt(),
      width: width.toDouble(),
      path: points,
      text: note ? json['text'] as String : null,
      size: note ? (json['size'] as num?)?.toDouble() ?? 11 : null,
    );
  }

  static List<CanvasStroke> listFromJson(Object? json) => [
        if (json is List)
          for (final e in json)
            if (fromJson(e) case final s?) s
      ];

  /// Whether [p] is within [radius] of this stroke (for the eraser).
  bool hits(Offset p, double radius) {
    final r = radius + width / 2;
    if (isNote) return (path.first - p).distance <= radius + 12;
    if (path.length == 1) return (path.first - p).distance <= r;
    for (var i = 1; i < path.length; i++) {
      if (_toSegment(p, path[i - 1], path[i]) <= r) return true;
    }
    return false;
  }

  static double _toSegment(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
    if (len2 == 0) return (p - a).distance;
    var t = ((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2;
    t = t.clamp(0.0, 1.0);
    return (p - (a + ab * t)).distance;
  }
}
