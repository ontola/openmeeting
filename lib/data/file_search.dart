part of 'council.dart';

/// Where a search found something in the text of a file.
class FileMatch {
  const FileMatch(this.page, this.before, this.found, this.after);

  /// The page it is on, or null when the file does not tell its pages.
  final int? page;
  final String before, found, after;
}

/// The text of a file, ready to search: one space between words.
class _FileText {
  _FileText(this.raw) {
    final text = _squash(raw);
    lower = text.toLowerCase();
    // A few letters change length in lower case; then show that text.
    shown = lower.length == text.length ? text : lower;
  }
  final String raw;
  late final String lower, shown;

  static String _squash(String s) => s
      .replaceAll(RegExp(r'[^\S\f]*\f[^\S\f]*'), '\f')
      .replaceAll(RegExp(r'[^\S\f]+'), ' ');
}

/// The text in uploaded files: read once, when a file is added, and kept on
/// its `File`. That moves with the document to another drive, so the text is
/// always exactly as readable as the file.
extension FileSearch on Council {
  _FileText? _textOf(Doc doc) {
    // An imported document has no file here, and keeps the text itself.
    final from = doc.file ?? doc.subject;
    final raw = resource(from)?.getString(AtomicNs.textContent);
    if (raw == null || raw.trim().isEmpty) return null;
    final known = _texts[from];
    if (known != null && known.raw == raw) return known;
    return _texts[from] = _FileText(raw);
  }

  /// The first place in the file of [doc] with a word of [query] that is not
  /// in its name; null when the file has none.
  FileMatch? fileMatch(Doc doc, String query) {
    final t = _textOf(doc);
    if (t == null) return null;
    final name = doc.name.toLowerCase();
    for (final term in SearchQuery.parse(query).anyOf.expand((g) => g)) {
      if (name.contains(term)) continue;
      final at = t.lower.indexOf(term);
      if (at < 0) continue;
      final end = at + term.length;
      final from = t.lower.lastIndexOf('\f', at) + 1;
      final next = t.lower.indexOf('\f', end);
      final to = next < 0 ? t.shown.length : next;
      // Whole words around it.
      var a = math.max(from, at - 60), b = math.min(to, end + 80);
      if (a > from) {
        a = t.shown.indexOf(' ', a) + 1;
        if (a == 0 || a > at) a = at;
      }
      if (b < to) b = math.max(end, t.shown.lastIndexOf(' ', b));
      final paged = t.lower.contains('\f');
      return FileMatch(
          paged ? '\f'.allMatches(t.lower.substring(0, at)).length + 1 : null,
          '${a > from ? '… ' : ''}${t.shown.substring(a, at)}',
          t.shown.substring(at, end),
          '${t.shown.substring(end, b)}${b < to ? ' …' : ''}');
    }
    return null;
  }

  /// Reads and keeps the text of [subject], uploaded as [file]. In the
  /// background: a file that cannot be read is only not searched in.
  Future<void> _readText(String subject, PickedFile file) async {
    final read = readText;
    if (read == null) return;
    try {
      final text = await read(file);
      if (text == null || _disposed) return;
      // As it is now: the document may have moved meanwhile.
      final f = _all[subject] ?? await store.getResourceOrNull(subject);
      if (f == null) return;
      f.set(AtomicNs.textContent, text);
      await _save(f);
    } catch (e) {
      debugPrint('[council] no text from ${file.name}: $e');
    }
  }

  static bool _canBeScan(FileInfo f) =>
      f.isImage || f.mimetype == 'application/pdf';

  /// Whether the source of the imported [doc] was not asked for its text yet.
  bool lacksText(Doc doc) =>
      doc.file == null &&
      Ori.idOf(doc).startsWith('document:') &&
      doc.r.getString(AtomicNs.textContent) == null;

  /// Keeps [markdown], the text the source has of the imported [doc]: all of
  /// it to search in, the start to read. Empty when the source has none, so
  /// it is not asked again. Nobody did this, so it is not in the log.
  Future<void> setImportedText(String doc, String markdown) async {
    final r = _all[doc];
    if (r == null) return;
    final d = Doc(r);
    r.set(AtomicNs.textContent, plainMarkdown(markdown));
    // What earlier versions wrote for "none".
    final none = d.description == 'Geen tekst beschikbaar.';
    if (markdown.isEmpty) {
      if (none) r.remove(Props.description);
    } else if (none || d.description.isEmpty) {
      r.set(
          Props.description,
          markdown.length <= 4000
              ? markdown
              : '${markdown.substring(0, 4000).trimRight()}…');
    }
    await r.save();
    _notify();
  }

  /// Gets the text of every imported document that has none yet, the newest
  /// meetings first, so all of them can be searched before anyone opened
  /// them. [load] takes the id at the source. Stops when the source does not
  /// answer, such as offline; the next start goes on.
  Future<void> loadImportedText(Future<String> Function(String oriId) load,
      {Duration pause = const Duration(milliseconds: 200)}) async {
    final todo = [
      for (final d in _of(OmClass.document).map(Doc.new))
        if (lacksText(d)) (d, meetingOfDoc(d)?.startsAt ?? DateTime(2000))
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    // The same document can be on more than one agenda.
    final known = <String, String>{};
    var failed = 0;
    try {
      for (final (i, (d, _)) in todo.indexed) {
        if (_disposed) return;
        textsToLoad = todo.length - i;
        final now = doc(d.subject);
        if (now == null || !lacksText(now)) continue;
        final id = Ori.idOf(now);
        try {
          if (!known.containsKey(id)) {
            known[id] = await load(id);
            await Future<void>.delayed(pause);
          }
          if (_disposed) return;
          await setImportedText(d.subject, known[id]!);
          failed = 0;
        } catch (e) {
          debugPrint('[council] no text of $id: $e');
          if (++failed == 3) return;
        }
      }
    } finally {
      textsToLoad = 0;
      _notify();
    }
  }

  /// Reads the documents' files that were added before their text was kept,
  /// or by an app that does not, and the scans added on a device that cannot
  /// read those. Only the clerk may write to them.
  Future<void> readMissingText() async {
    if (readText == null) return;
    final scans = await readsScans?.call() ?? false;
    for (final d in [..._of(OmClass.document).map(Doc.new)]) {
      if (_disposed) return;
      final f = fileOf(d);
      if (f == null) continue;
      final known = f.r.getString(AtomicNs.textContent);
      if (known != null && (known.isNotEmpty || !scans || !_canBeScan(f))) {
        continue;
      }
      try {
        // Null while it is still on its way from another device.
        final bytes = await fileBytes(f.subject);
        if (bytes == null) continue;
        await _readText(
            f.subject, PickedFile(f.filename, bytes, mimetype: f.mimetype));
      } catch (e) {
        debugPrint('[council] no bytes of ${f.filename}: $e');
      }
    }
  }
}
