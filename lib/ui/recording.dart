import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../data/council.dart';
import '../data/models.dart';
import '../data/webvtt.dart';
import 'agenda_item_screen.dart';
import 'app.dart' show immersive;
import 'common.dart';
import 'follow_ups.dart' show ExportButton;
import 'role.dart';
import 'theme.dart';

/// `1:02:03` or `12:04`.
String fmtSeconds(double seconds) {
  final s = seconds.floor();
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '$m:${two(sec)}';
}

/// `1 uur 2 minuten 3 seconden`, for a screen reader.
String spokenSeconds(double seconds) {
  final s = seconds.floor();
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  return [
    if (h > 0) '$h uur',
    if (m > 0) '$m ${m == 1 ? 'minuut' : 'minuten'}',
    if (sec > 0 || s == 0) '$sec ${sec == 1 ? 'seconde' : 'seconden'}',
  ].join(' ');
}

/// The meeting's recording as a card: open it, from the start.
class RecordingCard extends StatelessWidget {
  const RecordingCard({super.key, required this.recording});
  final Recording recording;

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    final r = recording;
    final parts = [
      r.isAudio ? 'Audio' : 'Video',
      if (r.duration > Duration.zero) fmtSeconds(r.duration.inSeconds * 1.0),
      if (r.chapters.isNotEmpty) '${r.chapters.length} hoofdstukken',
      if (r.segments.isNotEmpty) 'ondertiteld',
    ];
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: r.isLive ? const Color(0xFFB3261E) : om.seal,
          foregroundColor: Colors.white,
          child: Icon(r.isAudio
              ? Icons.headphones
              : r.isLive
                  ? Icons.live_tv
                  : Icons.play_arrow),
        ),
        title: Text(r.isLive ? 'Live kijken' : 'Opname bekijken',
            style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(r.isLive
            ? 'De uitzending loopt. Je kunt ook terugspoelen naar het begin.'
            : parts.join(' · ')),
        trailing: const Icon(Icons.chevron_right),
        onTap: () =>
            Navigator.of(context).push(RecordingScreen.route(r.subject)),
      ),
    );
  }
}

/// A button to watch where [item] is discussed, when a recording has a
/// chapter for it.
class WatchItemButton extends StatelessWidget {
  const WatchItemButton({super.key, required this.item});
  final AgendaItem item;

  @override
  Widget build(BuildContext context) {
    final found = context.council.recordingOf(item);
    if (found == null) return const SizedBox.shrink();
    final (rec, ch) = found;
    return Align(
      alignment: Alignment.centerLeft,
      child: FilledButton.tonalIcon(
        icon: Icon(rec.isAudio ? Icons.headphones : Icons.play_circle_outline),
        label: Text(
            '${rec.isAudio ? 'Luister' : 'Bekijk'} dit agendapunt · ${fmtSeconds(ch.start)}'),
        onPressed: () => Navigator.of(context)
            .push(RecordingScreen.route(rec.subject, at: ch.start)),
      ),
    );
  }
}

/// A transcript hit in search: the time, the meeting and what was said.
class SpokenTile extends StatelessWidget {
  const SpokenTile(
      {super.key,
      required this.recording,
      required this.segment,
      this.query = ''});
  final Recording recording;
  final Segment segment;
  final String query;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final m = c.meeting(recording.parent);
    final chapter = recording.chapterAt(segment.start);
    return ListTile(
      leading: SizedBox(
          width: 40,
          child: Icon(Icons.record_voice_over_outlined, color: om.muted)),
      title: Text(segment.text,
          maxLines: context.lines(3), overflow: TextOverflow.ellipsis),
      subtitle: Text(
          [
            fmtSeconds(segment.start),
            if (m != null) '${m.name} ${fmtShortDay(m.startsAt)}',
            if (chapter != null) chapter.title,
          ].join(' · '),
          maxLines: context.lines(1),
          overflow: TextOverflow.ellipsis),
      onTap: () => Navigator.of(context).push(RecordingScreen.route(
          recording.subject,
          at: segment.start,
          search: query)),
    );
  }
}

/// A speaker or an agenda item found in a recording; it opens there.
class MomentTile extends StatelessWidget {
  const MomentTile({super.key, required this.moment});
  final Moment moment;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final rec = moment.recording;
    final m = c.meeting(rec.parent);
    final speaker = moment.speaker;
    final party = c.member(speaker?.member)?.party ?? '';
    return ListTile(
      leading: SizedBox(
          width: 40,
          child: Icon(
              speaker != null
                  ? Icons.person_outline
                  : Icons.play_circle_outline,
              color: context.om.muted)),
      title: Text(speaker == null
          ? moment.chapter?.title ?? ''
          : party.isEmpty
              ? speaker.name
              : '${speaker.name} ($party)'),
      subtitle: Text([
        fmtSeconds(moment.start),
        if (m != null) '${m.name} ${fmtShortDay(m.startsAt)}',
        if (speaker != null && moment.chapter != null) moment.chapter!.title,
      ].join(' · ')),
      onTap: () => Navigator.of(context)
          .push(RecordingScreen.route(rec.subject, at: moment.start)),
    );
  }
}

