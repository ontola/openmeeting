part of 'council.dart';

/// What was written on earlier versions of a document, placed on the version
/// that is there now.
class CarriedMarks {
  /// Strokes of others: their canvas, the page they go to and the strokes.
  final others = <(Annotations, int, List<CanvasStroke>)>[];

  /// My strokes that have a place: canvas, index there, new page and stroke.
  final mine = <(Annotations, int, int, CanvasStroke)>[];

  /// My strokes whose text is gone or changed, per version they are on.
  final lost = <String, int>{};

  /// The new place of the comments on an earlier version, by id.
  final spots = <String, PdfSpot>{};
}

/// The versions of a document's file. A canvas knows which file it was drawn
/// on; a comment belongs to the version that was there when it was placed.
extension DocVersions on Council {
  String? _previousFile(String? file) =>
      resource(file)?.getLink(OmProp.previousFile);

  /// The version of [doc] that was there at [at].
  String? _versionAt(Doc doc, DateTime at) {
    var file = doc.file;
    for (var i = 0; i < 100; i++) {
      final f = resource(file);
      final since = f == null ? null : FileInfo(f).time(OmProp.replacedAt);
      final before = _previousFile(file);
      if (since == null || before == null || !at.isBefore(since)) break;
      file = before;
    }
    return file;
  }

  /// The file [a] was drawn on. From before that was kept: by its date.
  String? versionOf(Doc doc, Annotations a) =>
      a.file ??
      _versionAt(
          doc,
          DateTime.fromMillisecondsSinceEpoch(
              int.tryParse('${a.r.get(CanvasNs.dateEdited) ?? ''}') ?? 0));

  /// Whether [remark] was placed on an earlier version of [doc].
  bool isOnOldVersion(Doc doc, Remark remark) =>
      remark.spot != null && versionOfRemark(doc, remark) != doc.file;

  String? versionOfRemark(Doc doc, Remark remark) => _versionAt(doc, remark.at);

  /// The annotations on [version] of [doc], by default the one there now.
  List<Annotations> annotationsOn(String doc, [String? version]) {
    final d = this.doc(doc);
    final all = annotations(doc);
    if (d == null) return all;
    return [
      for (final a in all)
        if (versionOf(d, a) == (version ?? d.file)) a
    ];
  }

  /// Whether anything was written on an earlier version of [doc].
  bool hasOldMarks(Doc doc) =>
      doc.file != null &&
      _previousFile(doc.file) != null &&
      (annotations(doc.subject).any(
              (a) => a.strokes.isNotEmpty && versionOf(doc, a) != doc.file) ||
          remarks(doc.subject).any((r) => isOnOldVersion(doc, r)));

  /// Finds the place on the version there now of all that was written on
  /// earlier ones. Null when a version has not arrived on this device yet.
  Future<CarriedMarks?> carriedMarks(Doc doc,
      {Future<List<PageText>> Function(Uint8List) read = readPageTexts}) async {
    final out = CarriedMarks();
    final file = doc.file;
    if (file == null || !hasOldMarks(doc)) return out;
    Future<List<PageText>?> pages(String file) async {
      final bytes = await fileBytes(file);
      if (bytes == null) return null;
      try {
        return await read(bytes);
      } catch (e) {
        // Not a PDF, or a broken one: nothing on it has a place.
        debugPrint('[council] no page texts of $file: $e');
        return const [];
      }
    }

    final now = await pages(file);
    if (now == null) return null;
    final maps = <String, VersionMap>{};
    Future<VersionMap?> mapOf(String? version) async {
      if (version == null) return VersionMap(const [], now);
      if (maps[version] case final m?) return m;
      final was = await pages(version);
      return was == null ? null : maps[version] = VersionMap(was, now);
    }

    for (final a in annotations(doc.subject)) {
      final version = versionOf(doc, a);
      if (version == file || a.strokes.isEmpty) continue;
      final map = await mapOf(version);
      if (map == null) return null;
      final mine = a.author == drives.me;
      final placed = <int, List<CanvasStroke>>{};
      for (final (i, s) in a.strokes.indexed) {
        final to = s.isNote
            ? map.pin(a.page, s.path.first)
            : map.ink(a.page, s.bounds);
        if (to == null) {
          if (mine && version != null) {
            out.lost[version] = (out.lost[version] ?? 0) + 1;
          }
          continue;
        }
        final moved = s.shifted(s.isNote ? to.$2 - s.path.first : to.$2);
        if (mine) {
          out.mine.add((a, i, to.$1, moved));
        } else {
          (placed[to.$1] ??= []).add(moved);
        }
      }
      for (final e in placed.entries) {
        out.others.add((a, e.key, e.value));
      }
    }
    for (final r in remarks(doc.subject)) {
      if (!isOnOldVersion(doc, r)) continue;
      final map = await mapOf(_versionAt(doc, r.at));
      if (map == null) return null;
      final spot = r.spot!;
      if (map.pin(spot.page, Offset(spot.x, spot.y)) case (final n, final p)?) {
        out.spots[r.id] = PdfSpot(n, p.dx, p.dy);
      }
    }
    return out;
  }

  /// Moves my strokes in [marks] to the version of [doc] there now. What may
  /// not be shared any more stays behind. Returns how many moved.
  Future<int> carryOver(Doc doc, CarriedMarks marks) async {
    final allowed = {Audience.prive, ...strokeAudiences(doc.subject)};
    final byPage = <(int, Audience), List<CanvasStroke>>{};
    final gone = <Annotations, List<int>>{};
    for (final (a, i, page, stroke) in marks.mine) {
      if (!allowed.contains(a.to)) continue;
      (byPage[(page, a.to)] ??= []).add(stroke);
      (gone[a] ??= []).add(i);
    }
    for (final MapEntry(key: (page, to), value: add) in byPage.entries) {
      await editStrokes(doc.subject, page, to: to, add: add);
    }
    // Only now, so nothing is lost when it stops halfway.
    for (final e in gone.entries) {
      await e.key.r.editList(CanvasNs.strokeData, delete: e.value..sort());
      _all[e.key.subject] = e.key.r;
    }
    _notify();
    return gone.values.fold<int>(0, (n, l) => n + l.length);
  }
}
