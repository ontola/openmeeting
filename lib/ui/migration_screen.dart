import 'package:archive/archive.dart' show InputFileStream, InputMemoryStream;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../data/council.dart';
import '../data/migration_source.dart';
import '../data/obv.dart';
import 'app.dart';
import 'common.dart';
import 'follow_ups.dart' show ExportButton;
import 'theme.dart';

/// What a migration needs from outside: openbesluitvorming.nl and files.
class MigrationAccess {
  const MigrationAccess(this.loader, this.fetchBytes);
  final ObvLoader loader;
  final FetchBytes fetchBytes;
}

/// The migration of the council that is open. It goes on while the clerk does
/// something else in the app.
Migration? _current;

/// Brings the history of the council over from another system: choose the
/// source, say where each gremium goes, and see afterwards whether everything
/// arrived.
class MigrationScreen extends StatefulWidget {
  const MigrationScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const MigrationScreen());

  @override
  State<MigrationScreen> createState() => _MigrationScreenState();
}

class _MigrationScreenState extends State<MigrationScreen> {
  Migration? get _migration =>
      _current != null && identical(_current!.c, context.council)
          ? _current
          : null;

  Future<void> _start(MigrationSource source, DateTime? from) =>
      act(context, () async {
        final m = Migration(context.council, source);
        _current?.dispose();
        setState(() => _current = m);
        try {
          await m.read(from: from);
        } catch (_) {
          if (identical(_current, m)) _current = null;
          m.dispose();
          if (mounted) setState(() {});
          rethrow;
        }
      });

  void _again() => setState(() {
        _current?.dispose();
        _current = null;
      });

  @override
  Widget build(BuildContext context) {
    final m = _migration;
    if (m == null) {
      return _page(const [], [_Source(onStart: _start)]);
    }
    return ListenableBuilder(
      listenable: m,
      builder: (context, _) => switch (m.phase) {
        MigrationPhase.reading => _page(const [], [
            _Busy(
                title: m.total == 0
                    ? 'Vergaderingen zoeken…'
                    : '${m.done} van ${m.total} vergaderingen bekeken',
                value: m.total == 0 ? null : m.done / m.total,
                note: 'Er verandert nog niets.',
                button: 'Annuleren',
                onStop: _again),
          ]),
        MigrationPhase.review => _page(const [], [_Review(m, onBack: _again)]),
        MigrationPhase.running => _page(const [], [
            _Busy(
                title: m.checking
                    ? 'Alles controleren…'
                    : '${m.done} van ${m.total} vergaderingen overgezet',
                value: m.checking || m.total == 0 ? null : m.done / m.total,
                note: [
                  if (m.withFiles)
                    '${m.files} bestanden, ${_megabytes(m.bytes)}.',
                  'Je kunt verder werken in de app. Laat die wel open.',
                ].join(' '),
                button: 'Stoppen',
                onStop: m.checking ? null : m.stop),
          ]),
        MigrationPhase.done => _page([
            ExportButton(
                name: 'controle-overzetten', secret: true, rows: () => m.rows),
          ], [
            _Result(m, onAgain: _again),
          ]),
      },
    );
  }

  Widget _page(List<Widget> actions, List<Widget> children) => Scaffold(
        appBar: AppBar(title: const Text('Overzetten'), actions: actions),
        body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
            children: [for (final w in children) Readable(child: w)]),
      );
}

String _megabytes(int bytes) => bytes < 1e9
    ? '${(bytes / 1e6).round()} MB'
    : '${(bytes / 1e9).toStringAsFixed(1).replaceAll('.', ',')} GB';

class _Busy extends StatelessWidget {
  const _Busy(
      {required this.title,
      required this.value,
      required this.note,
      required this.button,
      required this.onStop});
  final String title;
  final double? value;
  final String note;
  final String button;
  final VoidCallback? onStop;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          LinearProgressIndicator(value: value, semanticsLabel: title),
          const SizedBox(height: 12),
          Text(note, style: TextStyle(color: context.om.muted)),
          const SizedBox(height: 20),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(onPressed: onStop, child: Text(button)),
          ),
        ]),
      );
}

/// Which source, and from when.
class _Source extends StatefulWidget {
  const _Source({required this.onStart});
  final Future<void> Function(MigrationSource source, DateTime? from) onStart;

  @override
  State<_Source> createState() => _SourceState();
}

class _SourceState extends State<_Source> {
  late final _access = AppConfig.of(context).migration!;
  late Future<List<ObvSource>> _sources = _access.loader.sources();
  String _query = '';
  int? _year;

