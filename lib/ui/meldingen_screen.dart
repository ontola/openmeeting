import 'package:atomic_sync/atomic_sync.dart' show EmailFrequency, InboxItem;
import 'package:flutter/material.dart';

import '../data/meldingen.dart';
import '../data/council.dart';
import '../data/models.dart';
import 'common.dart';
import 'remarks.dart' show routeFor, titleOf;
import 'theme.dart';

/// Notifications: the list in "Voor jou", the settings, and sending an
/// attendering. The server decides who is told; see `data/meldingen.dart`.

/// The notifications of the Inbox, newest first, unread in bold.
class MeldingenList extends StatelessWidget {
  const MeldingenList({super.key, required this.meldingen, this.max});
  final Meldingen meldingen;
  final int? max;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: meldingen,
      builder: (context, _) {
        final items = meldingen.items;
        final shown = max == null ? items : items.take(max!).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final i in shown) MeldingTile(item: i, of: meldingen)
          ],
        );
      },
    );
  }
}

/// One notification: what happened to what, and when.
class MeldingTile extends StatelessWidget {
  const MeldingTile({super.key, required this.item, required this.of});
  final InboxItem item;
  final Meldingen of;

  IconData get _icon => switch (item.kind) {
        'announcement' => item.actionRequired
            ? Icons.assignment_late_outlined
            : Icons.campaign_outlined,
        'created' => Icons.fiber_new_outlined,
        _ => Icons.update,
      };

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    final c = context.council;
    final about = item.about;
    final what = about == null ? '' : titleOf(context, about);
    final actor = c.memberByAgent(item.actor);
    final label = switch (item.kind) {
      'announcement' => item.actionRequired ? 'Actie nodig' : 'Attendering',
      'created' => 'Nieuw',
      _ => changeLabel(item) ?? 'Gewijzigd',
    };
    final title = item.kind == 'announcement'
        // The server puts "Actie nodig: " before the subject, for mail; here
        // the label says it.
        ? item.title.replaceFirst(RegExp(r'^(Actie nodig|Action needed): '), '')
        : what.isEmpty
            ? item.title
            : what;
    final sub = [
      label,
      if (actor != null) actor.name,
      if (item.kind == 'announcement' && what.isNotEmpty) what,
      if (item.count > 1) '${item.count}×',
      fmtShortDay(item.at),
    ].join(' · ');
    return Semantics(
      label: item.read ? null : 'Ongelezen',
      child: ListTile(
        leading: Icon(_icon,
            color: item.actionRequired
                ? om.seal
                : (item.read ? om.muted : om.ink)),
        title: Text(title,
            maxLines: context.lines(2),
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontWeight: item.read ? FontWeight.w400 : FontWeight.w700)),
        subtitle: Text(
          item.kind == 'announcement' && item.body.isNotEmpty
              ? '$sub\n${item.body.split('\n\n').first}'
              : sub,
          maxLines: context.lines(3),
          overflow: TextOverflow.ellipsis,
        ),
        isThreeLine: item.kind == 'announcement' && item.body.isNotEmpty,
        onTap: () async {
          final nav = Navigator.of(context);
          final route = about == null ? null : routeFor(context, about);
          await of.markRead(item);
          if (route != null) await nav.push(route);
        },
        tileColor: Colors.transparent,
      ),
    );
  }
}

/// The member's choices: what to hear about, and where.
class MeldingenSettingsScreen extends StatefulWidget {
  const MeldingenSettingsScreen({super.key, required this.meldingen});
  final Meldingen meldingen;

  static Route<void> route(Meldingen m) =>
      MaterialPageRoute(builder: (_) => MeldingenSettingsScreen(meldingen: m));

  @override
  State<MeldingenSettingsScreen> createState() =>
      _MeldingenSettingsScreenState();
}

