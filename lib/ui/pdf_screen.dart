import 'dart:async';

import 'package:atomic_sync/atomic_sync.dart' show PdfSpot;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsBinding;
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:perfect_freehand/perfect_freehand.dart';

import '../data/annotations.dart';
import '../data/council.dart';
import '../data/models.dart';
import 'app.dart';
import 'audience.dart';
import 'common.dart';
import 'remarks.dart';
import 'save_pdf.dart';
import 'theme.dart';

/// Where the PDF of [doc] is: the uploaded File, its original URL, or for a
/// demo document (one with pages but no file) a bundled example by kind.
/// Null when there is none, or the uploaded file is not a PDF.
PdfSource? pdfSourceOf(BuildContext context, Doc doc) {
  final file = doc.file;
  // A File that has not arrived yet is read as a PDF, as most are.
  if (file != null && context.council.fileOf(doc)?.isPdf != false) {
    return PdfSource.file(file);
  }
  if (doc.url.isNotEmpty) {
    final uri = Uri.tryParse(doc.url);
    if (uri != null && uri.hasScheme) return PdfSource.uri(uri);
  }
  if (file != null || doc.pages == 0 || !AppConfig.of(context).demo) {
    return null;
  }
  return PdfSource.asset(switch (doc.kind) {
    DocKind.voorstel ||
    DocKind.initiatiefvoorstel ||
    DocKind.besluitvormingsstuk =>
      'assets/stukken/raadsvoorstel.pdf',
    DocKind.motie || DocKind.amendement => 'assets/stukken/motie.pdf',
    _ => 'assets/stukken/bijlage.pdf',
  });
}

sealed class PdfSource {
  const PdfSource();

  /// The URL, for a [PdfSource.uri].
  Uri? get uri => null;

  /// The asset name, for a [PdfSource.asset].
  String? get asset => null;

  /// The Atomic File, for a [PdfSource.file].
  String? get file => null;

  const factory PdfSource.uri(Uri uri) = _UriSource;
  const factory PdfSource.asset(String name) = _AssetSource;

  /// An uploaded Atomic `File`: its bytes are read from the local store.
  const factory PdfSource.file(String file) = _FileSource;
}

class _FileSource extends PdfSource {
  const _FileSource(this.subject);
  final String subject;
  @override
  String get file => subject;
}

/// The bytes of an uploaded [file], built with [builder] once they are
/// on this device. While they are still on their way from another device it
/// shows [waiting] and looks again every few seconds.
class FileBytes extends StatefulWidget {
  const FileBytes(
      {super.key,
      required this.file,
      required this.builder,
      required this.waiting});
  final String file;
  final Widget Function(BuildContext context, Uint8List bytes) builder;
  final Widget waiting;

  @override
  State<FileBytes> createState() => _FileBytesState();
}

