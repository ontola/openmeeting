import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../data/council.dart';
import '../data/zgw.dart';
import '../zaaksysteem.dart';
import 'common.dart';
import 'theme.dart';

/// The way in from the documents of an agenda item to its case. Only there
/// once the clerk connected the case system.
class ZaakTile extends StatefulWidget {
  const ZaakTile({super.key, required this.item});
  final String item;

  @override
  State<ZaakTile> createState() => _ZaakTileState();
}

class _ZaakTileState extends State<ZaakTile> {
  bool _on = false;

  @override
  void initState() {
    super.initState();
    zaaksysteem.addListener(_read);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _read();
  }

  @override
  void dispose() {
    zaaksysteem.removeListener(_read);
    super.dispose();
  }

  Future<void> _read() async {
    if (kIsWeb) return;
    final on = await zaaksysteem.read(CouncilScope.read(context)) != null;
    if (mounted && on != _on) setState(() => _on = on);
  }

  @override
  Widget build(BuildContext context) {
    if (!_on) return const SizedBox.shrink();
    final om = context.om;
    final number = context.council.zaakNumber(widget.item);
    return ListTile(
      leading: Icon(Icons.folder_shared_outlined, color: om.seal),
      title: Text(number == null ? 'Zaak koppelen' : 'Zaak $number',
          style: TextStyle(color: om.seal, fontWeight: FontWeight.w700)),
      subtitle:
          number == null ? null : const Text('Stukken ophalen en terugzetten'),
      onTap: () => Navigator.of(context).push(ZaakScreen.route(widget.item)),
    );
  }
}

/// The case an agenda item belongs to: which one, its documents to fetch,
/// and what goes back.
class ZaakScreen extends StatefulWidget {
  const ZaakScreen({super.key, required this.item});
  final String item;

  static Route<void> route(String item) =>
      MaterialPageRoute(builder: (_) => ZaakScreen(item: item));

  @override
  State<ZaakScreen> createState() => _ZaakScreenState();
}

class _ZaakScreenState extends State<ZaakScreen> {
  final _number = TextEditingController();
  late final Council _c = CouncilScope.read(context);
  ZgwClient? _client;
  List<Zaak>? _found;
  Zaak? _zaak;
  List<ZaakDocument>? _there;
  int _hidden = 0;
  List<ZaakDocumentType> _types = const [];
  String? _type;

  /// The rows the clerk took out of the selection, by [_key].
  final _off = <String>{};
  bool _heldBack = true;

  /// What it is doing now, or null.
  String? _busy = 'Zaak laden';
  String? _error;
  String? _done;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  @override
  void dispose() {
    _client?.close();
    _number.dispose();
    super.dispose();
  }

  Future<void> _run(String what, Future<void> Function() work) async {
    setState(() {
      _busy = what;
      _error = _done = null;
    });
    String? error;
    try {
      await work();
    } catch (e) {
      error = e is ZgwException ? e.message : 'Dat lukte niet: $e';
    }
    if (mounted) {
      setState(() {
        _busy = null;
        _error = error;
      });
    }
  }

  void _step(String what) {
    if (mounted) setState(() => _busy = what);
  }

  Future<void> _open() => _run('Zaak laden', () async {
        final config = await zaaksysteem.read(_c);
        if (config == null) {
          throw const ZgwException(
              'Koppel eerst het zaaksysteem bij de instellingen.');
        }
        _client ??= zaaksysteem.client(_c, config);
        await _load();
      });

  Future<void> _load() async {
    final url = _c.zaakUrl(widget.item);
    if (url == null) return;
    final zaak = await _client!.zaak(url);
    final (there, hidden) = await _client!.documents(url);
    final types = await _client!.documentTypes(zaak.type);
    if (!mounted) return;
    setState(() {
      _zaak = zaak;
      _there = there;
      _hidden = hidden;
      _types = types;
      if (types.length == 1) _type = types.single.url;
    });
  }

  Future<void> _find() => _run('Zoeken', () async {
        final found = await _client!.find(_number.text);
        if (found.isEmpty) {
          throw ZgwException('Er is geen zaak ${_number.text.trim()}, of deze '
              'koppeling mag haar niet zien.');
        }
        if (mounted) setState(() => _found = found);
      });

  Future<void> _connect(Zaak zaak) => _run('Zaak laden', () async {
        await _c.setZaak(widget.item, zaak);
        await _load();
      });

  Future<void> _disconnect() => _run('Ontkoppelen', () async {
        await _c.setZaak(widget.item, null);
        if (!mounted) return;
        setState(() {
          _zaak = _there = _found = null;
          _off.clear();
        });
      });

