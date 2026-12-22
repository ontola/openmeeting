import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/council.dart';
import 'common.dart';
import 'theme.dart';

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

  @override
  void dispose() {
    _welcome.dispose();
    _learning.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final nav = Navigator.of(context);
    await act(context, () async {
      await context.council.saveSettings(
          welcomeText: _welcome.text,
          learningUrl: _learning.text,
          downloadsOff: _off);
      nav.pop();
    });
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
                  const SizedBox(height: 16),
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