class _FileBytesState extends State<FileBytes> {
  Uint8List? _bytes;
  String? _loading;
  bool _disposed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading != widget.file) _load(widget.file);
  }

  @override
  void didUpdateWidget(FileBytes old) {
    super.didUpdateWidget(old);
    if (old.file != widget.file) {
      _bytes = null;
      _load(widget.file);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _load(String file) async {
    _loading = file;
    final council = context.council;
    while (!_disposed && _loading == file) {
      final bytes = await council.fileBytes(file);
      if (_disposed || _loading != file) return;
      if (bytes != null) {
        setState(() => _bytes = bytes);
        return;
      }
      await Future<void>.delayed(const Duration(seconds: 3));
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    return bytes == null ? widget.waiting : widget.builder(context, bytes);
  }
}

class _UriSource extends PdfSource {
  const _UriSource(this.uri);
  @override
  final Uri uri;
}

class _AssetSource extends PdfSource {
  const _AssetSource(this.name);
  final String name;
  @override
  String get asset => name;
}

enum InkTool { lezen, pen, markeer, notitie, gum }

/// A document's PDF, to read and to annotate: a pen, a marker, notes and an
/// eraser. Annotations are personal (my own drive) or shared with my caucus
/// (the caucus drive), stored as Atomic Canvas strokes per page.
///
/// With a stylus, the stylus draws and a finger scrolls; without one, a
/// finger draws while a tool is on.
///
/// With a [panel] (the document's votes and comments) it is the document's
/// own screen: the panel sits beside the PDF on a tablet in landscape, and
/// slides up from the bottom on a phone or in portrait.
class PdfScreen extends StatefulWidget {
  const PdfScreen(
      {super.key,
      required this.doc,
      required this.source,
      this.panel,
      this.panelBadge = false,
      this.focus,
      this.page = 1,
      this.version,
      this.actions = const []});

  /// An earlier file of the document, to read with what was written on it;
  /// null for the one there now.
  final String? version;

  /// The page it opens at.
  final int page;

  /// A comment marked when the screen opens, in the panel on a wide screen.
  final String? focus;
  final String doc;
  final PdfSource source;

  /// The document's details, scrolling with the given controller.
  final Widget Function(BuildContext context, ScrollController? scroll)? panel;

  /// Draws attention to the panel, for an open vote.
  final bool panelBadge;
  final List<Widget> actions;

  static Route<void> route(String doc, PdfSource source) =>
      MaterialPageRoute(builder: (_) => PdfScreen(doc: doc, source: source));

  static Route<void> versionRoute(String doc, String file) => MaterialPageRoute(
      builder: (_) =>
          PdfScreen(doc: doc, source: PdfSource.file(file), version: file));

  @override
  State<PdfScreen> createState() => _PdfScreenState();
}

class _PdfScreenState extends State<PdfScreen> {
  final _controller = PdfViewerController();
  InkTool _tool = InkTool.lezen;
  Audience _picked = Audience.prive;

  /// Who new annotations are for: as picked, while the document allows it.
  Audience get _to =>
      context.council.strokeAudiences(widget.doc).contains(_picked)
          ? _picked
          : Audience.prive;

  /// The layers I may have strokes in.
  Set<Audience> get _myLayers => {
        Audience.prive,
        ...context.council.strokeAudiences(widget.doc),
        for (final a in context.council.annotations(widget.doc))
          if (a.author == context.council.drives.me) a.to,
      };
  bool _showOthers = true;
  int _pen = 0;
  int _marker = 0;
  bool _stylusSeen = false;
  bool _panelOpen = true;

  /// The comment marked: its pin on the PDF and its bubble in the panel.
  late String? _focus = widget.focus;

  /// The stroke being drawn, in page points, and its page.
  final _active = ValueNotifier<(int, CanvasStroke)?>(null);

  /// Strokes erased while the eraser is down, applied when it lifts.
  final _erasing = ValueNotifier<Set<(int, Audience, int)>>({});

  /// My strokes as last written, per page and layer, so a new stroke shows
  /// at once, before its commit comes back.
  final _mine = <(int, Audience), List<CanvasStroke>>{};

  /// Undo and redo: the page, layer and canvas of each edit, in order. The
  /// edits themselves are undone by Atomic (the canvas' Loro history), so
  /// another device's strokes in between stay.
  final _undo = <(int, Audience, String)>[];
  final _redo = <(int, Audience, String)>[];

  /// Edits per layer still being saved; [_mine] shows them meanwhile.
  final _saving = <(int, Audience), int>{};

  static const _pens = [0xFF1F3A93, 0xFFC0392B, 0xFF1E7B4B, 0xFF222222];
  static const _markers = [0x66FFE600, 0x6650E3A0, 0x66FF7EB6, 0x6661C6FF];
  static const _penNames = ['Blauw', 'Rood', 'Groen', 'Zwart'];
  static const _markerNames = ['Geel', 'Groen', 'Roze', 'Lichtblauw'];

  @override
  void dispose() {
    _active.dispose();
    _erasing.dispose();
    super.dispose();
  }

  bool get _drawing => _tool != InkTool.lezen;

  /// What was written on earlier versions, with its place on this one, and
  /// what that was found for.
  CarriedMarks? _marks;
  Object? _marksFor;
  bool _carrying = false;

  /// The versions whose lost annotations were waved away, while the app runs.
  static final _seen = <String>{};

  void _findMarks(Council c, Doc? d) {
    if (d == null || widget.version != null) return;
    final key = !c.hasOldMarks(d)
        ? d.file
        : Object.hashAll([
            d.file,
            for (final a in c.annotations(d.subject))
              if (c.versionOf(d, a) != d.file) ...[a.subject, a.strokes.length],
            for (final r in c.remarks(d.subject))
              if (c.isOnOldVersion(d, r)) r.id,
          ]);
    if (key == _marksFor) return;
    _marksFor = key;
    unawaited(c.carriedMarks(d).then((marks) async {
      if (!mounted || _marksFor != key) return;
      if (marks != null) {
        setState(() => _marks = marks);
        return;
      }
      // A version is still on its way from another device.
      await Future<void>.delayed(const Duration(seconds: 5));
      if (mounted && _marksFor == key) setState(() => _marksFor = null);
    }));
  }

  /// Where [r] is on the version shown; null when it has no place there.
  PdfSpot? _spotOf(Remark r) {
    final c = context.council;
    final d = c.doc(widget.doc);
    if (r.spot == null || d == null) return r.spot;
    if (widget.version case final version?) {
      return c.versionOfRemark(d, r) == version ? r.spot : null;
    }
    return c.isOnOldVersion(d, r) ? _marks?.spots[r.id] : r.spot;
  }

  void _openVersion(String file) =>
      Navigator.of(context).push(PdfScreen.versionRoute(widget.doc, file));

  Future<void> _carryOver(Doc d, CarriedMarks marks) async {
    setState(() => _carrying = true);
    final c = context.council;
    final messenger = ScaffoldMessenger.of(context);
    await act(context, () async {
      final n = await c.carryOver(d, marks);
      messenger.showSnackBar(SnackBar(
          content: Text(n == 1
              ? '1 aantekening staat nu op deze versie.'
              : '$n aantekeningen staan nu op deze versie.')));
    });
    if (mounted) setState(() => _carrying = false);
  }

  /// Offers to bring my annotations along to a new version, and leads to the
  /// ones that have no place on it.
  Widget? _versionBar(BuildContext context, Doc? d) {
    final marks = _marks;
    if (d == null || marks == null || widget.version != null) return null;
    final c = context.council;
    final om = context.om;
    final allowed = {Audience.prive, ...c.strokeAudiences(d.subject)};
    final can = marks.mine.where((m) => allowed.contains(m.$1.to)).length;
    final lost = marks.lost.values.fold(0, (a, b) => a + b);
    final old = marks.lost.keys.firstOrNull;
    if (can == 0 && (old == null || _seen.contains(d.file))) return null;
    String count(int n) => n == 1 ? '1 aantekening' : '$n aantekeningen';
    return Material(
      color: om.card,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                liveRegion: true,
                child: Text([
                  if (can > 0)
                    'Dit is een nieuwe versie. ${count(can)} van jou '
                        '${can == 1 ? 'kan' : 'kunnen'} mee.',
                  if (lost > 0)
                    '${count(lost)} ${lost == 1 ? 'blijft' : 'blijven'} op de '
                        'vorige versie, omdat de tekst is veranderd.',
                ].join(' ')),
              ),
              if (can > 0)
                TextButton(
                    onPressed: _carrying ? null : () => _carryOver(d, marks),
                    child: const Text('Meenemen')),
              if (old != null)
                TextButton(
                    onPressed: () => _openVersion(old),
                    child: const Text('Vorige versie')),
              if (can == 0)
                TextButton(
                    onPressed: () => setState(() => _seen.add(d.file!)),
                    child: const Text('Sluiten')),
            ]),
      ),
    );
  }

  bool _othersAnnotated(BuildContext context) {
    final c = context.council;
    return (_marks?.others.isNotEmpty ?? false) ||
        c.annotationsOn(widget.doc).any(
            (a) => a.shared && a.author != c.drives.me && a.strokes.isNotEmpty);
  }

  List<CanvasStroke> _myStrokes(int page, Audience to) =>
      _mine[(page, to)] ??
      context.council.myAnnotations(widget.doc, page, to: to)?.strokes ??
      const [];

  /// Edits my strokes on [page]'s layer for [to] as one undo
  /// step: [replace] by index, then [delete] by index, then [add].
  Future<void> _edit(int page, Audience to,
      {Map<int, CanvasStroke> replace = const {},
      List<int> delete = const [],
      List<CanvasStroke> add = const []}) async {
    final key = (page, to);
    final next = [..._myStrokes(page, to)];
    replace.forEach((i, s) => next[i] = s);
    final gone = {...delete}.toList()..sort();
    for (final i in gone.reversed) {
      next.removeAt(i);
    }
    next.addAll(add);
    setState(() => _mine[key] = next);
    _saving[key] = (_saving[key] ?? 0) + 1;
    final council = context.council;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final canvas = await council.editStrokes(widget.doc, page,
          to: to, replace: replace, delete: gone, add: add);
      if (canvas != null) {
        _undo.add((page, to, canvas));
        _redo.clear();
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Opslaan lukte niet: $e')));
    } finally {
      _settle(key);
    }
  }

  /// Once a layer's edits are saved, show what the store has (with any
  /// strokes from my other device) instead of the local guess.
  void _settle((int, Audience) key) {
    final left = (_saving[key] ?? 1) - 1;
    if (left > 0) {
      _saving[key] = left;
      return;
    }
    _saving.remove(key);
    if (mounted) setState(() => _mine.remove(key));
  }

  bool get _busy => _saving.isNotEmpty;

  Future<void> _step({required bool undo}) async {
    final from = undo ? _undo : _redo;
    if (from.isEmpty || _busy) return;
    final (page, to, canvas) = from.removeLast();
    final key = (page, to);
    _saving[key] = 1;
    setState(() {});
    final council = context.council;
    try {
      final done = undo
          ? await council.undoStrokes(canvas)
          : await council.redoStrokes(canvas);
      if (done) (undo ? _redo : _undo).add((page, to, canvas));
    } finally {
      _settle(key);
    }
  }

  /// Moves the view by [delta] on the screen, as the viewer's own scrolling
  /// does.
  void _scrollBy(Offset delta) {
    if (!_controller.isReady) return;
    _controller.value = Matrix4.translationValues(delta.dx, delta.dy, 0)
      ..multiply(_controller.value);
  }

  void _zoom({required bool up}) {
    if (!_controller.isReady) return;
    unawaited(up ? _controller.zoomUp() : _controller.zoomDown());
  }

  // Pointer handling on a page, in page points.

  bool _accepts(PointerEvent e) {
    if (!_drawing) return false;
    if (e.kind == PointerDeviceKind.stylus ||
        e.kind == PointerDeviceKind.invertedStylus) {
      if (!_stylusSeen) setState(() => _stylusSeen = true);
      return true;
    }
    return !_stylusSeen;
  }

  void _down(int page, Offset at, PointerEvent e) {
    if (!_accepts(e)) return;
    if (e.kind == PointerDeviceKind.invertedStylus || _tool == InkTool.gum) {
      _erase(page, at);
      return;
    }
    switch (_tool) {
      case InkTool.pen || InkTool.markeer:
        final marker = _tool == InkTool.markeer;
        _active.value = (
          page,
          CanvasStroke(
              color: marker ? _markers[_marker] : _pens[_pen],
              width: marker ? 14 : 2.2,
              path: [at]),
        );
      case InkTool.notitie:
        _addNote(page, at);
      case InkTool.lezen || InkTool.gum:
    }
  }

  void _move(int page, Offset at, PointerEvent e) {
    if (_erasing.value.isNotEmpty || (_tool == InkTool.gum && _accepts(e))) {
      _erase(page, at);
      return;
    }
    final a = _active.value;
    if (a == null || a.$1 != page) return;
    final last = a.$2.path.last;
    if ((at - last).distance < 0.6) return;
    _active.value = (
      page,
      CanvasStroke(
          color: a.$2.color, width: a.$2.width, path: [...a.$2.path, at]),
    );
  }

  void _up() {
    final a = _active.value;
    if (a != null) {
      _active.value = null;
      final (page, stroke) = a;
      final path = stroke.path.length == 1
          ? [stroke.path.first, stroke.path.first + const Offset(0.1, 0.1)]
          : stroke.path;
      _edit(page, _to, add: [
        CanvasStroke(color: stroke.color, width: stroke.width, path: path),
      ]);
    }
    final erased = _erasing.value;
    if (erased.isNotEmpty) {
      _erasing.value = {};
      final byLayer = <(int, Audience), Set<int>>{};
      for (final (page, to, i) in erased) {
        (byLayer[(page, to)] ??= {}).add(i);
      }
      for (final MapEntry(key: (page, to), value: gone) in byLayer.entries) {
        _edit(page, to, delete: gone.toList());
      }
    }
  }

  /// Marks my strokes under [at] on [page] (every layer) as erased.
  void _erase(int page, Offset at) {
    final hit = {..._erasing.value};
    for (final to in _myLayers) {
      for (final (i, s) in _myStrokes(page, to).indexed) {
        if (s.hits(at, 3)) hit.add((page, to, i));
      }
    }
    if (hit.length != _erasing.value.length) _erasing.value = hit;
  }

  /// A note is a comment placed at [at] on [page]: in the comments like any
  /// other, privé or for the caucus as the toolbar says.
  Future<void> _addNote(int page, Offset at) async {
    final c = context.council;
    final picked = await showDialog<(String, Audience)>(
      context: context,
      builder: (_) =>
          _PlaceRemarkDialog(options: c.audiencesFor(widget.doc), initial: _to),
    );
    if (picked == null || !mounted) return;
    final (text, to) = picked;
    await act(
        context,
        () => c.postRemark(widget.doc, text,
            to: to, spot: PdfSpot(page, at.dx, at.dy)));
  }

  /// A comment on the page in view without pointing at a spot, for who works
  /// with a keyboard or a screen reader (WCAG 2.1.1): at the top left.
  Future<void> _addNoteOnPage() async {
    if (!_controller.isReady) return;
    await _addNote(_controller.pageNumber ?? 1, const Offset(40, 60));
  }

  /// The comment of a pin on the PDF: beside it on a wide screen, else in
  /// the comments sheet, marked.
  void _openRemark(Remark r) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    if (wide && widget.panel != null) {
      setState(() {
        _panelOpen = true;
        _focus = r.id;
      });
      return;
    }
    setState(() => _focus = r.id);
    final d = context.council.doc(widget.doc);
    showRemarks(context,
        about: widget.doc,
        title: d?.name ?? 'Stuk',
        focus: r.id,
        onSpot: _goToSpot);
  }

  /// Shows the spot of a comment placed on the PDF, its pin marked.
  void _goToSpot(Remark r) {
    final spot = _spotOf(r);
    if (spot == null && r.spot != null) {
      final d = context.council.doc(widget.doc);
      final file = d == null ? null : context.council.versionOfRemark(d, r);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: const Text('Deze plek staat alleen in een andere versie.'),
          action: file == null || widget.version != null
              ? null
              : SnackBarAction(
                  label: 'Vorige versie',
                  onPressed: () => _openVersion(file))));
    }
    if (spot == null || !_controller.isReady) return;
    setState(() => _focus = r.id);
    final c = _controller;
    final n = spot.page.clamp(1, c.pageCount);
    // The spot is in page points from the top left; PDF rects count from
    // the bottom. Centre the pin in the view, at the current zoom.
    final h = c.document.pages[n - 1].height;
    final y = (h - spot.y).clamp(1.0, h - 1);
    final x = spot.x.clamp(1.0, c.document.pages[n - 1].width - 1);
    final at = c.calcRectForRectInsidePage(
        pageNumber: n, rect: PdfRect(x - 1, y + 1, x + 1, y - 1));
    c.goTo(c.calcMatrixFor(at.center),
        duration: const Duration(milliseconds: 300));
  }

  Future<void> _openNote(int page, Audience to, int index, CanvasStroke note,
      {required bool mine, required String author}) async {
    if (!mine) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Notitie van $author'),
          content: Text(note.text ?? ''),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Sluiten')),
          ],
        ),
      );
      return;
    }
    final text = await _noteDialog(context,
        title: 'Notitie (${context.council.audienceInline(to)})',
        initial: note.text,
        canDelete: true);
    if (text == null) return;
    if (index >= _myStrokes(page, to).length) return;
    if (text.isEmpty) {
      _edit(page, to, delete: [index]);
    } else {
      _edit(page, to, replace: {
        index: CanvasStroke.note(note.path.first, text, color: note.color)
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final d = c.doc(widget.doc);
    _findMarks(c, d);
    final old = widget.version != null;
    final params = PdfViewerParams(
      backgroundColor: om.line,
      // The last page too opens at its top, where the reading starts.
      pageAnchorEnd: PdfPageAnchor.top,
      // Flat pages on the grey: no drop shadow.
      pageDropShadow: null,
      // Flinging keeps its momentum, as in any list on the platform.
      scrollPhysics: PdfViewerParams.getScrollPhysics(context),
      panEnabled: !_drawing || _stylusSeen,
      textSelectionParams: PdfTextSelectionParams(enabled: !_drawing),
      // While scrolling: a page thumb to drag through the document, gone a
      // second after the scrolling stops.
      viewerOverlayBuilder: (context, size, _) =>
          [Positioned.fill(child: _PageScroller(controller: _controller))],
      pageOverlaysBuilder: (context, rect, page) => [
        _PageInk(
          key: ValueKey('ink-${page.pageNumber}'),
          state: this,
          page: page.pageNumber,
          scale: rect.width / page.width,
        ),
      ],
    );
    final viewer = switch (widget.source) {
      _UriSource(:final uri) => PdfViewer.uri(uri,
          initialPageNumber: widget.page,
          controller: _controller,
          params: params),
      _AssetSource(:final name) => PdfViewer.asset(name,
          initialPageNumber: widget.page,
          controller: _controller,
          params: params),
      _FileSource(:final subject) => FileBytes(
          file: subject,
          waiting: const Center(
              child:
                  Text('Het bestand komt nog binnen van je andere apparaat…')),
          builder: (context, bytes) => PdfViewer.data(bytes,
              sourceName: subject,
              initialPageNumber: widget.page,
              controller: _controller,
              params: params),
        ),
    };
    final panel = widget.panel;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final pages = Stack(children: [
      Positioned.fill(child: viewer),
      if (!old)
        Positioned(
          left: 8,
          right: 8,
          // Above the system's navigation bar or gesture area.
          bottom: 12 + MediaQuery.viewPaddingOf(context).bottom,
          child: Center(child: _toolbar(context)),
        ),
    ]);
    // Always a column, so the PDF keeps its place when the bar goes.
    final reader = Column(children: [
      SizedBox(
          width: double.infinity,
          child: _versionBar(context, d) ?? const SizedBox.shrink()),
      Expanded(child: pages),
    ]);
    return Scaffold(
      appBar: AppBar(
        title: Text('${old ? 'Vorige versie: ' : ''}${d?.name ?? 'Stuk'}',
            maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          // Beside the PDF the panel holds the comments too.
          if (d != null && !old && !(panel != null && wide && _panelOpen))
            RemarksButton(about: d.subject, title: d.name, onSpot: _goToSpot),
          if (!old && canSavePdf(c, widget.doc))
            IconButton(
              tooltip: 'Opslaan als PDF',
              icon: const Icon(Icons.download_outlined),
              onPressed: () => showSavePdf(context, widget.doc, () {
                if (!_controller.isReady) {
                  throw StateError('het stuk is nog niet geladen');
                }
                return _controller.document.encodePdf(removeSecurity: true);
              }, carried: _marks),
            ),
          if (panel != null)
            IconButton(
              tooltip: 'Over dit stuk en de stemming',
              isSelected: wide && _panelOpen,
              icon: Badge(
                  isLabelVisible: widget.panelBadge,
                  backgroundColor: om.live,
                  smallSize: 8,
                  child: const Icon(Icons.info_outline)),
              onPressed: () => wide
                  ? setState(() => _panelOpen = !_panelOpen)
                  : _showPanel(context, panel),
            ),
          ...widget.actions,
        ],
      ),
      body: panel != null && wide && _panelOpen
          ? Row(children: [
              Expanded(child: reader),
              VerticalDivider(width: 1, color: om.line),
              SizedBox(
                  width: 400,
                  child: Material(
                      color: om.paper,
                      child: _SidePanel(
                          details: panel(context, null),
                          about: d?.subject,
                          focus: _focus,
                          onSpot: _goToSpot))),
            ])
          : reader,
    );
  }

  void _showPanel(BuildContext context,
      Widget Function(BuildContext, ScrollController?) panel) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        minChildSize: 0.3,
        maxChildSize: 0.95,
        builder: (context, scroll) => panel(context, scroll),
      ),
    );
  }

  Widget _toolbar(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final narrow = MediaQuery.sizeOf(context).width < 520;
    Widget tool(InkTool t, IconData icon, String label) {
      final on = _tool == t;
      return IconButton(
        tooltip: label,
        isSelected: on,
        style: IconButton.styleFrom(
          backgroundColor: on ? om.seal.withValues(alpha: 0.14) : null,
          foregroundColor: on ? om.seal : null,
        ),
        icon: Icon(icon),
        onPressed: () => setState(() => _tool = t),
      );
    }

    Widget swatch(int color, String name, bool on, VoidCallback tap) =>
        Semantics(
          button: true,
          inMutuallyExclusiveGroup: true,
          selected: on,
          label: name,
          child: Tooltip(
            message: name,
            excludeFromSemantics: true,
            child: InkWell(
              onTap: tap,
              customBorder: const CircleBorder(),
              child: SizedBox.square(
                dimension: 48,
                child: Center(
                  child: Container(
                    width: on ? 34 : 26,
                    height: on ? 34 : 26,
                    decoration: BoxDecoration(
                      color: Color(color | 0xFF000000)
                          .withValues(alpha: (color >>> 24) == 0xFF ? 1 : 0.75),
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: on ? om.ink : om.edge, width: on ? 3 : 1),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

    final colours = _tool == InkTool.pen || _tool == InkTool.markeer;
    final bar = Material(
      elevation: 6,
      color: om.card,
      borderRadius: BorderRadius.circular(28),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            tool(InkTool.lezen, Icons.pan_tool_outlined, 'Lezen en scrollen'),
            tool(InkTool.pen, Icons.edit_outlined, 'Pen'),
            tool(InkTool.markeer, Icons.border_color_outlined, 'Markeerstift'),
            tool(InkTool.notitie, Icons.add_comment_outlined,
                'Reactie op een plek'),
            tool(InkTool.gum, Icons.auto_fix_normal_outlined, 'Gum'),
            SizedBox(height: 24, child: VerticalDivider(color: om.line)),
            IconButton(
              tooltip: 'Ongedaan maken',
              icon: const Icon(Icons.undo),
              onPressed:
                  _undo.isEmpty || _busy ? null : () => _step(undo: true),
            ),
            IconButton(
              tooltip: 'Opnieuw',
              icon: const Icon(Icons.redo),
              onPressed:
                  _redo.isEmpty || _busy ? null : () => _step(undo: false),
            ),
            const SizedBox(width: 8),
            // Where new annotations go: one icon, the choices in a menu.
            PopupMenuButton<Audience?>(
              tooltip: _to == Audience.prive
                  ? 'Annoteren voor jezelf (privé)'
                  : 'Annoteren voor ${_to == Audience.fractie ? 'de fractie' : c.audienceLabel(_to)}',
              initialValue: _to,
              onSelected: (to) {
                if (to != null) setState(() => _picked = to);
              },
              itemBuilder: (context) => [
                for (final to in [
                  Audience.prive,
                  for (final to in c.strokeAudiences(widget.doc))
                    if (to != Audience.prive) to
                ])
                  CheckedPopupMenuItem(
                    value: to,
                    child: ListTile(
                      leading: Icon(channelIcon(to.channel)),
                      title: Text(c.audienceLabel(to)),
                      subtitle: Text(audienceHint(c, to)),
                    ),
                  ),
                if (c.canShareWithPeople(widget.doc))
                  PopupMenuItem(
                    onTap: () async {
                      final to = await pickPeople(this.context, widget.doc);
                      if (to != null && mounted) setState(() => _picked = to);
                    },
                    child: const ListTile(
                      leading: Icon(Icons.add),
                      title: Text('Personen kiezen'),
                    ),
                  ),
              ],
              child: Semantics(
                button: true,
                child: SizedBox.square(
                  dimension: 48,
                  child: Icon(channelIcon(_to.channel), color: om.seal),
                ),
              ),
            ),
            // Without them zooming takes two fingers (WCAG 2.5.1).
            IconButton(
              tooltip: 'Uitzoomen',
              icon: const Icon(Icons.zoom_out),
              onPressed: () => _zoom(up: false),
            ),
            IconButton(
              tooltip: 'Inzoomen',
              icon: const Icon(Icons.zoom_in),
              onPressed: () => _zoom(up: true),
            ),
            // Only when others annotated this document.
            if (_othersAnnotated(context)) ...[
              const SizedBox(width: 4),
              FilterChip(
                tooltip: _showOthers
                    ? 'Annotaties van anderen verbergen'
                    : 'Annotaties van anderen tonen',
                avatar: Icon(
                    _showOthers
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 16),
                label: Text(narrow ? 'Anderen' : 'Anderen tonen'),
                selected: _showOthers,
                showCheckmark: false,
                onSelected: (on) => setState(() => _showOthers = on),
              ),
            ],
          ]),
        ),
      ),
    );
    return Column(mainAxisSize: MainAxisSize.min, children: [
      // The colours sit above the tools, so the tools never move.
      Visibility(
        visible: colours || _tool == InkTool.notitie,
        maintainSize: true,
        maintainAnimation: true,
        maintainState: true,
        child: Material(
          elevation: 4,
          color: om.card,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: _tool == InkTool.notitie
                ? TextButton.icon(
                    onPressed: _addNoteOnPage,
                    icon: const Icon(Icons.vertical_align_top),
                    label: const Text('Tik op een plek, of kies deze pagina'),
                  )
                : Row(mainAxisSize: MainAxisSize.min, children: [
                    for (final (i, col)
                        in (_tool == InkTool.markeer ? _markers : _pens)
                            .indexed)
                      swatch(
                          col,
                          (_tool == InkTool.markeer
                              ? _markerNames
                              : _penNames)[i],
                          i == (_tool == InkTool.markeer ? _marker : _pen),
                          () => setState(() {
                                if (_tool == InkTool.markeer) {
                                  _marker = i;
                                } else {
                                  _pen = i;
                                }
                              })),
                  ]),
          ),
        ),
      ),
      const SizedBox(height: 8),
      bar,
    ]);
  }
}