  Future<void> _fetch(List<ZaakDocRow> rows) => _run('Ophalen', () async {
        final held = _heldBack && !_c.isConcept(widget.item);
        for (final (n, r) in rows.indexed) {
          _step('Ophalen: ${n + 1} van ${rows.length}');
          await _c.fetchFromZaak(_client!, widget.item, [r.there!],
              heldBack: held);
        }
        _done = rows.length == 1
            ? '${rows.single.name} is opgehaald.'
            : '${rows.length} stukken zijn opgehaald.';
      });

  Future<void> _send(List<ZaakDocRow> rows) => _run('Terugzetten', () async {
        try {
          for (final (n, r) in rows.indexed) {
            _step('Terugzetten: ${n + 1} van ${rows.length}');
            await _c.sendToZaak(_client!, widget.item, r.doc!,
                there: _there!, type: _type ?? '');
          }
          _done = rows.length == 1
              ? '${rows.single.name} staat in de zaak.'
              : '${rows.length} stukken staan in de zaak.';
        } finally {
          // Also after a failure: part of them may be there.
          await _load();
        }
      });

  static String _key(ZaakDocRow r) => r.doc?.subject ?? r.there!.url;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final item = c.item(widget.item);
    final there = _there;
    final rows = there == null || item == null
        ? const <ZaakDocRow>[]
        : c.zaakRows(widget.item, there);
    List<ZaakDocRow> of(Set<ZaakDocState> states) => [
          for (final r in rows)
            if (states.contains(r.state)) r
        ];
    final fetch =
        of({ZaakDocState.toFetch, ZaakDocState.newerThere, ZaakDocState.both});
    final send = of({ZaakDocState.toSend, ZaakDocState.toDescribe});
    final rest = of({ZaakDocState.same, ZaakDocState.stays});
    return Scaffold(
      appBar: AppBar(title: const Text('Zaaksysteem')),
      body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: [
            Readable(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (item != null)
                      Heading(Text(item.name,
                          style: Theme.of(context).textTheme.headlineSmall)),
                    const SizedBox(height: 12),
                    // What it does and how it went, said out loud (4.1.3).
                    Semantics(
                      container: true,
                      liveRegion: true,
                      child: _busy != null
                          ? Row(children: [
                              const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2)),
                              const SizedBox(width: 12),
                              Expanded(child: Text(_busy!)),
                            ])
                          : _error != null
                              ? Text(_error!,
                                  style: TextStyle(
                                      color:
                                          Theme.of(context).colorScheme.error))
                              : _done != null
                                  ? Text(_done!)
                                  : const SizedBox.shrink(),
                    ),
                    if (_busy == null &&
                        _error != null &&
                        c.zaakUrl(widget.item) != null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                            onPressed: _open,
                            child: const Text('Opnieuw proberen')),
                      ),
                    const SizedBox(height: 8),
                    if (c.zaakUrl(widget.item) == null)
                      ..._search(context)
                    else ...[
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.folder_shared_outlined),
                          title: Text('Zaak ${c.zaakNumber(widget.item)}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: (_zaak?.name ?? '').isEmpty
                              ? null
                              : Text(_zaak!.name),
                          trailing: IconButton(
                              tooltip: 'Zaak ontkoppelen',
                              icon: const Icon(Icons.link_off),
                              onPressed: _busy == null ? _disconnect : null),
                        ),
                      ),
                      if (_hidden > 0) ...[
                        const SizedBox(height: 8),
                        Text(
                            _hidden == 1
                                ? '1 stuk in de zaak mag deze koppeling niet lezen.'
                                : '$_hidden stukken in de zaak mag deze koppeling '
                                    'niet lezen.',
                            style: TextStyle(color: om.muted)),
                      ],
                      if (fetch.isNotEmpty) ...[
                        const SectionTitle('Ophalen uit de zaak'),
                        _rows(fetch),
                        if (!c.isConcept(widget.item) &&
                            fetch.any((r) => r.doc == null))
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Nog concept'),
                            subtitle: const Text(
                                'De vergadering is al gepubliceerd. Zo ziet '
                                'alleen de griffie de nieuwe stukken.'),
                            value: _heldBack,
                            onChanged: (v) => setState(() => _heldBack = v),
                          ),
                        const SizedBox(height: 8),
                        _button(
                            'Ophalen', Icons.download_outlined, fetch, _fetch),
                      ],
                      if (send.isNotEmpty) ...[
                        const SectionTitle('Terugzetten naar de zaak'),
                        Text(
                            'Bij elk stuk komt in de zaak te staan bij welke '
                            'vergadering en welk agendapunt het hoort, en wat '
                            'er is besloten.',
                            style: TextStyle(color: om.muted)),
                        const SizedBox(height: 8),
                        _rows(send),
                        if (_isNew(send)) ...[
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _type,
                            decoration: InputDecoration(
                                labelText: 'Soort in de zaak',
                                helperText: _types.isEmpty
                                    ? 'Dit zaaktype heeft geen soorten stukken.'
                                    : null),
                            items: [
                              for (final t in _types)
                                DropdownMenuItem(
                                    value: t.url, child: Text(t.name)),
                            ],
                            onChanged: (t) => setState(() => _type = t),
                          ),
                        ],
                        const SizedBox(height: 8),
                        _button(
                            'Terugzetten', Icons.upload_outlined, send, _send,
                            ready: _type != null || !_isNew(send)),
                      ],
                      if (rest.isNotEmpty) ...[
                        const SectionTitle('Niets te doen'),
                        Card(
                          clipBehavior: Clip.antiAlias,
                          child: Column(children: [
                            for (final (n, r) in rest.indexed) ...[
                              if (n > 0) const Divider(),
                              ListTile(
                                title: Text(r.name),
                                subtitle: Text(_state(r)),
                              ),
                            ],
                          ]),
                        ),
                      ],
                      if (there != null && rows.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 16),
                          child: Text('Er staan nog geen stukken in de zaak of '
                              'bij het agendapunt.'),
                        ),
                    ],
                  ]),
            ),
          ]),
    );
  }

  /// Whether one of the chosen [send] is not in the case system yet, and
  /// needs a kind there.
  bool _isNew(List<ZaakDocRow> send) =>
      _chosen(send).any((r) => r.there == null && !_c.inZaaksysteem(r.doc!));

  List<ZaakDocRow> _chosen(List<ZaakDocRow> rows) => [
        for (final r in rows)
          if (!_off.contains(_key(r))) r
      ];

  List<Widget> _search(BuildContext context) => [
        TextField(
          controller: _number,
          autocorrect: false,
          textInputAction: TextInputAction.search,
          onChanged: (_) => setState(() {}),
          onSubmitted: (v) {
            if (_client != null && _busy == null && v.trim().isNotEmpty) {
              _find();
            }
          },
          decoration: const InputDecoration(
              labelText: 'Zaaknummer', hintText: 'Z2027-00123'),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            onPressed:
                _client == null || _busy != null || _number.text.trim().isEmpty
                    ? null
                    : _find,
            child: const Text('Zoeken'),
          ),
        ),
        for (final z in _found ?? const <Zaak>[])
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              title: Text(z.name.isEmpty ? 'Zaak ${z.number}' : z.name,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(z.number),
              trailing: const Text('Koppelen'),
              onTap: _busy == null ? () => _connect(z) : null,
            ),
          ),
      ];

  Widget _rows(List<ZaakDocRow> rows) => Card(
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          for (final (n, r) in rows.indexed) ...[
            if (n > 0) const Divider(),
            CheckboxListTile(
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(r.name,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(_state(r)),
              value: !_off.contains(_key(r)),
              onChanged: _busy != null
                  ? null
                  : (on) => setState(() =>
                      on ?? false ? _off.remove(_key(r)) : _off.add(_key(r))),
            ),
          ],
        ]),
      );

  Widget _button(String label, IconData icon, List<ZaakDocRow> rows,
      Future<void> Function(List<ZaakDocRow>) run,
      {bool ready = true}) {
    final chosen = _chosen(rows);
    return Align(
      alignment: Alignment.centerRight,
      child: FilledButton.icon(
        icon: Icon(icon),
        label: Text('$label (${chosen.length})'),
        onPressed: _busy != null || chosen.isEmpty || !ready
            ? null
            : () => run(chosen),
      ),
    );
  }

  String _state(ZaakDocRow r) {
    final d = r.there;
    return switch (r.state) {
      ZaakDocState.toFetch => [
          if (d!.mimetype.isNotEmpty || d.filename.isNotEmpty)
            fileKindLabel(d.mimetype, d.filename),
          if (d.size > 0) fmtSize(d.size),
          secrecyLabel(d.secrecy),
        ].join(' · '),
      ZaakDocState.newerThere => 'Nieuwe versie in de zaak',
      ZaakDocState.both => 'Hier en in de zaak gewijzigd. Ophalen zet de '
          'versie uit de zaak erop; die van hier blijft als vorige bewaard.',
      ZaakDocState.toSend =>
        d == null ? 'Nog niet in de zaak' : 'Hier is een nieuwe versie',
      ZaakDocState.toDescribe =>
        'Staat in de zaak, nog zonder deze vergadering of dit besluit',
      ZaakDocState.same => 'Gelijk aan de zaak',
      ZaakDocState.stays => r.blocked!,
    };
  }
}