/// Watch or listen to a recording, as openbesluitvorming.nl shows it: the
/// player with subtitles from the transcript, the agenda as chapters (where
/// we are now, tap to jump, open the item) and the transcript to read and
/// search. The media stay at the supplier; nothing is downloaded.
class RecordingScreen extends StatefulWidget {
  const RecordingScreen(
      {super.key, required this.recording, this.at = 0, this.search = ''});
  final String recording;
  final double at;
  final String search;

  /// Fetches a subtitles file; tests replace it.
  static Future<String?> Function(Uri url) fetchText = _get;

  static Future<String?> _get(Uri url) async {
    final response = await http.get(url);
    // Not there yet: the box writes it some time after the meeting.
    return response.statusCode == 200 ? response.body : null;
  }

  static Route<void> route(String recording,
          {double at = 0, String search = ''}) =>
      MaterialPageRoute(
          builder: (_) =>
              RecordingScreen(recording: recording, at: at, search: search));

  @override
  State<RecordingScreen> createState() => _RecordingScreenState();
}

enum _Pane { agenda, speakers, transcript }

class _RecordingScreenState extends State<RecordingScreen> {
  VideoPlayerController? _video;
  Object? _error;
  bool _captions = true;
  bool _audioOnly = false;
  double _position = 0;
  _Pane _pane = _Pane.agenda;
  bool _full = false;

  /// The person picked in the speakers pane: only their turns are listed.
  String? _person;
  late final _search = TextEditingController(text: widget.search);

