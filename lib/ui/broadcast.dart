import 'dart:async';

import 'package:atomic_sync_ui/atomic_sync_ui.dart'
    show AtomicMeetingIngress, AtomicMeetingRecording;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../account.dart';
import '../data/council.dart' show CoWriting;
import '../data/models.dart';
import 'common.dart';
import 'recording.dart';
import 'theme.dart';

/// What the broadcast screen asks of the recording service: the account
/// functions of `account.dart`. Tests replace [current].
class BroadcastService {
  const BroadcastService({
    this.ingress = omMeetingIngress,
    this.start = omStartBroadcast,
    this.stop = omStopBroadcast,
  });
  final Future<AtomicMeetingIngress> Function(
      CoWriting? writing, String meeting,
      {String name, bool reset}) ingress;
  final Future<AtomicMeetingRecording> Function(
      CoWriting? writing, String meeting) start;
  final Future<void> Function(
      CoWriting? writing, String meeting, String egressId) stop;

  static BroadcastService current = const BroadcastService();
}

/// The clerk's control room for a meeting's broadcast: connect the hall's
/// encoder, start and stop, and mark live who speaks and which agenda item
/// starts. Viewers watch it from the meeting, live or from the start.
class BroadcastScreen extends StatefulWidget {
  const BroadcastScreen({super.key, required this.meeting});
  final String meeting;

  static Route<void> route(String meeting) =>
      MaterialPageRoute(builder: (_) => BroadcastScreen(meeting: meeting));

  /// How often the running time updates; tests turn it off (null).
  static Duration? refresh = const Duration(seconds: 1);

  @override
  State<BroadcastScreen> createState() => _BroadcastScreenState();
}

class _BroadcastScreenState extends State<BroadcastScreen> {
  AtomicMeetingIngress? _ingress;
  bool _showKey = false;
  bool _busy = false;
  String? _error;
  Timer? _clock;

  BroadcastService get _service => BroadcastService.current;

  @override
  void initState() {
    super.initState();
    // The time since the start, once a second.
    final every = BroadcastScreen.refresh;
    if (every == null) return;
    _clock = Timer.periodic(every, (_) {
      if (mounted && context.council.liveBroadcast(widget.meeting) != null) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() step) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await step();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connect({bool reset = false}) => _run(() async {
        final m = context.council.meeting(widget.meeting);
        final got = await _service.ingress(
            context.council.writing, widget.meeting,
            name: m?.location ?? '', reset: reset);
        if (mounted) setState(() => _ingress = got);
      });

  Future<void> _start() => _run(() async {
        final c = context.council;
        final r = await _service.start(c.writing, widget.meeting);
        try {
          final liveUrl = r.liveUrl;
          if (liveUrl == null) {
            throw const OmNoBroadcast(
                'De server gaf geen adres voor de uitzending.');
          }
          await c.startBroadcast(widget.meeting,
              liveUrl: liveUrl,
              mediaUrl: r.mediaUrl,
              transcriptUrl: r.transcriptUrl,
              egressId: r.egressId,
              startedAt: r.startedAt);
        } catch (_) {
          // It runs on the server, while nothing here could stop it.
          await _service
              .stop(c.writing, widget.meeting, r.egressId)
              .catchError((_) {});
          rethrow;
        }
      });

  Future<void> _stop(Recording rec) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Uitzending stoppen?'),
        content: const Text(
            'Kijkers zien daarna de opname. Opnieuw starten maakt een nieuwe opname.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Doorgaan met uitzenden')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Stoppen')),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _run(() async {
      final c = context.council;
      await _service.stop(c.writing, widget.meeting, rec.egressId);
      await c.endBroadcast(rec.subject);
    });
  }

  Future<void> _reset() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Nieuwe sleutel maken?'),
        content: const Text(
            'De oude sleutel werkt daarna niet meer. Zet de nieuwe in de encoder van de zaal.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuleren')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Nieuwe sleutel')),
        ],
      ),
    );
    if (sure == true && mounted) await _connect(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final m = c.meeting(widget.meeting);
    if (m == null) {
      return const Scaffold(
          body: Center(child: Text('Deze vergadering bestaat niet meer.')));
    }
    final live = c.liveBroadcast(widget.meeting);
    final open = c.callable(m);
    return Scaffold(
      appBar: AppBar(title: Text('Uitzending: ${m.name}')),
      body: Readable(
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (!open)
            const Card(
              child: ListTile(
                leading: Icon(Icons.lock_outline),
                title: Text('Alleen een openbare vergadering gaat uit.'),
                subtitle: Text(
                    'Een besloten of geheime vergadering en een concept worden niet uitgezonden.'),
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Semantics(
                liveRegion: true,
                child: Text(_error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            ),
          const SectionTitle('Zaal'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                        'De encoder van het AV-systeem stuurt beeld en geluid via RTMP. Vul dit adres en deze sleutel er een keer in; ze blijven gelijk voor deze vergadering.'),
                    const SizedBox(height: 12),
                    if (_ingress case final i?) ...[
                      _CopyRow(label: 'Server', value: i.url),
                      _CopyRow(
                        label: 'Sleutel',
                        value: i.streamKey,
                        hidden: !_showKey,
                        onReveal: () => setState(() => _showKey = !_showKey),
                      ),
                      _CopyRow(
                          label: 'Alles in een adres',
                          value: i.streamUrl,
                          hidden: !_showKey),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        key: const ValueKey('ingress-reset'),
                        icon: const Icon(Icons.key_off_outlined),
                        label: const Text('Nieuwe sleutel'),
                        onPressed: _busy ? null : _reset,
                      ),
                    ] else
                      OutlinedButton.icon(
                        key: const ValueKey('ingress-show'),
                        icon: const Icon(Icons.settings_input_antenna),
                        label: const Text('Gegevens voor de encoder'),
                        onPressed: _busy || !open ? null : _connect,
                      ),
                  ]),
            ),
          ),
          const SectionTitle('Uitzending'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: live == null
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                          const Text(
                              'Start de uitzending als de zaal beeld stuurt. Iedereen die de vergadering kan zien, kijkt dan live mee en kan terugspoelen. Na afloop blijft het een opname, met ondertitels zodra die klaar zijn.'),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            key: const ValueKey('broadcast-start'),
                            icon: const Icon(Icons.live_tv),
                            label: const Text('Uitzending starten'),
                            onPressed: _busy || !open ? null : _start,
                          ),
                        ])
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                          Row(children: [
                            const LiveBadge(),
                            const SizedBox(width: 12),
                            Text(
                                'Loopt ${fmtSeconds(live.secondsAt(DateTime.now()))}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: [
                                      FontFeature.tabularFigures()
                                    ])),
                          ]),
                          const SizedBox(height: 12),
                          Wrap(spacing: 8, runSpacing: 8, children: [
                            OutlinedButton.icon(
                              icon: const Icon(Icons.play_circle_outline),
                              label: const Text('Meekijken'),
                              onPressed: () => Navigator.of(context)
                                  .push(RecordingScreen.route(live.subject)),
                            ),
                            FilledButton.icon(
                              key: const ValueKey('broadcast-stop'),
                              style: FilledButton.styleFrom(
                                  backgroundColor:
                                      Theme.of(context).colorScheme.error),
                              icon: const Icon(Icons.stop_circle_outlined),
                              label: const Text('Uitzending stoppen'),
                              onPressed: _busy ? null : () => _stop(live),
                            ),
                          ]),
                        ]),
            ),
          ),
          if (live != null) ...[
            const SectionTitle('Live markeren'),
            _LiveMarks(recording: live),
          ],
          const SizedBox(height: 8),
          Text(
              'Wat je markeert, staat meteen in de opname: kijkers springen naar een agendapunt of spreker.',
              style: TextStyle(color: om.muted)),
        ]),
      ),
    );
  }
}

