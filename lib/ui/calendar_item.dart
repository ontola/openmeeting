import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../data/council.dart';
import '../data/ics.dart';
import '../data/models.dart';
import 'common.dart';
import 'theme.dart';

String calendarKindLabel(CalendarKind k) => switch (k) {
      CalendarKind.vergadering => 'Vergadering',
      CalendarKind.aankondiging => 'Aankondiging',
      CalendarKind.evenement => 'Evenement',
    };

/// Puts [m] in my own calendar app, or takes it out.
Future<void> saveToCalendar(BuildContext context, Council c, Meeting m,
        {bool remove = false}) =>
    act(
        context,
        () => FilePicker.saveFile(
            dialogTitle: 'Agendabestand opslaan',
            fileName: remove ? 'afmelding.ics' : 'afspraak.ics',
            bytes: icsBytes(c, m, remove: remove)));

/// On a meeting or event: sign up when it is open for that, and put it in my
/// own calendar.
class CalendarActions extends StatelessWidget {
  const CalendarActions({super.key, required this.meeting});
  final Meeting meeting;

  Future<void> _sign(BuildContext context, bool on) async {
    final c = context.council;
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    try {
      await c.signUp(meeting.subject, on);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Dat lukte niet: $e')));
      return;
    }
    messenger.showSnackBar(SnackBar(
      // With an action it would stay until it is dismissed.
      persist: false,
      duration: const Duration(seconds: 10),
      content: Text(on ? 'Je bent aangemeld' : 'Je bent afgemeld'),
      action: SnackBarAction(
        label: on ? 'In eigen agenda' : 'Uit eigen agenda',
        onPressed: () {
          // Not [context]: the message outlives this page.
          if (nav.mounted) {
            saveToCalendar(nav.context, c, meeting, remove: !on);
          }
        },
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final open = c.canSignUp(meeting);
    final who = c.signedUp(meeting.subject);
    final mine = c.amSignedUp(meeting.subject);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (open && !mine)
          FilledButton.icon(
            icon: const Icon(Icons.how_to_reg_outlined, size: 18),
            label: const Text('Aanmelden'),
            onPressed: () => _sign(context, true),
          ),
        if (open && mine)
          OutlinedButton.icon(
            icon: const Icon(Icons.person_remove_outlined, size: 18),
            label: const Text('Afmelden'),
            onPressed: () => _sign(context, false),
          ),
        if (!c.isConcept(meeting.subject))
          OutlinedButton.icon(
            icon: const Icon(Icons.edit_calendar_outlined, size: 18),
            label: const Text('In eigen agenda'),
            onPressed: () => saveToCalendar(context, c, meeting),
          ),
      ]),
      if (meeting.signUp && !c.isConcept(meeting.subject))
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
              who.isEmpty
                  ? 'Nog niemand aangemeld.'
                  : '${who.length} aangemeld: '
                      '${who.map((m) => m.name).join(', ')}',
              style: TextStyle(color: context.om.muted)),
        ),
    ]);
  }
}
