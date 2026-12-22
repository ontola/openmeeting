import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/council.dart';
import '../data/models.dart';
import 'app.dart' show OmMark;
import 'common.dart';
import 'manage.dart' show pickFile;
import 'pdf_screen.dart' show FileBytes;
import 'theme.dart';

/// The picture in the File [file]; [waiting] while it is not on this device.
class Picture extends StatelessWidget {
  const Picture(this.file,
      {super.key, required this.waiting, this.fit = BoxFit.cover});
  final String file;
  final Widget waiting;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final known = context.council.pictures;
    Widget show(Uint8List bytes) => Image.memory(bytes,
        fit: fit,
        gaplessPlayback: true,
        excludeFromSemantics: true,
        errorBuilder: (c, e, s) => waiting);
    if (known[file] case final bytes?) return show(bytes);
    return FileBytes(
        file: file,
        waiting: waiting,
        builder: (context, bytes) => show(known[file] = bytes));
  }
}

/// The council's logo, or the app's mark when it has none.
class CouncilMark extends StatelessWidget {
  const CouncilMark({super.key, this.size = 36});
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final logo = c.logo;
    if (logo == null) return OmMark(size: size);
    // A logo is drawn for white paper, also in the dark theme.
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      image: true,
      label: 'Logo van ${c.councilName}',
      child: Container(
        constraints: BoxConstraints(maxHeight: size, maxWidth: size * 2.2),
        padding: dark ? const EdgeInsets.all(4) : null,
        decoration: dark
            ? BoxDecoration(
                color: Colors.white, borderRadius: BorderRadius.circular(6))
            : null,
        child: Picture(logo,
            fit: BoxFit.contain, waiting: SizedBox.square(dimension: size)),
      ),
    );
  }
}

/// [file] at most [size] pixels wide and high: everyone's device keeps a copy.
Future<PickedFile> smallPicture(PickedFile file, int size) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(file.bytes);
    final codec =
        await ui.instantiateImageCodecWithSize(buffer, getTargetSize: (w, h) {
      final scale = math.min(1, size / math.max(w, h));
      return ui.TargetImageSize(
          width: math.max(1, (w * scale).round()),
          height: math.max(1, (h * scale).round()));
    });
    final image = (await codec.getNextFrame()).image;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    codec.dispose();
    return PickedFile('${file.title}.png', png!.buffer.asUint8List());
  } catch (_) {
    throw StateError('Deze afbeelding kan niet worden gelezen. '
        'Kies een PNG of JPEG.');
  }
}

/// Chooses a picture, made small, or takes it away. Nothing is saved yet.
class PictureField extends StatelessWidget {
  const PictureField({
    super.key,
    required this.label,
    required this.preview,
    required this.has,
    required this.size,
    required this.onChanged,
  });

  /// "Foto" or "Logo".
  final String label;
  final Widget preview;
  final bool has;
  final int size;
  final void Function(PickedFile? file) onChanged;

  Future<void> _pick(BuildContext context) => act(context, () async {
        final picked = await pickFile();
        if (picked == null) return;
        final (file, problem) = picked;
        if (file == null) throw StateError(problem!);
        onChanged(await smallPicture(file, size));
      });

  @override
  Widget build(BuildContext context) => Row(children: [
        preview,
        const SizedBox(width: 14),
        Expanded(
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.image_outlined, size: 18),
              label: Text(has ? '$label wijzigen' : '$label kiezen'),
              onPressed: () => _pick(context),
            ),
            if (has)
              TextButton(
                onPressed: () => onChanged(null),
                style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    foregroundColor: context.om.ink),
                child: Text('$label weghalen'),
              ),
          ]),
        ),
      ]);
}
