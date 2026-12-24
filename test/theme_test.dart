import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/ui/common.dart';
import 'package:openmeeting/ui/theme.dart';

/// Contrast between two opaque colours, as WCAG defines it.
double ratio(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
}

void main() {
  for (final (name, om) in [
    ('light', OmColors.light),
    ('dark', OmColors.dark),
  ]) {
    Color on(Color tint, double alpha, Color under) =>
        Color.alphaBlend(tint.withValues(alpha: alpha), under);

    // 1.4.3: 4.5:1, for each colour on each surface it is used on.
    test('$name: text reads on every surface', () {
      final pairs = <String, (Color, Color)>{
        for (final (what, ink) in [
          ('ink', om.ink),
          ('muted', om.muted),
          ('seal', om.seal),
          ('live', om.live),
          ('done', om.done),
          ('warn', om.warn),
        ]) ...{
          '$what on paper': (ink, om.paper),
          '$what on card': (ink, om.card),
          // A Tag: the colour on its own light tint.
          '$what tag on card': (ink, on(ink, 0.10, om.card)),
          '$what tag on paper': (ink, on(ink, 0.10, om.paper)),
        },
        'caucus': (om.caucusInk, om.caucus),
        'mine': (om.mineInk, om.mine),
        'on seal': (om.onSeal, om.seal),
        'on done': (om.onSeal, om.done),
        'on live': (om.onSeal, om.live),
        'on muted': (om.onSeal, om.muted),
        for (final t in Initials.tints)
          'initials $t': (Initials.initialsInk(t, om), on(t, 0.16, om.card)),
      };
      final low = {
        for (final MapEntry(:key, value: (a, b)) in pairs.entries)
          if (ratio(a, b) < 4.5) key: ratio(a, b).toStringAsFixed(2)
      };
      expect(low, isEmpty);
    });

    // 1.4.11: 3:1 for the outline of a field and the focus ring.
    test('$name: fields and focus can be made out', () {
      for (final under in [om.paper, om.card]) {
        expect(ratio(om.edge, under), greaterThanOrEqualTo(3));
        expect(ratio(om.seal, under), greaterThanOrEqualTo(3));
      }
    });
  }
}