/// Mark what starts now: an agenda item or who gets the floor, at the
/// broadcast's current moment.
class _LiveMarks extends StatelessWidget {
  const _LiveMarks({required this.recording});
  final Recording recording;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final rec = recording;
    final now = rec.secondsAt(DateTime.now());
    final chapter = rec.chapterAt(now);
    final speaker = rec.speakerAt(now);
    final items = c.agenda(rec.parent ?? '');
    final next = chapter?.item == null
        ? items.firstOrNull
        : items
            .skipWhile((i) => i.subject != chapter!.item)
            .skip(1)
            .firstOrNull;
    final seen = <String>{};
    final recent = [
      for (final s in rec.speakers.reversed)
        if (s.member != null &&
            s.member != speaker?.member &&
            seen.add(s.member!))
          s
    ].take(4);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Agendapunt: ${chapter?.title ?? 'nog niets'}'),
          Text('Aan het woord: ${speaker?.name ?? 'niemand gemarkeerd'}'),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.tonalIcon(
              key: const ValueKey('live-mark'),
              icon: const Icon(Icons.bookmark_add_outlined),
              label: const Text('Markeer nu'),
              onPressed: () =>
                  markRecording(context, rec, rec.secondsAt(DateTime.now())),
            ),
            if (next != null)
              ActionChip(
                key: const ValueKey('live-next-item'),
                avatar: const Icon(Icons.skip_next, size: 18),
                label: Text([next.number, next.name]
                    .where((x) => x.isNotEmpty)
                    .join(' ')),
                tooltip: 'Dit agendapunt begint nu',
                onPressed: () {
                  final at = rec.secondsAt(DateTime.now());
                  c.setChapters(rec.subject, [
                    ...rec.chapters.where((x) => x.start != at),
                    Chapter(
                        start: at,
                        title: [next.number, next.name]
                            .where((x) => x.isNotEmpty)
                            .join(' '),
                        item: next.subject),
                  ]);
                },
              ),
            for (final s in recent)
              ActionChip(
                avatar: const Icon(Icons.record_voice_over_outlined, size: 18),
                label: Text(s.name),
                tooltip: '${s.name} krijgt nu het woord',
                onPressed: () {
                  final at = rec.secondsAt(DateTime.now());
                  c.setSpeakers(rec.subject, [
                    ...rec.speakers.where((x) => x.start != at),
                    Speaker(start: at, name: s.name, member: s.member),
                  ]);
                },
              ),
          ]),
        ]),
      ),
    );
  }
}

/// A value the clerk copies into the encoder.
class _CopyRow extends StatelessWidget {
  const _CopyRow(
      {required this.label,
      required this.value,
      this.hidden = false,
      this.onReveal});
  final String label;
  final String value;
  final bool hidden;
  final VoidCallback? onReveal;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      subtitle: SelectableText(hidden ? '•' * 12 : value,
          style: const TextStyle(fontFamily: 'monospace')),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (onReveal != null)
          IconButton(
            tooltip: hidden ? 'Sleutel tonen' : 'Sleutel verbergen',
            icon: Icon(hidden ? Icons.visibility : Icons.visibility_off),
            onPressed: onReveal,
          ),
        IconButton(
          tooltip: '$label kopiëren',
          icon: const Icon(Icons.copy),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: value));
            if (context.mounted) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text('$label gekopieerd')));
            }
          },
        ),
      ]),
    );
  }
}
