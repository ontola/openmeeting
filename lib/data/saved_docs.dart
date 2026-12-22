part of 'council.dart';

/// Documents kept at hand: my own on my notes drive, those of my fractie on
/// its drive. Only the links, so what someone may no longer read just drops
/// out of the list.
extension SavedDocs on Council {
  String? _savedOn(Channel by) => switch (by) {
        Channel.prive => _notes,
        Channel.fractie => drives.caucus,
        _ => null,
      };

  /// The documents saved for [by] (me or my fractie), the latest first.
  List<Doc> savedDocs(Channel by) => [
        for (final s in (_all[_savedOn(by)]?.getLinks(OmProp.savedDocs) ??
                const <String>[])
            .reversed)
          if (doc(s) case final d?) d
      ];

  bool isSaved(String doc, Channel by) =>
      _all[_savedOn(by)]?.getLinks(OmProp.savedDocs).contains(doc) ?? false;

  /// Whether [doc] can be saved for my fractie: everyone in it may read it.
  bool canSaveForFractie(String doc) =>
      me.party.isNotEmpty && channelsFor(doc).contains(Channel.fractie);

  Future<void> setSaved(String doc, Channel by, bool on) async {
    if (by == Channel.fractie && on && !canSaveForFractie(doc)) {
      throw StateError('Niet iedereen in de fractie mag dit stuk lezen');
    }
    final drive = by == Channel.prive ? await _notesDrive() : _savedOn(by)!;
    final r = await store.getResource(drive);
    final now = r.getLinks(OmProp.savedDocs).toSet();
    on ? now.add(doc) : now.remove(doc);
    now.isEmpty
        ? r.remove(OmProp.savedDocs)
        : r.set(OmProp.savedDocs, [for (final s in now) LinkValue(s)]);
    await _save(r);
  }
}

/// What the clerk sets for the whole council, kept on its drive.
extension CouncilSettings on Council {
  Resource? get _settings => _all[drives.council];

  String get councilName => _settings?.getString(Props.name) ?? '';

  /// The clerk's own words to who opens the app; empty for none.
  String get welcomeText => _settings?.getString(OmProp.welcomeText) ?? '';

  /// Where members learn for their work; empty for none.
  String get learningUrl => _settings?.getString(OmProp.learningUrl) ?? '';

  /// Whether the clerk took away saving documents as a file.
  bool get downloadsOff => _settings?.getString(OmProp.downloads) == 'uit';

  bool get mayDownload => !downloadsOff || myAccess == MemberAccess.griffie;

  Future<void> saveSettings(
      {required String welcomeText,
      required String learningUrl,
      required bool downloadsOff}) async {
    final link = learningUrl.trim();
    if (link.isNotEmpty && !isWebLink(link)) {
      throw StateError('Een link begint met https://');
    }
    final r = await store.getResource(drives.council);
    void put(String prop, String text) =>
        text.isEmpty ? r.remove(prop) : r.set(prop, text);
    put(OmProp.welcomeText, welcomeText.trim());
    put(OmProp.learningUrl, link);
    put(OmProp.downloads, downloadsOff ? 'uit' : '');
    await _save(r);
  }
}

/// Whether [link] is an ordinary web address.
bool isWebLink(String link) {
  final u = Uri.tryParse(link);
  return u != null && u.isScheme('https') && u.host.contains('.');
}