  @override
  void initState() {
    super.initState();
    _position = widget.at;
    if (widget.search.isNotEmpty) _pane = _Pane.transcript;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_video == null && _error == null) unawaited(_open());
  }

  /// The URL to play: the HLS stream in the app (Android, iOS, macOS),
  /// the plain file in a browser.
  Uri? _source(Recording r) {
    // In a browser only Safari plays HLS itself, and the platform does not
    // tell Chrome on a Mac from Safari: there the file goes first.
    // Live there is no file yet: only the stream.
    final hlsOk = !kIsWeb || r.isLive;
    final url = (hlsOk && r.streamUrl.isNotEmpty)
        ? r.streamUrl
        : r.mediaUrl.isNotEmpty
            ? r.mediaUrl
            : r.streamUrl;
    return url.isEmpty ? null : Uri.tryParse(url);
  }

  Future<void> _open() async {
    final r = _recording;
    if (r != null && r.needsSubtitles) unawaited(_loadSubtitles(r));
    final uri = r == null ? null : _source(r);
    if (uri == null) {
      setState(() => _error = 'Geen afspeelbare bron');
      return;
    }
    final v = VideoPlayerController.networkUrl(uri);
    _video = v;
    v.addListener(_tick);
    try {
      await v.initialize();
      // Live, from the start of the screen: where it is now. Else from the
      // asked moment, past what the clerk cut away.
      if (r!.isLive && widget.at == 0) {
        await v.seekTo(_liveEdge(v));
      } else if (r.playable(widget.at) case final at? when at > 0) {
        await v.seekTo(_dur(at));
      }
      if (mounted) {
        setState(() {});
        await v.play();
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _tick() {
    final v = _video;
    if (v == null || !mounted || !v.value.isInitialized) return;
    final p = v.value.position.inMilliseconds / 1000;
    final rec = _recording;
    if (rec != null && rec.isCut && v.value.isPlaying && !_skipping) {
      final to = rec.playable(p);
      if (to == null) {
        unawaited(v.pause());
      } else if (to > p + 0.25) {
        _skipping = true;
        unawaited(v.seekTo(_dur(to)).whenComplete(() => _skipping = false));
      }
    }
    // Rebuild about four times a second, not on every frame.
    if ((p - _position).abs() >= 0.25 || v.value.isPlaying != _wasPlaying) {
      _wasPlaying = v.value.isPlaying;
      setState(() => _position = p);
    }
  }

  bool _wasPlaying = false;

  /// Jumping over a cut stretch; the next ticks wait for it.
  bool _skipping = false;

  static Duration _dur(double s) => Duration(milliseconds: (s * 1000).round());

  /// Just before the end of what a live stream has so far: at the very end
  /// the player takes it as finished and starts over.
  static Duration _liveEdge(VideoPlayerController v) {
    final edge = v.value.duration - const Duration(seconds: 3);
    return edge.isNegative ? Duration.zero : edge;
  }

  Future<void> _seek(double seconds) async {
    setState(() => _position = seconds);
    final v = _video;
    if (v == null || !v.value.isInitialized) return;
    await v.seekTo(_dur(seconds));
    if (!v.value.isPlaying) await v.play();
  }

  /// The cues of the recording's subtitles file, once fetched.
  List<Segment>? _subtitles;

  Recording? get _recording {
    final c = context.council;
    final res = c.resource(widget.recording);
    if (res == null) return null;
    final rec = Recording(res);
    if (_subtitles != null) rec.useSubtitles(_subtitles!);
    return rec;
  }

  /// A recording of our own has no stored transcript, only subtitles next to
  /// the video: they become the captions and the transcript.
  Future<void> _loadSubtitles(Recording r) async {
    final url = Uri.tryParse(r.transcriptUrl);
    if (url == null) return;
    try {
      final text = await RecordingScreen.fetchText(url);
      if (text == null || !mounted) return;
      setState(() => _subtitles = parseWebVtt(text));
    } catch (_) {
      // No subtitles is no error: the video plays without them.
    }
  }

  Future<void> _setFull(bool full) async {
    setState(() => _full = full);
    immersive.value = full;
    if (kIsWeb) return;
    await SystemChrome.setEnabledSystemUIMode(
        full ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
  }

  @override
  void dispose() {
    if (_full) immersive.value = false;
    if (_full && !kIsWeb) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
    _video?.removeListener(_tick);
    _video?.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final rec = _recording;
    if (rec == null) {
      return const Scaffold(
          body: Center(child: Text('Deze opname bestaat niet meer.')));
    }
    final meeting = c.meeting(rec.parent);
    if (_full) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) unawaited(_setFull(false));
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: Column(children: [
              Expanded(child: Center(child: _screen(rec))),
              Theme(
                data: ThemeData.dark(useMaterial3: true),
                child: Material(color: Colors.black, child: _controls(rec)),
              ),
            ]),
          ),
        ),
      );
    }
    // Beside each other on a tablet, and on a phone on its side.
    final size = MediaQuery.sizeOf(context);
    final wide =
        size.width >= 900 || (size.width >= 640 && size.width > size.height);
    final player =
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _screen(rec),
      _controls(rec),
      if (context.clerk) _clerkBar(rec),
      if (context.clerk && _cutting && !rec.isLive) _cutBar(rec),
    ]);
    final panes = _panes(rec);
    return Scaffold(
      appBar: AppBar(
        title: Text(meeting?.name ?? rec.name),
        actions: [
          IconButton(
            tooltip: _captions ? 'Ondertiteling uit' : 'Ondertiteling aan',
            isSelected: _captions,
            icon: const Icon(Icons.closed_caption_off_outlined),
            selectedIcon: const Icon(Icons.closed_caption),
            onPressed: rec.segments.isEmpty
                ? null
                : () => setState(() => _captions = !_captions),
          ),
          if (!rec.isAudio)
            IconButton(
              tooltip: _audioOnly ? 'Beeld tonen' : 'Alleen geluid',
              isSelected: _audioOnly,
              icon: const Icon(Icons.headphones_outlined),
              selectedIcon: const Icon(Icons.headphones),
              onPressed: () => setState(() => _audioOnly = !_audioOnly),
            ),
          if (rec.segments.isNotEmpty &&
              meeting != null &&
              context.council.exportable(meeting.r))
            ExportButton(
              name: rec.machineTranscript
                  ? 'transcript (automatisch gemaakt)'
                  : 'transcript',
              rows: () => [
                const ['Tijd', 'Spreker', 'Tekst'],
                for (final s in rec.segments)
                  [
                    fmtSeconds(s.start),
                    rec.speakerAt(s.start)?.name ?? '',
                    s.text
                  ],
              ],
            ),
          if (rec.playerUrl.isNotEmpty)
            IconButton(
              tooltip: 'Openen bij de bron',
              icon: const Icon(Icons.open_in_new),
              onPressed: () => launchUrl(Uri.parse(rec.playerUrl)),
            ),
        ],
      ),
      body: wide
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                  flex: 3,
                  child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16), child: player)),
              VerticalDivider(width: 1, color: context.om.line),
              Expanded(flex: 2, child: panes),
            ])
          : LayoutBuilder(builder: (context, box) {
              // Large text or a low window leaves no room for the list under
              // the player: then the whole page scrolls.
              final low = context.largeText ||
                  box.maxHeight <
                      (context.clerk ? (_cutting ? 820 : 700) : 560);
              return low
                  ? SingleChildScrollView(
                      child: Column(children: [
                        player,
                        SizedBox(height: box.maxHeight, child: panes),
                      ]),
                    )
                  : Column(children: [player, Expanded(child: panes)]);
            }),
    );
  }

  Widget _screen(Recording rec) {
    final v = _video;
    final segment = _captions ? rec.segmentAt(_position) : null;
    final chapter = rec.chapterAt(_position);
    final speaker = rec.speakerAt(_position);
    Widget body;
    if (_error != null) {
      body = AspectRatio(
        aspectRatio: 16 / 9,
        child: Container(
          color: Colors.black,
          padding: const EdgeInsets.all(24),
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.videocam_off_outlined,
                  color: Colors.white70, size: 40),
              const SizedBox(height: 8),
              const Text('Deze opname speelt hier niet af.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white)),
              if (rec.playerUrl.isNotEmpty) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  style:
                      OutlinedButton.styleFrom(foregroundColor: Colors.white),
                  onPressed: () => launchUrl(Uri.parse(rec.playerUrl)),
                  child: const Text('Openen bij de bron'),
                ),
              ],
            ]),
          ),
        ),
      );
    } else if (rec.isAudio || _audioOnly) {
      body = Container(
        constraints: const BoxConstraints(minHeight: 140),
        // Black in both themes, for the white text on it.
        color: Colors.black,
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          const Icon(Icons.graphic_eq, color: Colors.white, size: 48),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(chapter?.title ?? 'Alleen geluid',
                      maxLines: context.lines(2),
                      overflow: TextOverflow.ellipsis,
                      style:
                          const TextStyle(color: Colors.white, fontSize: 18)),
                  if (speaker != null)
                    Text('Aan het woord: ${_who(speaker)}',
                        maxLines: context.lines(1),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white70)),
                ]),
          ),
        ]),
      );
      // Keep the (hidden) player in the tree so it keeps playing.
      if (v != null && v.value.isInitialized) {
        body = Stack(children: [
          Offstage(child: SizedBox(width: 1, height: 1, child: VideoPlayer(v))),
          body,
        ]);
      }
    } else if (v != null && v.value.isInitialized) {
      body =
          AspectRatio(aspectRatio: v.value.aspectRatio, child: VideoPlayer(v));
    } else {
      body = const AspectRatio(
        aspectRatio: 16 / 9,
        child: ColoredBox(
            color: Colors.black,
            child: Center(
                child:
                    CircularProgressIndicator(semanticsLabel: 'Opname laden'))),
      );
    }
    // Large text fills the video with the caption; who speaks is in the list.
    final showTag = speaker != null &&
        !(rec.isAudio || _audioOnly) &&
        !(context.largeText && segment != null);
    return Stack(alignment: Alignment.bottomCenter, children: [
      body,
      if (showTag)
        Positioned(
          left: 12,
          top: 12,
          child: _SpeakerTag(name: speaker.name, detail: _detail(speaker)),
        ),
      if (segment != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(4)),
            child: Text(_captionLines(segment, _position),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white, fontSize: 16, height: 1.3)),
          ),
        ),
    ]);
  }

  /// About two lines of [s] around [at]: a block is two minutes of speech,
  /// so the caption shows the part being said now.
  static String _captionLines(Segment s, double at) {
    final words = s.text.split(RegExp(r'\s+'));
    if (words.length <= 14) return s.text;
    final span = (s.end - s.start).clamp(1, double.infinity);
    final i = (((at - s.start) / span) * words.length)
        .floor()
        .clamp(0, words.length - 1);
    final from = (i - 7).clamp(0, words.length);
    final to = (from + 14).clamp(0, words.length);
    return words.sublist(from, to).join(' ');
  }

  /// The party or role of [s], from the member card.
  String _detail(Speaker s) {
    final m = context.council.member(s.member);
    if (m == null) return '';
    return m.party.isNotEmpty ? m.party : m.role;
  }

  String _who(Speaker s) {
    final d = _detail(s);
    return d.isEmpty ? s.name : '${s.name} ($d)';
  }

  Widget _controls(Recording rec) {
    final om = context.om;
    final v = _video;
    final ready = v != null && v.value.isInitialized;
    final total = ready
        ? v.value.duration.inMilliseconds / 1000
        : rec.duration.inSeconds.toDouble();
    final playing = ready && v.value.isPlaying;
    final slider = MergeSemantics(
      child: Semantics(
        label: 'Plek in de opname',
        child: Slider(
          value: _position.clamp(0, total > 0 ? total : 1).toDouble(),
          max: total > 0 ? total : 1,
          semanticFormatterCallback: (x) =>
              '${spokenSeconds(x)} van ${spokenSeconds(total)}',
          onChanged: ready ? (x) => setState(() => _position = x) : null,
          onChangeEnd: ready ? _seek : null,
        ),
      ),
    );
    final time = ExcludeSemantics(
      // The slider says it.
      child: Text('${fmtSeconds(_position)} / ${fmtSeconds(total)}',
          style:
              TextStyle(color: _full ? Colors.white : om.muted, fontSize: 12)),
    );
    final play = [
      IconButton(
        tooltip: '10 seconden terug',
        icon: const Icon(Icons.replay_10),
        onPressed: ready ? () => _seek((_position - 10).clamp(0, total)) : null,
      ),
      IconButton.filled(
        tooltip: playing ? 'Pauze' : 'Afspelen',
        icon: Icon(playing ? Icons.pause : Icons.play_arrow),
        onPressed: ready ? () => playing ? v.pause() : v.play() : null,
      ),
      IconButton(
        tooltip: '10 seconden vooruit',
        icon: const Icon(Icons.forward_10),
        onPressed: ready ? () => _seek((_position + 10).clamp(0, total)) : null,
      ),
    ];
    final behind = total - _position;
    final more = [
      if (rec.isLive)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: behind > 30
              ? ActionChip(
                  key: const ValueKey('to-live'),
                  avatar: const Icon(Icons.skip_next, size: 18),
                  label: const Text('Naar live'),
                  tooltip: 'Verder kijken waar de uitzending nu is',
                  onPressed: ready
                      ? () => _seek(_liveEdge(v).inMilliseconds / 1000)
                      : null,
                )
              : const LiveBadge(),
        ),
      PopupMenuButton<double>(
        tooltip: 'Snelheid',
        enabled: ready,
        icon: const Icon(Icons.speed),
        onSelected: (s) => v?.setPlaybackSpeed(s),
        itemBuilder: (_) => [
          for (final s in [1.0, 1.25, 1.5, 2.0])
            CheckedPopupMenuItem(
                value: s,
                checked: ready && v.value.playbackSpeed == s,
                child: Text('${s}x'.replaceAll('.0x', 'x'))),
        ],
      ),
      if (!rec.isAudio)
        IconButton(
          tooltip: _full ? 'Volledig scherm uit' : 'Volledig scherm',
          icon: Icon(_full ? Icons.fullscreen_exit : Icons.fullscreen),
          onPressed: () => _setFull(!_full),
        ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
      // On a phone the slider gets a line of its own: beside five buttons
      // there is nothing left to drag.
      child: LayoutBuilder(
        builder: (context, box) => box.maxWidth < 520 * context.textScale
            ? Column(children: [
                slider,
                Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [...play, time, ...more]),
              ])
            : Row(children: [...play, Expanded(child: slider), time, ...more]),
      ),
    );
  }

  Widget _panes(Recording rec) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: PickOne<_Pane>(
          segment: 118,
          options: [
            (_Pane.agenda, 'Agenda (${rec.chapters.length})', Icons.list_alt),
            (
              _Pane.speakers,
              'Sprekers (${_people(rec).length})',
              Icons.record_voice_over_outlined
            ),
            (_Pane.transcript, 'Transcript', Icons.subject),
          ],
          selected: _pane,
          onPick: (p) => setState(() => _pane = p),
        ),
      ),
      Expanded(
          child: switch (_pane) {
        _Pane.agenda => _agenda(rec),
        _Pane.speakers => _speakers(rec),
        _Pane.transcript => _transcript(rec),
      }),
    ]);
  }

  Widget _agenda(Recording rec) {
    final c = context.council;
    final om = context.om;
    final now = rec.chapterAt(_position);
    if (rec.chapters.isEmpty) {
      return _empty(context.clerk
          ? 'Nog geen agendapunten gemarkeerd. Speel af tot een punt begint en kies Markeer.'
          : 'Deze opname heeft geen hoofdstukken.');
    }
    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      for (final ch in rec.chapters)
        ListTile(
          selected: identical(ch, now),
          selectedTileColor: om.seal.withValues(alpha: 0.08),
          leading: SizedBox(
            width: 56 * context.textScale,
            child: Text(fmtSeconds(ch.start),
                style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()])),
          ),
          title: Text(ch.title,
              style: TextStyle(
                  fontWeight:
                      identical(ch, now) ? FontWeight.w700 : FontWeight.w500)),
          subtitle: identical(ch, now) ? const Text('Nu aan de orde') : null,
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            if (c.item(ch.item) != null)
              IconButton(
                tooltip: 'Agendapunt openen',
                icon: const Icon(Icons.description_outlined),
                onPressed: () => Navigator.of(context)
                    .push(AgendaItemScreen.route(ch.item!)),
              ),
            if (context.clerk)
              _MarkMenu(
                at: _position,
                onMove: () => _saveChapters(rec, [
                  for (final x in rec.chapters)
                    identical(x, ch) ? _chapterAt(x, _position) : x
                ]),
                onDelete: () => _saveChapters(
                    rec, [...rec.chapters.where((x) => !identical(x, ch))]),
              ),
          ]),
          onTap: () => _seek(ch.start),
        ),
    ]);
  }

  Widget _transcript(Recording rec) {
    final om = context.om;
    final q = _search.text.trim().toLowerCase();
    final segments = rec.segments;
    final now = rec.segmentAt(_position);
    final shown = q.isEmpty
        ? segments
        : segments
            .where((s) =>
                s.text.toLowerCase().contains(q) ||
                (rec.speakerAt(s.start)?.name.toLowerCase().contains(q) ??
                    false))
            .toList();
    // One list, so the search field scrolls away in a low window.
    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Named('Zoek in het transcript',
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search),
                hintText: 'Zoek in wat er gezegd is, of op spreker',
                hintMaxLines: 3,
                suffixIcon: q.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Wissen',
                        icon: const Icon(Icons.clear),
                        onPressed: () => setState(_search.clear)),
              ),
            )),
      ),
      if (rec.machineTranscript && segments.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Text(
              'Automatisch uitgeschreven met spraakherkenning: namen en leestekens kunnen fout zijn.',
              style: TextStyle(color: om.muted, fontSize: 12)),
        ),
      if (segments.isEmpty) _empty('Geen transcript bij deze opname.'),
      for (final s in shown)
        ListTile(
          selected: identical(s, now),
          selectedTileColor: om.seal.withValues(alpha: 0.08),
          leading: SizedBox(
            width: 56 * context.textScale,
            child: Text(fmtSeconds(s.start), style: TextStyle(color: om.muted)),
          ),
          title: Text.rich(TextSpan(children: _highlight(context, s.text, q))),
          subtitle: switch (rec.speakerAt(s.start)) {
            final sp? =>
              Text.rich(TextSpan(children: _highlight(context, _who(sp), q))),
            null => null,
          },
          onTap: () => _seek(s.start),
        ),
      if (segments.isNotEmpty && shown.isEmpty)
        Semantics(liveRegion: true, child: _empty('Niets gevonden.')),
    ]);
  }

  Widget _empty(String text) => Center(
      child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(text,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.om.muted))));

  /// Everyone who has the floor in [rec], in order of first turn, with how
  /// many turns.
  List<(String, Speaker, int)> _people(Recording rec) {
    final out = <String, (Speaker, int)>{};
    for (final s in rec.speakers) {
      final key = s.member ?? s.name;
      final had = out[key];
      out[key] = (had?.$1 ?? s, (had?.$2 ?? 0) + 1);
    }
    return [for (final e in out.entries) (e.key, e.value.$1, e.value.$2)];
  }

  Widget _speakers(Recording rec) {
    final om = context.om;
    if (rec.speakers.isEmpty) {
      return _empty(context.clerk
          ? 'Nog geen sprekers gemarkeerd. Kies Markeer als iemand het woord krijgt.'
          : 'Bij deze opname zijn geen sprekers gemarkeerd.');
    }
    final now = rec.speakerAt(_position);
    final people = _people(rec);
    final turns = [
      for (final s in rec.speakers)
        if (_person == null || (s.member ?? s.name) == _person) s
    ];
    double endOf(Speaker s) {
      final i = rec.speakers.indexOf(s);
      return s.end ??
          (i + 1 < rec.speakers.length
              ? rec.speakers[i + 1].start
              : (_video?.value.duration.inSeconds ?? rec.duration.inSeconds)
                  .toDouble());
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: 48 * context.textScale,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            for (final (key, s, n) in people)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: FilterChip(
                  label: Text('${s.name} · $n'),
                  selected: _person == key,
                  onSelected: (on) => setState(() => _person = on ? key : null),
                ),
              ),
          ],
        ),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          for (final s in turns)
            ListTile(
              selected: identical(s, now),
              selectedTileColor: om.seal.withValues(alpha: 0.08),
              leading: SizedBox(
                width: 56 * context.textScale,
                child: Text(fmtSeconds(s.start),
                    style: const TextStyle(
                        fontFeatures: [FontFeature.tabularFigures()])),
              ),
              title: Text(s.name,
                  style: TextStyle(
                      fontWeight: identical(s, now)
                          ? FontWeight.w700
                          : FontWeight.w500)),
              subtitle: Text(
                  [
                    if (_detail(s).isNotEmpty) _detail(s),
                    fmtSeconds(endOf(s) - s.start),
                    if (rec.chapterAt(s.start) case final ch?) ch.title,
                  ].join(' · '),
                  maxLines: context.lines(1),
                  overflow: TextOverflow.ellipsis),
              trailing: context.clerk
                  ? _MarkMenu(
                      at: _position,
                      onMove: () => _saveSpeakers(rec, [
                        for (final x in rec.speakers)
                          identical(x, s) ? x.at(_position) : x
                      ]),
                      onDelete: () => _saveSpeakers(rec,
                          [...rec.speakers.where((x) => !identical(x, s))]),
                    )
                  : null,
              onTap: () => _seek(s.start),
            ),
        ]),
      ),
    ]);
  }

  static Chapter _chapterAt(Chapter c, double at) =>
      Chapter(start: at, end: c.end, title: c.title, item: c.item, ori: c.ori);

  Future<void> _saveChapters(Recording rec, List<Chapter> chapters) async {
    await context.council.setChapters(rec.subject, chapters);
    if (mounted) setState(() {});
  }

  Future<void> _saveSpeakers(Recording rec, List<Speaker> speakers) async {
    await context.council.setSpeakers(rec.subject, speakers);
    if (mounted) setState(() {});
  }

  /// The clerk's bar under the player: mark what starts now, or give the
  /// floor with one tap to someone who spoke before.
  Widget _clerkBar(Recording rec) {
    final c = context.council;
    final seen = <String>{};
    final recent = [
      for (final s in rec.speakers.reversed)
        if (s.member != null &&
            s.member != rec.speakerAt(_position)?.member &&
            seen.add(s.member!))
          s
    ].take(3);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton.tonalIcon(
              icon: const Icon(Icons.bookmark_add_outlined),
              label: Text('Markeer op ${fmtSeconds(_position)}'),
              onPressed: () => _mark(rec),
            ),
            if (!rec.isLive)
              IconButton(
                key: const ValueKey('cutting'),
                tooltip: _cutting ? 'Knippen sluiten' : 'Knippen',
                isSelected: _cutting,
                icon: const Icon(Icons.content_cut),
                onPressed: () => setState(() => _cutting = !_cutting),
              ),
            for (final s in recent)
              ActionChip(
                avatar: const Icon(Icons.record_voice_over_outlined, size: 18),
                label: Text(s.name),
                tooltip: '${s.name} krijgt nu het woord',
                onPressed: () {
                  final m = c.member(s.member);
                  if (m == null) return;
                  final at = _position;
                  _saveSpeakers(rec, [
                    ...rec.speakers.where((x) => x.start != at),
                    Speaker(start: at, name: m.name, member: m.subject),
                  ]);
                },
              ),
          ]),
    );
  }

  /// The clerk's cutting: where it begins and ends, and stretches out (a
  /// break, a closed part). Nothing leaves the file; the player skips it.
  Widget _cutBar(Recording rec) {
    final c = context.council;
    final at = _position;
    final v = _video;
    final whole = v != null && v.value.isInitialized
        ? v.value.duration.inMilliseconds / 1000
        : rec.duration.inSeconds.toDouble();
    Future<void> clip(
        {double? start,
        double? end,
        List<Cut>? cuts,
        bool keepEnd = true}) async {
      await c.setClip(rec.subject,
          start: start ?? rec.clipStart,
          end: keepEnd ? (end ?? rec.clipEnd) : end,
          cuts: cuts ?? rec.cuts);
      if (mounted) setState(() {});
    }

    final from = _cutFrom;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton(
              key: const ValueKey('clip-start'),
              onPressed: () => clip(start: at),
              child: Text('Begint op ${fmtSeconds(at)}'),
            ),
            OutlinedButton(
              key: const ValueKey('clip-end'),
              onPressed: at > rec.clipStart ? () => clip(end: at) : null,
              child: Text('Eindigt op ${fmtSeconds(at)}'),
            ),
            if (from == null)
              OutlinedButton(
                key: const ValueKey('cut-from'),
                onPressed: () => setState(() => _cutFrom = at),
                child: Text('Stuk eruit vanaf ${fmtSeconds(at)}'),
              )
            else
              FilledButton.tonal(
                key: const ValueKey('cut-to'),
                onPressed: at > from
                    ? () {
                        setState(() => _cutFrom = null);
                        clip(cuts: [...rec.cuts, Cut(from, at)]);
                      }
                    : null,
                child:
                    Text('Eruit van ${fmtSeconds(from)} tot ${fmtSeconds(at)}'),
              ),
            if (rec.isCut)
              TextButton(
                key: const ValueKey('clip-reset'),
                onPressed: () {
                  setState(() => _cutFrom = null);
                  clip(start: 0, cuts: const [], keepEnd: false);
                },
                child: const Text('Knippen ongedaan maken'),
              ),
            if (rec.isCut && whole > 0)
              Text('Speelt ${fmtSeconds(rec.playLength(whole))}',
                  style: TextStyle(color: context.om.muted)),
          ]),
    );
  }

  /// Where the stretch to cut out begins, while the clerk looks for its end.
  double? _cutFrom;

  /// The clerk opened the cutting tools.
  bool _cutting = false;

  /// The clerk marks, at the current position, the agenda item that starts
  /// or who gets the floor.
  Future<void> _mark(Recording rec) async {
    await markRecording(context, rec, _position);
    if (mounted) setState(() {});
  }

  static List<InlineSpan> _highlight(
      BuildContext context, String text, String q) {
    if (q.isEmpty) return [TextSpan(text: text)];
    final out = <InlineSpan>[];
    final lower = text.toLowerCase();
    var at = 0;
    while (true) {
      final i = lower.indexOf(q, at);
      if (i < 0) break;
      out.add(TextSpan(text: text.substring(at, i)));
      out.add(TextSpan(
          text: text.substring(i, i + q.length),
          style: TextStyle(
              fontWeight: FontWeight.w800,
              backgroundColor: context.om.seal.withValues(alpha: 0.15))));
      at = i + q.length;
    }
    out.add(TextSpan(text: text.substring(at)));
    return out;
  }
}