class _MeldingenSettingsScreenState extends State<MeldingenSettingsScreen> {
  late final _email = TextEditingController(text: widget.meldingen.email ?? '');
  late EmailFrequency _frequency = widget.meldingen.frequency;
  bool _saving = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _saveMail() async {
    setState(() => _saving = true);
    try {
      await widget.meldingen.setEmail(_email.text, _frequency);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.meldingen;
    final om = context.om;
    return Scaffold(
      appBar: AppBar(title: const Text('Meldingen')),
      body: ListenableBuilder(
        listenable: m,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            const _Heading('Waarover'),
            for (final t in Topic.values)
              SwitchListTile(
                title: Text(t.label),
                subtitle: Text(t.explain),
                value: m.topics.contains(t),
                onChanged: (on) => m.setTopic(t, on),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Text(
                  'Attenderingen van de griffie krijg je altijd. Je krijgt alleen '
                  'meldingen over wat je mag lezen, en niet over je eigen wijzigingen.',
                  style: TextStyle(color: om.muted)),
            ),
            const _Heading('Per e-mail'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: PickOne<EmailFrequency>(
                options: const [
                  (EmailFrequency.instant, 'Direct', null),
                  (EmailFrequency.daily, 'Dagelijks', null),
                  (EmailFrequency.off, 'Uit', null),
                ],
                selected: _frequency,
                onPick: (f) {
                  setState(() => _frequency = f);
                  _saveMail();
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: TextField(
                controller: _email,
                enabled: _frequency != EmailFrequency.off,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: InputDecoration(
                  labelText: 'E-mailadres',
                  helperText:
                      'Leeg: het adres van je account. Dagelijks: één mail om 7 uur met wat je nog niet las.',
                  helperMaxLines: 3,
                  suffixIcon: _saving
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2)))
                      : null,
                ),
                onSubmitted: (_) => _saveMail(),
                onTapOutside: (_) {
                  if (_email.text.trim() != (m.email ?? '')) _saveMail();
                },
              ),
            ),
            const SizedBox(height: 16),
            const _Heading('Op dit apparaat'),
            ValueListenableBuilder(
              valueListenable: m.pushInfo,
              builder: (context, info, _) => Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Text(
                    [
                      'Nieuwe meldingen staan onder Voor jou, en verschijnen als '
                          'bericht zolang de app open is.',
                      if (info != null) info,
                    ].join(' '),
                    style: TextStyle(color: om.muted)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Heading(Text(text,
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(color: context.om.muted))),
      );
}

/// Opens the sheet to send an attendering about [about].
Future<void> showAttenderen(BuildContext context,
    {required String about, required String title}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => AttenderenSheet(about: about, title: title),
  );
}

/// The clerk tells chosen members about something: the whole council, a
/// gremium, a fractie, or people one by one. "Actie nodig" marks that they
/// have to do something.
class AttenderenSheet extends StatefulWidget {
  const AttenderenSheet({super.key, required this.about, required this.title});
  final String about;
  final String title;

  @override
  State<AttenderenSheet> createState() => _AttenderenSheetState();
}

class _AttenderenSheetState extends State<AttenderenSheet> {
  late final _title = TextEditingController(text: widget.title);
  final _body = TextEditingController();
  final _chosen = <String>{};
  bool _action = false;
  bool _sending = false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  void _toggleAll(Iterable<String> cards) {
    setState(() {
      if (cards.every(_chosen.contains)) {
        _chosen.removeAll(cards);
      } else {
        _chosen.addAll(cards);
      }
    });
  }

  Future<void> _send() async {
    final c = context.council;
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    setState(() => _sending = true);
    try {
      await c.sendAttendering(
          about: widget.about,
          title: _title.text.trim().isEmpty ? widget.title : _title.text.trim(),
          cards: _chosen,
          body: _body.text,
          actionRequired: _action);
      nav.pop();
      messenger.showSnackBar(SnackBar(
          content: Text(
              'Attendering verstuurd naar ${_chosen.length} ${_chosen.length == 1 ? 'persoon' : 'personen'}')));
    } catch (e) {
      if (mounted) setState(() => _sending = false);
      messenger.showSnackBar(SnackBar(content: Text('Niet verstuurd: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final people = c.reachable;
    final cards = {for (final m in people) m.subject};
    final byParty = <String, List<Member>>{};
    for (final m in people) {
      if (m.party.isNotEmpty) byParty.putIfAbsent(m.party, () => []).add(m);
    }
    final groups = <(String, Iterable<String>)>[
      ('Iedereen', cards),
      if (c.meeting(widget.about) case final m?)
        if (c.participants(m).any((p) => cards.contains(p.subject)))
          (
            'Deelnemers',
            [
              for (final p in c.participants(m))
                if (cards.contains(p.subject)) p.subject
            ]
          ),
      for (final g in c.gremia)
        if (g.members.any(cards.contains))
          (g.name, g.members.where(cards.contains)),
      for (final e in byParty.entries) (e.key, e.value.map((m) => m.subject)),
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        builder: (context, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Heading(Text('Attendering sturen',
                style: Theme.of(context).textTheme.titleLarge)),
            const SizedBox(height: 12),
            TextField(
                controller: _title,
                decoration: const InputDecoration(labelText: 'Onderwerp')),
            const SizedBox(height: 8),
            TextField(
              controller: _body,
              minLines: 2,
              maxLines: 6,
              decoration:
                  const InputDecoration(labelText: 'Bericht (optioneel)'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Actie nodig'),
              subtitle: const Text('De ontvanger moet er iets mee doen'),
              value: _action,
              onChanged: (v) => setState(() => _action = v),
            ),
            const SizedBox(height: 8),
            Heading(Text('Aan', style: Theme.of(context).textTheme.titleSmall)),
            const SizedBox(height: 4),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final (label, members) in groups)
                FilterChip(
                  label: Text(label),
                  selected:
                      members.isNotEmpty && members.every(_chosen.contains),
                  onSelected: (_) => _toggleAll(members),
                ),
            ]),
            const SizedBox(height: 8),
            if (people.isEmpty)
              Text('Nog niemand heeft zich aangemeld in de app.',
                  style: TextStyle(color: om.muted)),
            for (final m in people)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Initials(m, size: 32),
                title: Text(m.name),
                subtitle: m.party.isEmpty ? null : Text(m.party),
                value: _chosen.contains(m.subject),
                onChanged: (v) => setState(() =>
                    v! ? _chosen.add(m.subject) : _chosen.remove(m.subject)),
              ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _chosen.isEmpty || _sending ? null : _send,
              icon: const Icon(Icons.send),
              label: Text(_chosen.isEmpty
                  ? 'Kies ontvangers'
                  : 'Versturen aan ${_chosen.length}'),
            ),
            const SizedBox(height: 8),
            Text(
                'Alleen wie dit mag lezen krijgt de attendering, in de app en per e-mail.',
                style: TextStyle(color: om.muted)),
          ],
        ),
      ),
    );
  }
}