  DateTime? get _from => _year == null ? null : DateTime(_year!);

  Future<void> _package() => act(context, () async {
        final picked = await FilePicker.pickFiles(
            type: FileType.custom, allowedExtensions: const ['zip']);
        final file = picked?.files.single;
        if (file == null) return;
        final MigrationSource source;
        try {
          source = PackageMigration.open(file.path == null
              ? InputMemoryStream(file.bytes!)
              : InputFileStream(file.path!));
        } on FormatException catch (e) {
          throw e.message;
        }
        await widget.onStart(source, _from);
      });

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    final q = _query.toLowerCase();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
          'Haal vergaderingen, stukken, stemmingen en opnames van vroeger op. '
          'Eerst zie je wat er is, dan kies je wat er meegaat. Opnieuw '
          'overzetten kan altijd: dan komt alleen bij wat nieuw is.',
          style: TextStyle(color: om.muted)),
      const SizedBox(height: 16),
      DropdownButtonFormField<int?>(
        initialValue: _year,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Vanaf'),
        items: [
          const DropdownMenuItem(value: null, child: Text('Het begin')),
          for (var y = DateTime.now().year; y >= 2002; y--)
            DropdownMenuItem(value: y, child: Text('$y')),
        ],
        onChanged: (y) => setState(() => _year = y),
      ),
      const SectionTitle('Uit een pakket'),
      Card(
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          leading:
              const SizedBox(width: 40, child: Icon(Icons.folder_zip_outlined)),
          title: const Text('Zip-bestand kiezen'),
          subtitle: const Text(
              'Van de leverancier van je oude systeem. Hierin kan ook staan '
              'wat besloten of geheim is.'),
          trailing: const Icon(Icons.chevron_right),
          onTap: _package,
        ),
      ),
      const SectionTitle('Van openbesluitvorming.nl'),
      Text('Alleen wat openbaar is.', style: TextStyle(color: om.muted)),
      const SizedBox(height: 12),
      TextField(
        onChanged: (v) => setState(() => _query = v.trim()),
        decoration: const InputDecoration(
            labelText: 'Zoek je gemeente', prefixIcon: Icon(Icons.search)),
      ),
      const SizedBox(height: 8),
      FutureBuilder<List<ObvSource>>(
        future: _sources,
        builder: (context, snap) {
          if (snap.hasError) {
            return Column(children: [
              Text('De lijst ophalen lukte niet. Controleer de verbinding.',
                  style: TextStyle(color: om.muted)),
              TextButton(
                  onPressed: () =>
                      setState(() => _sources = _access.loader.sources()),
                  child: const Text('Opnieuw proberen')),
            ]);
          }
          if (!snap.hasData) {
            return const Center(
                child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator()));
          }
          if (q.length < 2) return const SizedBox.shrink();
          final found = [
            for (final s in snap.data!)
              if (s.label.toLowerCase().contains(q)) s
          ].take(12);
          return Column(children: [
            if (found.isEmpty) const Text('Niets gevonden.'),
            for (final s in found)
              ListTile(
                title: Text(s.label),
                subtitle: Text(s.type),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => widget.onStart(
                    ObvMigration(_access.loader, s, _access.fetchBytes), _from),
              ),
          ]);
        },
      ),
    ]);
  }
}

/// Where each gremium of the source goes, before anything is written.
class _Review extends StatefulWidget {
  const _Review(this.m, {required this.onBack});
  final Migration m;
  final VoidCallback onBack;

  @override
  State<_Review> createState() => _ReviewState();
}

