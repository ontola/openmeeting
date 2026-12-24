import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/own_calendar.dart';
import 'common.dart';
import 'theme.dart';

/// My meetings in my own calendar app: on or off, and how to subscribe.
class OwnCalendarScreen extends StatefulWidget {
  const OwnCalendarScreen({super.key, required this.calendar});
  final OwnCalendar calendar;

  static Route<void> route(OwnCalendar c) =>
      MaterialPageRoute(builder: (_) => OwnCalendarScreen(calendar: c));

  @override
  State<OwnCalendarScreen> createState() => _OwnCalendarScreenState();
}

class _OwnCalendarScreenState extends State<OwnCalendarScreen> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // Not while building: it tells its listeners at once.
    scheduleMicrotask(widget.calendar.check);
  }

  Future<void> _do(Future<void> Function() run) async {
    setState(() => _busy = true);
    try {
      await act(context, run);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    unawaited(widget.calendar.check());
  }

  Future<void> _renew() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Nieuwe link maken?'),
        content: const Text(
            'De oude link werkt dan niet meer. Agenda-apps die hem gebruiken, moet je opnieuw abonneren.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuleren')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Nieuwe link')),
        ],
      ),
    );
    if (sure == true && mounted) await _do(widget.calendar.renew);
  }

  Future<void> _copy(String link) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: link));
    messenger.showSnackBar(const SnackBar(content: Text('Link gekopieerd')));
  }

  @override
  Widget build(BuildContext context) {
    final cal = widget.calendar;
    final om = context.om;
    final phone = defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    // Android has no app that takes a subscription from a link.
    final opens = defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.linux;
    Widget note(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Text(text, style: TextStyle(color: om.muted)),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Eigen agenda')),
      body: ListenableBuilder(
        listenable: cal,
        builder: (context, _) {
          if (!cal.possible) {
            return const Readable(
              child: ListTile(
                leading: Icon(Icons.info_outline),
                title: Text('Dit kan nog niet met jouw account'),
                subtitle: Text(
                    'Je account is van een ouder type en heeft geen eigen ruimte waar je agenda veilig in kan staan. Je kunt een vergadering wel los in je agenda zetten, en meldingen blijven werken.'),
              ),
            );
          }
          final link = cal.link;
          final webcal = link?.replaceFirst(RegExp('^https?:'), 'webcal:');
          return Readable(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                SwitchListTile(
                  title: const Text('Mijn vergaderingen in mijn eigen agenda'),
                  subtitle: const Text(
                      'Verplaatst, afgelast of nieuw: je agenda-app neemt het vanzelf over.'),
                  value: cal.on,
                  onChanged: _busy ? null : (on) => _do(() => cal.turn(on)),
                ),
                if (link != null) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Wrap(spacing: 8, runSpacing: 8, children: [
                      if (opens)
                        FilledButton.icon(
                          icon: const Icon(Icons.event_available_outlined,
                              size: 18),
                          label: const Text('Openen in agenda-app'),
                          onPressed: () => act(
                              context,
                              () => launchUrl(Uri.parse(webcal!),
                                  mode: LaunchMode.externalApplication)),
                        ),
                      if (!phone)
                        OutlinedButton.icon(
                          icon: const Icon(Icons.open_in_new, size: 18),
                          label: const Text('Google Agenda'),
                          onPressed: () => act(
                              context,
                              () => launchUrl(
                                  Uri.https('calendar.google.com',
                                      '/calendar/r', {'cid': webcal!}),
                                  mode: LaunchMode.externalApplication)),
                        ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.copy_outlined, size: 18),
                        label: const Text('Link kopiëren'),
                        onPressed: () => _copy(link),
                      ),
                    ]),
                  ),
                  if (cal.state != CalendarLink.works)
                    Semantics(
                      liveRegion: true,
                      child: ListTile(
                        leading: cal.state == CalendarLink.checking
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2))
                            : Icon(Icons.error_outline, color: om.live),
                        title: Text(cal.state == CalendarLink.checking
                            ? 'Kijken of de link werkt'
                            : 'De link werkt nog niet'),
                        subtitle: cal.state == CalendarLink.checking
                            ? null
                            : const Text(
                                'De server geeft je agenda nog niet door. Controleer je verbinding en probeer het opnieuw.'),
                        trailing: cal.state == CalendarLink.checking
                            ? null
                            : TextButton(
                                onPressed: cal.check,
                                child: const Text('Opnieuw')),
                      ),
                    ),
                  note(
                      'Google Agenda en Outlook: voeg op een computer een agenda toe via een link (Google: Via URL, Outlook: Abonneren via internet) en plak de link. Daarna staat hij ook op je telefoon.'),
                  note(
                      'Hoe snel een wijziging er staat, bepaalt je agenda-app. Bij Google en Outlook kan dat een dag duren. Een melding in OpenMeeting is sneller.'),
                  note(
                      'Besloten en geheime bijeenkomsten staan erin zonder naam, plaats en tekst. Wie de link heeft, kan je agenda lezen: deel hem niet.'),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: TextButton(
                          onPressed: _busy ? null : _renew,
                          child: const Text('Nieuwe link maken')),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
