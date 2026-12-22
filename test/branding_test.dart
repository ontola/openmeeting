import 'dart:convert';

import 'package:atomic_sync/atomic_sync.dart';
import 'package:atomic_sync/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/council.dart';
import 'package:openmeeting/data/models.dart';
import 'package:openmeeting/data/seed.dart';
import 'package:openmeeting/ui/picture.dart';
import 'package:openmeeting/ui/theme.dart';

/// One pixel.
final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

/// The council's logo and colour, and the photos of its members.
void main() {
  late InMemoryBackend backend;
  late Store store;
  late CouncilDrives drives;
  late Council c;

  setUp(() async {
    backend = InMemoryBackend();
    store = Store(backend: backend);
    drives = await seedDemo(store, now: DateTime(2026, 10, 30, 15));
    c = Council(store, drives);
    await c.load();
  });

  tearDown(() {
    c.dispose();
    backend.dispose();
  });

  test('a colour is kept, and an unreadable one refused', () async {
    expect(c.brandColor, null);
    await c.setBrandColor(' 1f6fa8 ');
    expect(c.brandColor, 0x1F6FA8);
    await expectLater(c.setBrandColor('blauw'), throwsStateError);
    expect(c.brandColor, 0x1F6FA8);
    await c.setBrandColor('');
    expect(c.brandColor, null);
  });

  test('a logo and a photo can be set, replaced and taken away', () async {
    final m = c.members.first;
    await c.setPhoto(m.subject, PickedFile('ik.png', png));
    final first = c.photoOf(c.member(m.subject))!;
    expect(await c.fileBytes(first), png);

    await c.setPhoto(m.subject, PickedFile('nieuw.png', png));
    final second = c.photoOf(c.member(m.subject))!;
    expect(second, isNot(first));
    // The old one is gone, not just out of sight.
    expect(await store.getResourceOrNull(first), null);

    await c.setPhoto(m.subject, null);
    expect(c.photoOf(c.member(m.subject)), null);
    expect(await store.getResourceOrNull(second), null);

    await c.setLogo(PickedFile('logo.png', png));
    expect(c.logo, isNotNull);
    await expectLater(c.setLogo(PickedFile('logo.pdf', png)), throwsStateError);
    expect(c.logo, isNotNull);
    await c.setLogo(null);
    expect(c.logo, null);
  });

  test('any colour reads as well as the app\'s own', () {
    for (final b in Brightness.values) {
      final own = b == Brightness.dark ? OmColors.dark : OmColors.light;
      final behind = b == Brightness.dark ? own.card : own.paper;
      for (final brand in [
        0xFFFF00, 0xFFFFFF, 0x000000, 0x1F6FA8, 0x00FF00, 0x808080, 0x0000FF //
      ]) {
        final seal = omTheme(b, brand: brand).extension<OmColors>()!.seal;
        final why = '${showBrandColor(brand)} $b';
        expect(contrast(seal, behind), greaterThanOrEqualTo(4.5), reason: why);
        expect(contrast(own.onSeal, seal), greaterThanOrEqualTo(4.5),
            reason: why);
      }
    }
  });

  testWidgets('a large picture is made small, and no picture is refused',
      (t) async {
    await t.runAsync(() async {
      final small = await smallPicture(PickedFile('stip.png', png), 256);
      expect(small.name, 'stip.png');
      expect(small.isImage, true);
      await expectLater(
          smallPicture(PickedFile('x.png', utf8.encode('geen plaatje')), 256),
          throwsStateError);
    });
  });
}