class _ReviewState extends State<_Review> {
  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    final om = context.om;
    final going = m.groups
        .where((g) => g.target != null)
        .fold(0, (n, g) => n + g.meetings.length);
    final here = {for (final g in m.gremia) g.name};
    final names = {
      ...here,
      for (final g in m.groups) ...[
        if (g.target != null) g.target!,
        if (g.name.isNotEmpty) g.name,
      ],
      Migration.other,
    }.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(m.source.label, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 4),
      Text(
          'Zo heten de vergaderingen in de bron. Kies per naam bij welk '
          'gremium ze komen, of laat ze achter.',
          style: TextStyle(color: om.muted)),
      const SizedBox(height: 8),
      for (final g in m.groups)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(g.name.isEmpty ? 'Zonder naam in de bron' : g.name,
                style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(
                [
                  g.meetings.length == 1
                      ? '1 vergadering'
                      : '${g.meetings.length} vergaderingen',
                  if (g.guessed > 0)
                    '${g.guessed} daarvan op grond van hun agenda',
                ].join(', '),
                style: TextStyle(color: om.muted, fontSize: 13)),
            const SizedBox(height: 8),
            DropdownButtonFormField<String?>(
              initialValue: g.target,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Naar'),
              items: [
                const DropdownMenuItem(
                    value: null, child: Text('Niet overzetten')),
                for (final n in names)
                  DropdownMenuItem(
                      value: n,
                      child: Text(here.contains(n) ? n : '$n (nieuw)',
                          overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (n) => setState(() => g.target = n),
            ),
          ]),
        ),
      const SizedBox(height: 8),
      Card(
        clipBehavior: Clip.antiAlias,
        child: SwitchListTile(
          title: const Text('Bestanden meenemen'),
          subtitle: const Text(
              'Zonder bestanden blijven de links naar het oude systeem staan. '
              'Die werken niet meer als dat stopt.'),
          value: m.withFiles,
          onChanged: (on) => setState(() => m.withFiles = on),
        ),
      ),
      const SizedBox(height: 12),
      Text(
          'Wat openbaar is, staat daarna meteen in de app voor iedereen met '
          'toegang. Besloten stukken zien alleen raad, college en griffie, '
          'geheime alleen de griffie.',
          style: TextStyle(color: om.muted)),
      const SizedBox(height: 16),
      Wrap(alignment: WrapAlignment.end, spacing: 12, runSpacing: 8, children: [
        TextButton(onPressed: widget.onBack, child: const Text('Terug')),
        FilledButton(
            onPressed: going == 0 ? null : m.run,
            child: Text(going == 1
                ? '1 vergadering overzetten'
                : '$going vergaderingen overzetten')),
      ]),
    ]);
  }
}

/// What arrived next to what the source has, and what needs a look.
class _Result extends StatelessWidget {
  const _Result(this.m, {required this.onAgain});
  final Migration m;
  final VoidCallback onAgain;

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    // The same finding on many documents is one line, with examples.
    final kinds = <(bool, String), List<MigrationProblem>>{};
    for (final p in m.problems) {
      (kinds[(p.serious, p.problem)] ??= []).add(p);
    }
    final sorted = kinds.entries.toList()
      ..sort((a, b) => a.key.$1 == b.key.$1
          ? b.value.length.compareTo(a.value.length)
          : a.key.$1
              ? -1
              : 1);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Icon(m.complete ? Icons.check_circle_outline : Icons.error_outline,
            color: m.complete ? om.done : om.warn),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
              m.stopped ??
                  (m.complete
                      ? 'Alles uit de bron staat in OpenMeeting.'
                      : 'Overgezet, maar niet alles klopt.'),
              style: Theme.of(context).textTheme.titleMedium),
        ),
      ]),
      const SizedBox(height: 4),
      Text(m.source.label, style: TextStyle(color: om.muted)),
      if (m.counts.isNotEmpty) ...[
        const SectionTitle('Geteld in OpenMeeting en in de bron'),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(children: [
              for (final MapEntry(:key, :value) in m.counts.entries)
                if (value.source > 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: MergeSemantics(
                      child: Row(children: [
                        Expanded(child: Text(key)),
                        Text('${value.here} van ${value.source}',
                            style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: value.here == value.source
                                    ? null
                                    : om.warn)),
                      ]),
                    ),
                  ),
            ]),
          ),
        ),
      ],
      for (final serious in [true, false])
        if (sorted.any((e) => e.key.$1 == serious)) ...[
          SectionTitle(serious ? 'Klopt niet' : 'Goed om te weten'),
          for (final MapEntry(:key, :value) in sorted)
            if (key.$1 == serious)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                title: Text(key.$2,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text([
                  for (final p in value.take(3)) '${p.what} (${p.meeting})',
                  if (value.length > 3) 'en nog ${value.length - 3}',
                ].join('\n')),
              ),
        ],
      const SizedBox(height: 8),
      Text(
          'De hele lijst sla je rechtsboven op. Hij kan namen van besloten '
          'stukken bevatten.',
          style: TextStyle(color: om.muted)),
      const SizedBox(height: 16),
      Wrap(alignment: WrapAlignment.end, spacing: 12, runSpacing: 8, children: [
        TextButton(onPressed: onAgain, child: const Text('Andere bron')),
        FilledButton(
            onPressed: m.run,
            child: Text(m.stopped == null ? 'Opnieuw ophalen' : 'Verder gaan')),
      ]),
    ]);
  }
}