/// What is drawn on one page: my strokes and, when shown, my caucus'.
/// A thumb on the right edge showing "12 / 48", to drag through the
/// document or tap to pick a page. It shows while the document moves and
/// fades out a second after it stops.
class _PageScroller extends StatefulWidget {
  const _PageScroller({required this.controller});
  final PdfViewerController controller;

  @override
  State<_PageScroller> createState() => _PageScrollerState();
}

class _PageScrollerState extends State<_PageScroller> {
  bool _shown = false;
  bool _held = false;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_moved);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_moved);
    _hide?.cancel();
    super.dispose();
  }

  void _moved() {
    if (!mounted) return;
    setState(() => _shown = true);
    _scheduleHide();
  }

  /// With a screen reader or while it has focus the button stays: neither
  /// scrolls the document to bring it back.
  bool get _stays => _focused || SemanticsBinding.instance.semanticsEnabled;
  bool _focused = false;

  void _scheduleHide() {
    _hide?.cancel();
    if (_held) return;
    _hide = Timer(const Duration(seconds: 1), () {
      if (mounted) setState(() => _shown = false);
    });
  }

  Future<void> _pick(BuildContext context) async {
    final c = widget.controller;
    if (!c.isReady) return;
    final field = TextEditingController(text: '${c.pageNumber ?? 1}');
    _held = true;
    _hide?.cancel();
    final page = await showDialog<int>(
      context: context,
      builder: (context) {
        void done() => Navigator.pop(context, int.tryParse(field.text.trim()));
        return AlertDialog(
          title: const Text('Naar pagina'),
          content: TextField(
            controller: field,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
                labelText: 'Pagina', suffixText: 'van ${c.pageCount}'),
            onSubmitted: (_) => done(),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Annuleren')),
            FilledButton(onPressed: done, child: const Text('Ga')),
          ],
        );
      },
    );
    // Not disposed here: the dialog still builds the field while it closes,
    // and a disposed controller there crashes. It holds no listeners.
    _held = false;
    if (page != null && c.isReady) {
      await c.goToPage(pageNumber: page.clamp(1, c.pageCount));
    }
    _scheduleHide();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final shown = _shown || _stays;
    return IgnorePointer(
      ignoring: !shown,
      child: AnimatedOpacity(
        opacity: shown ? 1 : 0,
        duration: const Duration(milliseconds: 250),
        child: Stack(children: [
          if (c.isReady)
            PdfViewerScrollThumb(
              controller: c,
              orientation: ScrollbarOrientation.right,
              thumbSize: Size(76 * context.textScale, 36 * context.textScale),
              margin: 6,
              thumbBuilder: (context, size, page, controller) => Semantics(
                button: true,
                label: 'Pagina ${page ?? 1} van ${controller.pageCount}, '
                    'kies een pagina',
                excludeSemantics: true,
                onTap: () => _pick(context),
                child: Material(
                  color: const Color(0xDD202020),
                  borderRadius: BorderRadius.circular(18),
                  elevation: 3,
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _pick(context),
                    onFocusChange: (on) => setState(() => _focused = on),
                    child: Center(
                      child: FittedBox(
                        child: Text('${page ?? 1} / ${controller.pageCount}',
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                                fontFeatures: [FontFeature.tabularFigures()])),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

/// The panel beside the PDF on a wide screen: the document's details on
/// top, its comments below, so the space beside the PDF is put to use.
class _SidePanel extends StatelessWidget {
  const _SidePanel(
      {required this.details, required this.about, this.focus, this.onSpot});
  final Widget details;
  final String? about;
  final String? focus;
  final void Function(Remark remark)? onSpot;

  @override
  Widget build(BuildContext context) {
    final about = this.about;
    if (about == null) return details;
    final om = context.om;
    final n = context.council.remarks(about).length;
    return LayoutBuilder(
      builder: (context, box) =>
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ConstrainedBox(
            constraints: BoxConstraints(maxHeight: box.maxHeight * 0.45),
            child: details),
        Divider(height: 1, color: om.line),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Row(children: [
            Heading(Text('Reacties',
                style: Theme.of(context).textTheme.titleMedium)),
            const SizedBox(width: 8),
            if (n > 0) RemarkCount(n),
          ]),
        ),
        Expanded(
            child: RemarksThread(
                about: about, scroll: true, focus: focus, onSpot: onSpot)),
      ]),
    );
  }
}

class _Layer {
  const _Layer(this.strokes,
      {required this.to, required this.mine, required this.author});
  final List<CanvasStroke> strokes;
  final Audience to;
  final bool mine;
  final String author;
}

class _PageInk extends StatelessWidget {
  const _PageInk(
      {super.key,
      required this.state,
      required this.page,
      required this.scale});
  final _PdfScreenState state;
  final int page;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final version = state.widget.version;
    _Layer read(Annotations a, List<CanvasStroke> strokes) => _Layer(strokes,
        to: a.to, mine: false, author: c.member(a.author)?.name ?? 'een ander');
    final layers = <_Layer>[
      if (version != null)
        for (final a in c.annotationsOn(state.widget.doc, version))
          if (a.page == page) read(a, a.strokes),
      if (version == null)
        for (final to in state._myLayers)
          _Layer(state._myStrokes(page, to),
              to: to, mine: true, author: c.me.name),
      if (version == null && state._showOthers) ...[
        for (final a in c.annotationsOn(state.widget.doc))
          if (a.shared && a.page == page && a.author != c.drives.me)
            read(a, a.strokes),
        for (final (a, n, strokes) in state._marks?.others ??
            const <(Annotations, int, List<CanvasStroke>)>[])
          if (n == page) read(a, strokes),
      ],
    ];
    Offset toPage(Offset local) => local / scale;
    return Positioned.fill(
      child: Listener(
        behavior: state._drawing
            ? HitTestBehavior.opaque
            : HitTestBehavior.translucent,
        onPointerDown: (e) => state._down(page, toPage(e.localPosition), e),
        onPointerMove: (e) => state._move(page, toPage(e.localPosition), e),
        onPointerUp: (_) => state._up(),
        onPointerCancel: (_) => state._up(),
        // While drawing this layer takes the pointer from the viewer under
        // it, so the mouse wheel and the trackpad scroll from here.
        onPointerSignal: (e) {
          if (!state._drawing || e is! PointerScrollEvent) return;
          GestureBinding.instance.pointerSignalResolver
              .register(e, (_) => state._scrollBy(-e.scrollDelta));
        },
        onPointerPanZoomUpdate: (e) {
          if (state._drawing) state._scrollBy(e.localPanDelta);
        },
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _InkPainter(
                  layers: layers,
                  page: page,
                  scale: scale,
                  active: state._active,
                  erasing: state._erasing,
                ),
              ),
            ),
          ),
          // Comments placed on this page; replies show in their thread.
          for (final r in c.remarks(state.widget.doc))
            if (state._spotOf(r) case final spot? when spot.page == page)
              if (r.replyTo == null)
                Positioned(
                  left: spot.x * scale - 14,
                  top: spot.y * scale - 28,
                  child: _RemarkPin(
                    remark: r,
                    replies: c
                        .remarks(state.widget.doc)
                        .where((x) => x.replyTo == r.id)
                        .length,
                    marked: state._focus == r.id,
                    onTap: () => state._openRemark(r),
                    onFocus: () => state._goToSpot(r),
                  ),
                ),
          // Notes from before they were comments (a caucus member's, until
          // their app moves them).
          for (final l in layers)
            for (final (i, s) in l.strokes.indexed)
              if (s.isNote)
                Positioned(
                  left: s.path.first.dx * scale - 14,
                  top: s.path.first.dy * scale - 14,
                  child: _NoteMark(
                    note: s,
                    to: l.to,
                    mine: l.mine,
                    author: l.author,
                    onTap: () => state._openNote(page, l.to, i, s,
                        mine: l.mine, author: l.author),
                  ),
                ),
        ]),
      ),
    );
  }
}

