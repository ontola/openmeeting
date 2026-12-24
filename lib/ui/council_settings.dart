import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/council.dart';
import '../data/models.dart';
import 'app.dart';
import 'common.dart';
import 'migration_screen.dart';
import 'picture.dart';
import 'theme.dart';
import 'zaak.dart';

/// The clerk's words to who opens the app, and where to learn more.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const WelcomeScreen());

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    return Scaffold(
      appBar: AppBar(title: const Text('Welkom')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Readable(
          width: 720,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (c.logo != null) ...[
              const CouncilMark(size: 64),
              const SizedBox(height: 16),
            ],
            Heading(Text(c.councilName,
                style: Theme.of(context).textTheme.headlineSmall)),
            const SizedBox(height: 12),
            SelectionArea(
                child: Text(c.welcomeText,
                    style: const TextStyle(fontSize: 16, height: 1.5))),
            if (c.learningUrl.isNotEmpty) ...[
              const SizedBox(height: 20),
              OutlinedButton.icon(
                icon: const Icon(Icons.school_outlined, size: 18),
                label: const Text('Leeromgeving'),
                onPressed: () => openLearning(c),
              ),
            ],
          ]),
        ),
      ]),
    );
  }
}

/// Opens the learning site in the browser.
Future<void> openLearning(Council c) =>
    launchUrl(Uri.parse(c.learningUrl), mode: LaunchMode.externalApplication);

/// What the clerk sets for everyone in the council.
class CouncilSettingsScreen extends StatefulWidget {
  const CouncilSettingsScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const CouncilSettingsScreen());

  @override
  State<CouncilSettingsScreen> createState() => _CouncilSettingsScreenState();
}

class _CouncilSettingsScreenState extends State<CouncilSettingsScreen> {
  late final _welcome =
      TextEditingController(text: context.council.welcomeText);
  late final _learning =
      TextEditingController(text: context.council.learningUrl);
  late bool _off = context.council.downloadsOff;
  late final _color = TextEditingController(
      text: switch (context.council.brandColor) {
    final c? => showBrandColor(c),
    null => '',
  });

  /// The logo as it will be saved; unchanged until one was picked or taken
  /// away.
  PickedFile? _logo;
  late bool _hasLogo = context.council.logo != null;
  bool _newLogo = false;

  @override
  void dispose() {
    _welcome.dispose();
    _learning.dispose();
    _color.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final nav = Navigator.of(context);
    await act(context, () async {
      final c = context.council;
      await c.setBrandColor(_color.text);
      if (_newLogo) await c.setLogo(_logo);
      await c.saveSettings(
          welcomeText: _welcome.text,
          learningUrl: _learning.text,
          downloadsOff: _off);
      nav.pop();
    });
  }

  Color? get _brand => switch (parseBrandColor(_color.text)) {
        final c? => Color(0xFF000000 | c),
        null => null,
      };

  Widget _swatch(BuildContext context) => Padding(
        padding: const EdgeInsets.all(12),
        child: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
              color: _brand == null
                  ? OmColors.light.seal
                  : readableBrand(_brand!, Theme.of(context).brightness),
              borderRadius: BorderRadius.circular(6)),
        ),
      );

  String _colorNote(BuildContext context) {
    final brand = _brand;
    if (brand == null) {
      return _color.text.trim().isEmpty
          ? 'Voor knoppen en links. Leeg is het rood van OpenMeeting.'
          : 'Schrijf de kleur als #1F6FA8.';
    }
    return readableBrand(brand, Brightness.light) == brand
        ? 'Voor knoppen en links.'
        : 'Voor knoppen en links. De app maakt deze kleur donkerder, anders '
            'is tekst slecht te lezen.';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Instellingen')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Readable(
            width: 560,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _welcome,
                    minLines: 4,
                    maxLines: 12,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                        labelText: 'Welkomsttekst', alignLabelWithHint: true),
                  ),
                  const SizedBox(height: 4),
                  Text('Staat boven de vergaderingen. Leeg laten kan ook.',
                      style: TextStyle(color: context.om.muted, fontSize: 13)),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _learning,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: const InputDecoration(
                        labelText: 'Leeromgeving', hintText: 'https://'),
                  ),
                  const SectionTitle('Huisstijl'),
                  PictureField(
                    label: 'Logo',
                    has: _hasLogo,
                    size: 512,
                    preview: SizedBox(
                      width: 72,
                      height: 48,
                      child: Center(
                          child: _newLogo && _logo != null
                              ? Image.memory(_logo!.bytes, fit: BoxFit.contain)
                              : _hasLogo
                                  ? const CouncilMark(size: 32)
                                  : Icon(Icons.image_outlined,
                                      color: context.om.muted)),
                    ),
                    onChanged: (f) => setState(() {
                      _logo = f;
                      _newLogo = true;
                      _hasLogo = f != null;
                    }),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _color,
                    autocorrect: false,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                        labelText: 'Hoofdkleur',
                        hintText: '#1F6FA8',
                        prefixIcon: _swatch(context)),
                  ),
                  const SizedBox(height: 4),
                  Text(_colorNote(context),
                      style: TextStyle(color: context.om.muted, fontSize: 13)),
                  const SectionTitle('Stukken'),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: SwitchListTile(
                      title: const Text('Stukken opslaan als bestand'),
                      subtitle: const Text(
                          'Staat dit uit, dan heeft alleen de griffie de knop. '
                          'Lezen in de app blijft kunnen, ook offline.'),
                      value: !_off,
                      onChanged: (on) => setState(() => _off = !on),
                    ),
                  ),
                  if (!kIsWeb) ...[
                    const SectionTitle('Koppelingen'),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        title: const Text('Zaaksysteem'),
                        subtitle: const Text(
                            'Stukken ophalen uit een zaak en terugzetten'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(context)
                            .push(ZaaksysteemScreen.route()),
                      ),
                    ),
                  ],
                  if (AppConfig.of(context).migration != null) ...[
                    const SectionTitle('Historie'),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        title: const Text('Overzetten uit een ander systeem'),
                        subtitle: const Text(
                            'Vergaderingen, stukken en stemmingen van vroeger'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () =>
                            Navigator.of(context).push(MigrationScreen.route()),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                        onPressed: _save, child: const Text('Bewaren')),
                  ),
                ]),
          ),
        ]),
      );
}