/// The clerk marks on [rec], at [at] seconds, the agenda item that starts or
/// who gets the floor: from the player, or live during a broadcast.
Future<void> markRecording(
    BuildContext context, Recording rec, double at) async {
  final c = context.council;
  final picked = await showModalBottomSheet<Object>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => MarkSheet(
      at: at,
      items: c.agenda(rec.parent ?? ''),
      members: c.members,
      recent: [
        for (final s in rec.speakers.reversed)
          if (c.member(s.member) case final m?) m
      ],
    ),
  );
  if (!context.mounted || picked == null) return;
  switch (picked) {
    case AgendaItem item:
      final title =
          [item.number, item.name].where((x) => x.isNotEmpty).join(' ');
      await c.setChapters(rec.subject, [
        ...rec.chapters.where((x) => x.start != at),
        Chapter(start: at, title: title, item: item.subject),
      ]);
    case String title:
      await c.setChapters(rec.subject, [
        ...rec.chapters.where((x) => x.start != at),
        Chapter(start: at, title: title),
      ]);
    case Member m:
      await c.setSpeakers(rec.subject, [
        ...rec.speakers.where((x) => x.start != at),
        Speaker(start: at, name: m.name, member: m.subject),
      ]);
  }
}

/// A name tag in the corner of the video: who has the floor.
class _SpeakerTag extends StatelessWidget {
  const _SpeakerTag({required this.name, required this.detail});
  final String name;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.75),
          borderRadius: BorderRadius.circular(4)),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(name,
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w700)),
            if (detail.isNotEmpty)
              Text(detail,
                  style: const TextStyle(color: Colors.white70, fontSize: 12)),
          ]),
    );
  }
}