/// The text of a comment placed on the PDF and who reads it: the channels
/// of the document, starting from the toolbar's choice.
class _PlaceRemarkDialog extends StatefulWidget {
  const _PlaceRemarkDialog({required this.options, required this.initial});
  final List<Audience> options;
  final Audience initial;

  @override
  State<_PlaceRemarkDialog> createState() => _PlaceRemarkDialogState();
}

class _PlaceRemarkDialogState extends State<_PlaceRemarkDialog> {
  final _text = TextEditingController();
  late Audience _to = widget.initial;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _place() {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    Navigator.pop(context, (text, _to));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    return AlertDialog(
      title: const Text('Reactie op deze plek'),
      content: SizedBox(
        width: 420,
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final to in widget.options)
                  ChoiceChip(
                    avatar: Icon(channelIcon(to.channel),
                        size: 16, color: channelInk(context, to.channel)),
                    label: Text(c.audienceLabel(to)),
                    selected: to == _to,
                    onSelected: (_) => setState(() => _to = to),
                  ),
              ]),
              const SizedBox(height: 6),
              Text(audienceHint(c, _to),
                  style: TextStyle(fontSize: 12, color: context.om.muted)),
              const SizedBox(height: 12),
              Named('Reactie',
                  child: TextField(
                    controller: _text,
                    autofocus: true,
                    minLines: 3,
                    maxLines: 8,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                        hintText: 'Reactie, @ om iemand te noemen',
                        border: OutlineInputBorder()),
                  )),
            ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuleren')),
        FilledButton(onPressed: _place, child: const Text('Plaatsen')),
      ],
    );
  }
}

