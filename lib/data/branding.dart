part of 'council.dart';

/// How the council looks: its logo and main colour, and the photos of its
/// members. The pictures are Atomic Files under the drive or the card, so
/// whoever reads the council reads them.
extension Branding on Council {
  /// The File with the council's logo.
  String? get logo => _settings?.getLink(OmProp.logo);

  /// The council's own colour, as RRGGBB; null for the app's.
  int? get brandColor =>
      parseBrandColor(_settings?.getString(OmProp.brandColor) ?? '');

  /// The File with the photo of [member].
  String? photoOf(Member? member) => member?.link(OmProp.photo);

  Future<void> setBrandColor(String text) async {
    final color = parseBrandColor(text);
    if (text.trim().isNotEmpty && color == null) {
      throw StateError('Een kleur schrijf je als #1F6FA8');
    }
    final r = await store.getResource(drives.council);
    color == null
        ? r.remove(OmProp.brandColor)
        : r.set(OmProp.brandColor, showBrandColor(color));
    await _save(r);
  }

  /// Sets the logo, or takes it away.
  Future<void> setLogo(PickedFile? file) =>
      _setPicture(drives.council, OmProp.logo, file);

  /// Sets the photo of [member], or takes it away.
  Future<void> setPhoto(String member, PickedFile? file) =>
      _setPicture(member, OmProp.photo, file);

  Future<void> _setPicture(String on, String prop, PickedFile? file) async {
    if (file != null && !file.isImage) {
      throw StateError('Kies een afbeelding, zoals PNG of JPEG');
    }
    final r = await store.getResource(on);
    final before = r.getLink(prop);
    if (file == null) {
      if (before == null) return;
      r.remove(prop);
    } else {
      final files = store.files ??
          (throw StateError('Deze opslag kan geen bestanden bewaren'));
      r.set(
          prop,
          LinkValue(await files.uploadFile(
              on, file.name, file.mimetype, file.bytes)));
    }
    await _save(r);
    // A photo that was taken away is gone, not just out of sight.
    if (before != null) {
      pictures.remove(before);
      _all.remove(before);
      await (await store.getResourceOrNull(before))?.destroy();
    }
  }
}

/// [text] such as "#1F6FA8" as RRGGBB, or null when it is not a colour.
int? parseBrandColor(String text) {
  final hex = text.trim().replaceFirst('#', '');
  return RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex)
      ? int.parse(hex, radix: 16)
      : null;
}

String showBrandColor(int color) =>
    '#${color.toRadixString(16).padLeft(6, '0').toUpperCase()}';
