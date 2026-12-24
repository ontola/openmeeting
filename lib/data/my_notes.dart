part of 'council.dart';

/// What I wrote on one document, agenda item or meeting.
class MyNotes {
  const MyNotes(this.about, this.strokes, this.remarks, this.pages, this.at);
  final Resource about;

  /// Pen and marker strokes, and comments.
  final int strokes;
  final int remarks;

  /// The pages they are on, in order.
  final List<int> pages;
  final DateTime at;
}

extension MyNotesList on Council {
  /// Everything I annotated or commented on and can still read, the latest
  /// first.
  List<MyNotes> get myNotes {
    final strokes = <String, int>{};
    final remarks = <String, int>{};
    final pages = <String, Set<int>>{};
    final last = <String, DateTime>{};
    void touch(String about, DateTime at, int? page) {
      if (page != null) (pages[about] ??= {}).add(page);
      if (last[about]?.isBefore(at) ?? true) last[about] = at;
    }

    for (final r in _of(CanvasNs.canvas)) {
      final about = r.getLink(OmProp.about);
      if (about == null || r.getLink(OmProp.author) != drives.me) continue;
      final a = Annotations(r, to: _audienceOf(r.getLink(Props.parent) ?? ''));
      final n = a.strokes.length;
      if (n == 0) continue;
      strokes[about] = (strokes[about] ?? 0) + n;
      final edited = int.tryParse('${r.get(CanvasNs.dateEdited) ?? ''}') ?? 0;
      touch(about, DateTime.fromMillisecondsSinceEpoch(edited), a.page);
    }
    for (final r in _remarks) {
      if (!r.mine) continue;
      final about = current(r.about);
      remarks[about] = (remarks[about] ?? 0) + 1;
      touch(about, r.at, r.spot?.page);
    }
    return [
      for (final e in last.entries)
        if (resource(e.key) case final r?)
          MyNotes(r, strokes[e.key] ?? 0, remarks[e.key] ?? 0,
              (pages[e.key] ?? {}).toList()..sort(), e.value),
    ]..sort((a, b) => b.at.compareTo(a.at));
  }
}