/// Something to tap on a page of the PDF. The viewer handles the tap itself
/// and keeps pointers from [child], and with that also screen readers and the
/// keyboard: here they get a button with a name.
class PinButton extends StatelessWidget {
  const PinButton(
      {super.key,
      required this.label,
      required this.onTap,
      this.onFocus,
      required this.child});
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onFocus;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: Focus(
          onFocusChange: (on) {
            if (on) onFocus?.call();
          },
          onKeyEvent: (_, e) {
            if (e is! KeyDownEvent ||
                (e.logicalKey != LogicalKeyboardKey.enter &&
                    e.logicalKey != LogicalKeyboardKey.space)) {
              return KeyEventResult.ignored;
            }
            onTap();
            return KeyEventResult.handled;
          },
          child: PdfOverlayInteractionRegion(
            onTap: (_) {
              onTap();
              return true;
            },
            child: child,
          ),
        ),
      );
}

/// A comment placed on the PDF: a pin in its channel's colour, pointing at
/// the spot, with the number of comments in its thread.
class _RemarkPin extends StatelessWidget {
  const _RemarkPin(
      {required this.remark,
      required this.replies,
      required this.marked,
      required this.onTap,
      required this.onFocus});
  final Remark remark;
  final int replies;
  final bool marked;
  final VoidCallback onTap;

