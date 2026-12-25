import 'package:flutter/material.dart';

import '../reporting.dart';
import 'theme.dart';

/// Sends a feedback message; replaced in tests.
typedef FeedbackSender = Future<void> Function(
    {required String message,
    String? email,
    required FeedbackContext context});

/// Opens the feedback dialog for [screen], the tab or page it was opened on.
Future<void> showFeedback(BuildContext context, {required String screen}) async {
  final info = await FeedbackContext.current(screen);
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) => FeedbackDialog(context: info),
  );
}

/// The button that opens [showFeedback], in the header and the side rail.
class FeedbackButton extends StatelessWidget {
  const FeedbackButton({super.key, required this.screen});
  final String screen;
  @override
  Widget build(BuildContext context) => IconButton(
        key: const Key('feedback-button'),
        tooltip: 'Feedback geven',
        icon: const Icon(Icons.feedback_outlined),
        onPressed: () => showFeedback(context, screen: screen),
      );
}

/// A free message and an optional reply address, sent to the OpenMeeting
/// team. Shows what goes along with it, and nothing else does.
class FeedbackDialog extends StatefulWidget {
  const FeedbackDialog(
      {super.key,
      required this.context,
      this.send = sendFeedback,
      this.enabled});
  final FeedbackContext context;
  final FeedbackSender send;

  /// Whether this build can send; defaults to [reportingOn].
  final bool? enabled;

  @override
  State<FeedbackDialog> createState() => _FeedbackDialogState();
}

class _FeedbackDialogState extends State<FeedbackDialog> {
  final _message = TextEditingController();
  final _email = TextEditingController();
  bool _sending = false;
  bool _sent = false;
  bool _failed = false;
  bool _badEmail = false;

  bool get _canSend => widget.enabled ?? reportingOn;

  @override
  void dispose() {
    _message.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final email = _email.text.trim();
    if (email.isNotEmpty && !RegExp(r'^\S+@\S+\.\S+$').hasMatch(email)) {
      setState(() => _badEmail = true);
      return;
    }
    setState(() {
      _badEmail = false;
      _sending = true;
      _failed = false;
    });
    try {
      await widget.send(
          message: _message.text.trim(),
          email: email.isEmpty ? null : email,
          context: widget.context);
      if (mounted) setState(() => _sent = true);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    final muted = TextStyle(color: om.muted, fontSize: 13);
    return AlertDialog(
      title: const Text('Feedback geven'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: _sent
              ? const Text('Bedankt, we hebben je bericht ontvangen.',
                  key: Key('feedback-sent'))
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Iets dat niet werkt, of een idee? Schrijf '
                        'het hier. Zet er geen vertrouwelijke stukken of '
                        'namen in.'),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('feedback-message'),
                      controller: _message,
                      enabled: !_sending && _canSend,
                      autofocus: true,
                      minLines: 4,
                      maxLines: 8,
                      maxLength: 5000,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                          labelText: 'Bericht', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const Key('feedback-email'),
                      controller: _email,
                      enabled: !_sending && _canSend,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      decoration: InputDecoration(
                          labelText: 'E-mailadres voor een antwoord (niet '
                              'verplicht)',
                          errorText:
                              _badEmail ? 'Vul een geldig e-mailadres in' : null,
                          border: const OutlineInputBorder()),
                    ),
                    const SizedBox(height: 12),
                    Text('Dit sturen we mee:', style: muted),
                    for (final (label, value) in widget.context.lines)
                      Text('$label: $value',
                          key: Key('feedback-context-$label'), style: muted),
                    if (!_canSend)
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: Text(
                            'Deze versie kan geen feedback versturen. Mail '
                            'ons op info@ontola.io.',
                            key: Key('feedback-unavailable')),
                      ),
                    if (_failed)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                            'Versturen is niet gelukt. Je tekst staat er nog; '
                            'probeer het opnieuw.',
                            key: const Key('feedback-failed'),
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error)),
                      ),
                  ],
                ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('feedback-close'),
          onPressed: _sending ? null : () => Navigator.pop(context),
          child: Text(_sent ? 'Sluiten' : 'Annuleren'),
        ),
        if (!_sent)
          FilledButton(
            key: const Key('feedback-send'),
            onPressed: _sending || !_canSend || _message.text.trim().isEmpty
                ? null
                : _send,
            child: Text(_sending ? 'Versturen…' : 'Versturen'),
          ),
      ],
    );
  }
}