/// The clerk's menu on a marker: start it here, or remove it.
class _MarkMenu extends StatelessWidget {
  const _MarkMenu(
      {required this.at, required this.onMove, required this.onDelete});
  final double at;
  final VoidCallback onMove;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<VoidCallback>(
      tooltip: 'Markering wijzigen',
      icon: const Icon(Icons.more_vert),
      onSelected: (f) => f(),
      itemBuilder: (_) => [
        PopupMenuItem(
            value: onMove, child: Text('Laten beginnen op ${fmtSeconds(at)}')),
        PopupMenuItem(value: onDelete, child: const Text('Verwijderen')),
      ],
    );
  }
}

/// What starts at [at]: an agenda item, a pause, or someone gets the floor.
/// Pops an [AgendaItem], a chapter title or a [Member].
class MarkSheet extends StatefulWidget {
  const MarkSheet(
      {super.key,
      required this.at,
      required this.items,
      required this.members,
      required this.recent});
  final double at;
  final List<AgendaItem> items;
  final List<Member> members;
  final List<Member> recent;

  @override
  State<MarkSheet> createState() => _MarkSheetState();
}

class _MarkSheetState extends State<MarkSheet> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    final q = _query.text.trim().toLowerCase();
    final seen = <String>{};
    final recent = [
      for (final m in widget.recent)
        if (seen.add(m.subject)) m
    ].take(4).toList();
    final people = q.isEmpty
        ? [...recent, ...widget.members.where((m) => !seen.contains(m.subject))]
        : widget.members
            .where((m) =>
                m.name.toLowerCase().contains(q) ||
                m.party.toLowerCase().contains(q))
            .toList();
    Widget head(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Heading(Text(text,
              style: TextStyle(
                  color: om.muted, fontWeight: FontWeight.w700, fontSize: 13))),
        );
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (context, scroll) => ListView(controller: scroll, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Heading(Text('Markeren op ${fmtSeconds(widget.at)}',
              style: Theme.of(context).textTheme.titleLarge)),
        ),
        head('Het woord krijgt'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Named('Zoek een spreker op naam of partij',
              child: TextField(
                controller: _query,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Naam of partij'),
              )),
        ),
        for (final m in people)
          ListTile(
            leading: Initials(m),
            title: Text(m.name),
            subtitle: Text(m.party.isNotEmpty ? m.party : m.role),
            onTap: () => Navigator.of(context).pop(m),
          ),
        if (q.isEmpty) ...[
          head('Agendapunt begint'),
          for (final i in widget.items)
            ListTile(
              leading: SizedBox(
                  width: 32 * context.textScale, child: Text(i.number)),
              title: Text(i.name),
              onTap: () => Navigator.of(context).pop(i),
            ),
          head('Anders'),
          for (final t in ['Schorsing', 'Heropening', 'Sluiting'])
            ListTile(
              leading: const Icon(Icons.pause_circle_outline),
              title: Text(t),
              onTap: () => Navigator.of(context).pop(t),
            ),
        ],
        const SizedBox(height: 24),
      ]),
    );
  }
}

/// A red "Live" tag: this broadcast runs now.
class LiveBadge extends StatelessWidget {
  const LiveBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Live',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
              // Dark red: white text on it passes 4.5:1.
              color: const Color(0xFFB3261E),
              borderRadius: BorderRadius.circular(4)),
          child: const Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.circle, color: Colors.white, size: 8),
            SizedBox(width: 4),
            Text('LIVE',
                style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    letterSpacing: 0.5)),
          ]),
        ),
      ),
    );
  }
}