  /// The keyboard landed here: bring it into view, clear of the toolbar.
  final VoidCallback onFocus;

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    final ink = channelInk(context, remark.channel);
    final who = remark.mine ? 'Jij' : remark.member?.name ?? 'Onbekend';
    final pin = Tooltip(
      message:
          '$who (${context.council.audienceInline(remark.to)}): ${remark.plain}',
      child: Container(
        height: 28,
        constraints: const BoxConstraints(minWidth: 28),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: om.card,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(14),
            topRight: Radius.circular(14),
            bottomRight: Radius.circular(14),
          ),
          border: Border.all(
              color: marked ? om.seal : ink, width: marked ? 3 : 1.5),
          boxShadow: const [
            BoxShadow(
                color: Colors.black26, blurRadius: 3, offset: Offset(1, 1))
          ],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.chat_bubble, size: 14, color: ink),
          if (replies > 0) ...[
            const SizedBox(width: 3),
            Text('${replies + 1}',
                style: TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w700, color: ink)),
          ],
        ]),
      ),
    );
    return PinButton(
      label: 'Reactie van ${remark.mine ? 'jou' : who}, '
          '${context.council.audienceInline(remark.to)}: ${remark.plain}'
          '${replies > 0 ? ', $replies ${replies == 1 ? 'antwoord' : 'antwoorden'}' : ''}',
      onTap: onTap,
      onFocus: onFocus,
      child: pin,
    );
  }
}