/// Where the case system is, and the key to it.
class ZaaksysteemScreen extends StatefulWidget {
  const ZaaksysteemScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const ZaaksysteemScreen());

  @override
  State<ZaaksysteemScreen> createState() => _ZaaksysteemScreenState();
}

class _ZaaksysteemScreenState extends State<ZaaksysteemScreen> {
  final _zaken = TextEditingController();
  final _documenten = TextEditingController();
  final _catalogi = TextEditingController();
  final _clientId = TextEditingController();
  final _secret = TextEditingController();
  final _rsin = TextEditingController();
  bool _had = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _read());
  }

  Future<void> _read() async {
    final config = await zaaksysteem.read(CouncilScope.read(context));
    if (config == null || !mounted) return;
    setState(() {
      _had = true;
      _zaken.text = '${config.zaken}';
      _documenten.text = '${config.documenten}';
      _catalogi.text = '${config.catalogi}';
      _clientId.text = config.clientId;
      _secret.text = config.secret;
      _rsin.text = config.rsin;
    });
  }

  @override
  void dispose() {
    for (final f in [
      _zaken, _documenten, _catalogi, _clientId, _secret, _rsin //
    ]) {
      f.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final c = CouncilScope.read(context);
    final nav = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    ZgwClient? client;
    try {
      final config = ZgwConfig.of(
          zaken: _zaken.text,
          documenten: _documenten.text,
          catalogi: _catalogi.text,
          clientId: _clientId.text,
          secret: _secret.text,
          rsin: _rsin.text);
      client = zaaksysteem.client(c, config);
      await client.check();
      await zaaksysteem.save(c, config);
      if (mounted) nav.pop();
    } catch (e) {
      if (mounted) {
        setState(() =>
            _error = e is ZgwException ? e.message : 'Dat lukte niet: $e');
      }
    } finally {
      client?.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    Widget field(TextEditingController at, String label,
            {String? helper, bool url = false, bool secret = false}) =>
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: TextField(
            controller: at,
            autocorrect: false,
            enableSuggestions: false,
            obscureText: secret,
            keyboardType: url ? TextInputType.url : null,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
                labelText: label,
                hintText: url ? 'https://' : null,
                helperText: helper,
                helperMaxLines: 4),
          ),
        );
    final ready = [_zaken, _clientId, _secret, _rsin]
        .every((f) => f.text.trim().isNotEmpty);
    return Scaffold(
      appBar: AppBar(title: const Text('Zaaksysteem')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Readable(
          width: 560,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(
                'Voor een zaaksysteem met de ZGW-API\'s. De beheerder van het '
                'zaaksysteem geeft je deze gegevens. Ze blijven op dit '
                'apparaat; een andere griffier vult ze zelf in.',
                style: TextStyle(color: om.muted)),
            field(_zaken, 'Adres van de Zaken API', url: true),
            field(_documenten, 'Adres van de Documenten API',
                url: true,
                helper: 'Leeg: hetzelfde adres met documenten in plaats van '
                    'zaken'),
            field(_catalogi, 'Adres van de Catalogi API',
                url: true,
                helper:
                    'Leeg: hetzelfde adres met catalogi in plaats van zaken'),
            field(_clientId, 'Client-ID'),
            field(_secret, 'Geheime sleutel', secret: true),
            field(_rsin, 'RSIN van de gemeente',
                helper: 'Negen cijfers, komt bij elk stuk dat je terugzet'),
            const SizedBox(height: 16),
            Semantics(
              container: true,
              liveRegion: true,
              child: _busy
                  ? const Text('Verbinding proberen')
                  : _error != null
                      ? Text(_error!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error))
                      : const SizedBox.shrink(),
            ),
            const SizedBox(height: 12),
            Wrap(alignment: WrapAlignment.end, spacing: 12, children: [
              if (_had)
                TextButton(
                    onPressed: _busy
                        ? null
                        : () async {
                            final nav = Navigator.of(context);
                            await zaaksysteem.clear(CouncilScope.read(context));
                            if (mounted) nav.pop();
                          },
                    child: const Text('Koppeling verwijderen')),
              FilledButton(
                  onPressed: _busy || !ready ? null : _save,
                  child: const Text('Proberen en bewaren')),
            ]),
          ]),
        ),
      ]),
    );
  }
}
