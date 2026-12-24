import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:openmeeting/data/ocr.dart';

/// Reads Dutch words from a picture with what this device has for that:
///
///     flutter test integration_test/ocr_test.dart -d macos
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('reads the words in a picture', (tester) async {
    expect(await canRecognizeText(), isTrue);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..drawColor(Colors.white, BlendMode.src);
    (TextPainter(
      textDirection: TextDirection.ltr,
      text: const TextSpan(
          text: 'Raadsvoorstel riolering\nDe gemeenteraad stelt het budget '
              'vast.',
          style: TextStyle(color: Colors.black, fontSize: 48)),
    )..layout(maxWidth: 1500))
        .paint(canvas, const Offset(80, 80));
    final image = await recorder.endRecording().toImage(1654, 800);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);

    final text = await recognizeText(png!.buffer.asUint8List());
    debugPrint('read: $text');
    expect(text!.toLowerCase(),
        allOf(contains('raadsvoorstel'), contains('gemeenteraad')));
  });
}