class _NoteMark extends StatelessWidget {
  const _NoteMark(
      {required this.note,
      required this.to,
      required this.mine,
      required this.author,
      required this.onTap});
  final CanvasStroke note;
  final Audience to;
  final bool mine;
  final String author;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final mark = Tooltip(
      message:
          '${mine ? 'Ik' : author}${' (${context.council.audienceInline(to)})'}: '
          '${note.text}',
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: Color(note.color),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
              color: to == Audience.prive
                  ? Colors.black26
                  : channelInk(context, to.channel),
              width: to == Audience.prive ? 1 : 2),
          boxShadow: const [
            BoxShadow(
                color: Colors.black26, blurRadius: 3, offset: Offset(1, 1))
          ],
        ),
        child: Icon(to == Audience.prive ? Icons.sticky_note_2 : Icons.groups,
            size: 16, color: Colors.black87),
      ),
    );
    return PinButton(
      label: 'Notitie van ${mine ? 'jou' : author}: ${note.text}',
      onTap: onTap,
      child: mark,
    );
  }
}

class _InkPainter extends CustomPainter {
  _InkPainter({
    required this.layers,
    required this.page,
    required this.scale,
    required this.active,
    required this.erasing,
  }) : super(repaint: Listenable.merge([active, erasing]));

  final List<_Layer> layers;
  final int page;
  final double scale;
  final ValueNotifier<(int, CanvasStroke)?> active;
  final ValueNotifier<Set<(int, Audience, int)>> erasing;

