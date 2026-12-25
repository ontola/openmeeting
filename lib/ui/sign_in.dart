import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart' show OmMark;
import 'theme.dart';

/// Signing in: with the account, or with the secret key of a device.
class SignInPage extends StatefulWidget {
  const SignInPage(
      {super.key,
      required this.account,
      required this.withAccount,
      required this.withSecret,
      required this.onDone,
      this.host});

  /// How people know the account service.
  final String account;

  /// Both return who signed in, or null when they stopped.
  final Future<String?> Function(BuildContext context) withAccount;
  final Future<String?> Function(String secret) withSecret;
  final VoidCallback onDone;

  /// The server of the council the page was opened for.
  final String? host;

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final _secret = TextEditingController();
  bool _asksSecret = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _secret.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() signIn) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (await signIn() != null) return widget.onDone();
    } catch (e) {
      debugPrint('[openmeeting] sign in: $e');
      _error = 'Inloggen lukte niet. Probeer het opnieuw.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _withSecret() {
    if (_secret.text.trim().isEmpty) return;
    unawaited(_run(() => widget.withSecret(_secret.text)));
  }

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Center(child: OmMark(size: 64)),
                const SizedBox(height: 16),
                Semantics(
                    header: true,
                    child: Text('Inloggen bij OpenMeeting',
                        textAlign: TextAlign.center,
                        style: style.headlineSmall)),
                if (widget.host case final host?) ...[
                  const SizedBox(height: 4),
                  Text('Daarna opent je gemeente op $host.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.om.muted)),
                ],
                const SizedBox(height: 24),
                FilledButton(
                    onPressed: _busy
                        ? null
                        : () => _run(() => widget.withAccount(context)),
                    child: Text('Inloggen met ${widget.account}')),
                const SizedBox(height: 8),
                if (!_asksSecret)
                  TextButton(
                      onPressed: () => setState(() => _asksSecret = true),
                      child: const Text('Inloggen met een geheime sleutel'))
                else ...[
                  TextField(
                      controller: _secret,
                      autofocus: true,
                      obscureText: true,
                      enabled: !_busy,
                      onSubmitted: (_) => _withSecret(),
                      decoration: const InputDecoration(
                          labelText: 'Geheime sleutel',
                          helperText: 'Je vindt hem in de app, onder Account',
                          helperMaxLines: 2)),
                  const SizedBox(height: 8),
                  OutlinedButton(
                      onPressed: _busy ? null : _withSecret,
                      child: const Text('Inloggen')),
                ],
                if (_error case final error?)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Semantics(
                        liveRegion: true,
                        child: Text(error,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error))),
                  ),
              ]),
        ),
      ),
    );
  }
}

/// Signed in, but no council known in this browser yet.
class FindCouncil extends StatefulWidget {
  const FindCouncil(
      {super.key,
      required this.account,
      required this.onGiven,
      required this.onTry});
  final Widget account;
  final void Function(String text) onGiven;

  /// Opens a made-up council, for who has no invite.
  final VoidCallback onTry;

  @override
  State<FindCouncil> createState() => _FindCouncilState();
}

class _FindCouncilState extends State<FindCouncil> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _go() {
    if (_text.text.trim().isNotEmpty) widget.onGiven(_text.text);
  }

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(children: [
                    Expanded(
                        child: Semantics(
                            header: true,
                            child: Text('Je gemeente openen',
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineSmall))),
                    widget.account,
                  ]),
                  const SizedBox(height: 8),
                  const Text(
                      'Plak de uitnodiging van de griffie. Gebruik je de app al '
                      'met dit account, dan is het adres van de server genoeg.'),
                  const SizedBox(height: 16),
                  TextField(
                      controller: _text,
                      autofocus: true,
                      onSubmitted: (_) => _go(),
                      decoration: const InputDecoration(
                          labelText: 'Uitnodiging of adres van de server')),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: _go, child: const Text('Openen')),
                  const SizedBox(height: 32),
                  Semantics(
                      header: true,
                      child: Text('Nog geen uitnodiging?',
                          style: Theme.of(context).textTheme.titleMedium)),
                  const SizedBox(height: 4),
                  const Text(
                      'Kijk rond in een fictieve gemeente. Wat je daar '
                      'verandert, wordt niet bewaard. Heb je een eigen server, '
                      'vul dan hierboven het adres in om er een testgemeente op '
                      'te zetten.'),
                  const SizedBox(height: 12),
                  OutlinedButton(
                      onPressed: widget.onTry,
                      child: const Text('Testgemeente bekijken')),
                ]),
          ),
        ),
      );
}

/// The test council is on the server: the link to find it again, in another
/// browser or after signing out.
class CouncilMade extends StatelessWidget {
  const CouncilMade({super.key, required this.address, required this.onOpen});
  final String address;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                      header: true,
                      child: Text('Je testgemeente staat klaar',
                          style: Theme.of(context).textTheme.headlineSmall)),
                  const SizedBox(height: 8),
                  const Text(
                      'Bewaar deze link. Hiermee open je de testgemeente ook in '
                      'een andere browser, of nadat je bent uitgelogd. De link '
                      'werkt alleen met jouw account.'),
                  const SizedBox(height: 12),
                  Text(address,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: context.om.muted)),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                      onPressed: () =>
                          Clipboard.setData(ClipboardData(text: address)),
                      icon: const Icon(Icons.copy),
                      label: const Text('Link kopiëren')),
                  const SizedBox(height: 8),
                  FilledButton(
                      onPressed: onOpen,
                      child: const Text('Testgemeente openen')),
                ]),
          ),
        ),
      );
}
