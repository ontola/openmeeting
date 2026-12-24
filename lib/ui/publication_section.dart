import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/ods_feed.dart';
import 'common.dart';
import 'theme.dart';

/// Griffie: keeps the openbare agenda and stukken in a feed that
/// OpenBesluitvorming reads (ODS Open Raadsinformatie, event polling).
class PublicationSection extends StatefulWidget {
  const PublicationSection({super.key});

  @override
  State<PublicationSection> createState() => _PublicationSectionState();
}

class _PublicationSectionState extends State<PublicationSection> {
  final _code = TextEditingController();
  final _text = TextEditingController();
  final _contact = TextEditingController();
  String? _current;
  String? _url;
  bool _loaded = false;
  bool _busy = false;
  String? _status;

  Publication get _publication =>
      context.council.publication?.publication ??
      Publication(context.council, ping: pingOpenBesluitvorming);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) _load();
  }

  Future<void> _load() async {
    _loaded = true;
    final publication = _publication;
    final server = context.council.server;
    final code = await publication.organisatiecode();
    final page = await publication.page();
    final url = server == null ? null : await publication.serviceUrl(server);
    if (!mounted) return;
    setState(() {
      _current = code;
      _url = url;
      if (code != null) _code.text = code;
      _text.text = page.text;
      _contact.text = page.contact;
    });
  }

  Future<void> _start() => act(context, () async {
        final code = _code.text.trim().toLowerCase();
        if (!Ods.organisatiecode.hasMatch(code)) {
          throw 'een organisatiecode is bijvoorbeeld gm0342';
        }
        setState(() => _busy = true);
        try {
          await _publication.start(code);
          await _sync();
          await _load();
        } finally {
          if (mounted) setState(() => _busy = false);
        }
      });

  Future<void> _sync() async {
    final r = await _publication.sync(server: context.council.server);
    if (!mounted) return;
    setState(() => _status = r.changed
        ? 'Bijgewerkt: ${r.written} nieuw of gewijzigd, '
            '${r.withdrawn} ingetrokken.'
        : 'Alles was al bijgewerkt.');
  }

  Future<void> _savePage() => act(context, () async {
        setState(() => _busy = true);
        try {
          await _publication
              .setPage((text: _text.text, contact: _contact.text));
          if (mounted) {
            setState(() => _status = 'De publieke pagina is bijgewerkt.');
          }
        } on ArgumentError catch (e) {
          throw '${e.message}';
        } finally {
          if (mounted) setState(() => _busy = false);
        }
      });

  @override
  void dispose() {
    _code.dispose();
    _text.dispose();
    _contact.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: context.om.muted);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionTitle('Publiceren voor inwoners'),
      Text(
          'Openbare vergaderingen, agendapunten en stukken komen in een '
          'openbare lijst van wijzigingen. De publieke pagina van de gemeente '
          'en OpenBesluitvorming lezen die. Concepten, besloten en geheim gaan nooit '
          'mee. Wat niet meer openbaar is, wordt daar ingetrokken.',
          style: muted),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              controller: _code,
              decoration: const InputDecoration(
                  labelText: 'Organisatiecode',
                  helperText: 'CBS-code met voorvoegsel, zoals gm0342'),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton(
                  onPressed: _busy ? null : _start,
                  child: Text(_current == null
                      ? 'Publiceren starten'
                      : 'Code opslaan')),
              if (_current != null)
                OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => act(context, () async {
                              setState(() => _busy = true);
                              try {
                                await _sync();
                              } finally {
                                if (mounted) setState(() => _busy = false);
                              }
                            }),
                    child: const Text('Nu bijwerken')),
            ]),
            if (_status != null) ...[
              const SizedBox(height: 8),
              Text(_status!, style: muted),
            ],
            if (_current != null) ...[
              const SizedBox(height: 12),
              if (_url case final url?)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Adres van de openbare lijst'),
                  subtitle: SelectableText(url),
                  trailing: IconButton(
                      tooltip: 'Kopiëren',
                      icon: const Icon(Icons.copy),
                      onPressed: () =>
                          Clipboard.setData(ClipboardData(text: url))),
                )
              else
                Text(
                    'Deze app werkt nu zonder server. Zodra hij met een '
                    'server synct, staat hier het adres.',
                    style: muted),
              Text(
                  'Wijzigingen gaan vanzelf mee zolang de app bij de griffie '
                  'open is.',
                  style: muted),
              const Divider(height: 32),
              Text(
                  'Op de publieke pagina staan ook het logo en de hoofdkleur '
                  'uit de huisstijl.',
                  style: muted),
              const SizedBox(height: 12),
              TextField(
                controller: _text,
                minLines: 2,
                maxLines: 6,
                decoration: const InputDecoration(
                    labelText: 'Tekst voor inwoners',
                    helperText: 'Staat bovenaan de publieke pagina'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _contact,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                    labelText: 'E-mailadres voor vragen',
                    helperText: 'Zoals griffie@gemeente.nl'),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                    onPressed: _busy ? null : _savePage,
                    child: const Text('Pagina opslaan')),
              ),
            ],
          ]),
        ),
      ),
    ]);
  }
}