  @override
  void paint(Canvas canvas, Size size) {
    final gone = erasing.value;
    final all = <CanvasStroke>[
      for (final l in layers)
        for (final (i, s) in l.strokes.indexed)
          if (!s.isNote && !(l.mine && gone.contains((page, l.to, i)))) s,
      if (active.value case (final p, final s) when p == page) s,
    ];
    // Markers first, so pen lines stay on top of them.
    for (final s in all.where((s) => s.isMarker)) {
      _marker(canvas, s);
    }
    for (final s in all.where((s) => !s.isMarker)) {
      _pen(canvas, s);
    }
  }

  void _marker(Canvas canvas, CanvasStroke s) {
    final paint = Paint()
      ..color = Color(s.color)
      ..style = PaintingStyle.stroke
      ..strokeWidth = s.width * scale
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..blendMode = BlendMode.multiply;
    final path = Path()
      ..moveTo(s.path.first.dx * scale, s.path.first.dy * scale);
    for (final p in s.path.skip(1)) {
      path.lineTo(p.dx * scale, p.dy * scale);
    }
    canvas.drawPath(path, paint);
  }

  void _pen(Canvas canvas, CanvasStroke s) {
    final outline = getStroke(
      [for (final p in s.path) PointVector(p.dx * scale, p.dy * scale)],
      options: StrokeOptions(
        size: s.width * scale * 1.6,
        thinning: 0.5,
        smoothing: 0.5,
        streamline: 0.5,
        simulatePressure: true,
        isComplete: true,
      ),
    );
    if (outline.isEmpty) return;
    final path = Path()..moveTo(outline.first.dx, outline.first.dy);
    for (final p in outline.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    path.close();
    canvas.drawPath(path, Paint()..color = Color(s.color));
  }

  @override
  bool shouldRepaint(_InkPainter old) =>
      !listEquals(old.layers, layers) || old.scale != scale;
}

Future<String?> _noteDialog(BuildContext context,
    {required String title,
    String? initial,
    bool canDelete = false,
    String hint = 'Wat wil je onthouden?',
    String action = 'Bewaren'}) {
  final text = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 420,
        child: Named('Notitie',
            child: TextField(
              controller: text,
              autofocus: true,
              minLines: 3,
              maxLines: 8,
              decoration: InputDecoration(
                  hintText: hint, border: const OutlineInputBorder()),
            )),
      ),
      actions: [
        if (canDelete)
          TextButton(
              onPressed: () => Navigator.pop(context, ''),
              child: const Text('Verwijderen')),
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuleren')),
        FilledButton(
            onPressed: () => Navigator.pop(context, text.text),
            child: Text(action)),
      ],
    ),
  );
}
