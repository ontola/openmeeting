import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/council.dart';
import '../data/models.dart';
import 'common.dart';
import 'role.dart';
import 'theme.dart';

/// The decisions of a meeting (besluitenlijst): per agenda item what was
/// decided and how the votes went. The clerk writes them here in one go and
/// closes the meeting; everyone else reads the list.
class DecisionsScreen extends StatefulWidget {
  const DecisionsScreen({super.key, required this.meeting});
  final String meeting;

  static Route<void> route(String meeting) =>
      MaterialPageRoute(builder: (_) => DecisionsScreen(meeting: meeting));

  @override
  State<DecisionsScreen> createState() => _DecisionsScreenState();
}

/// What a council usually decides, to fill in with one tap.
const _usual = [
  'Conform voorstel besloten',
  'Gewijzigd vastgesteld',
  'Voor kennisgeving aangenomen',
  'Aangehouden',
  'Verworpen',
];

/// The closed votes on the documents of [item], each with its result.
List<(Doc, Vote)> _votesOf(Council c, AgendaItem item) => [
      for (final d in c.docs(item.subject))
        for (final v in c.votesAt(item.subject, d))
          if (!v.isOpen && !v.isCancelled) (d, v)
    ];

/// The besluitenlijst as text, to paste in a mail or a document. What is
/// besloten or geheim is left out: only that it was discussed is in it.
String decisionsText(Council c, Meeting m) {
  final out = StringBuffer()
    ..writeln('Besluitenlijst ${m.name}')
    ..writeln('${capitalize(fmtFullDate(m.startsAt))}, ${fmtTime(m.startsAt)}'
        '${m.location.isEmpty ? '' : ', ${m.location}'}');
  for (final i in c.agenda(m.subject)) {
    if (i.kind == ItemKind.kop && i.decision.isEmpty) continue;
    out.writeln();
    if (c.secrecyOfItem(i) != Secrecy.openbaar) {
      out.writeln('${i.number}. Besloten agendapunt');
      continue;
    }
    out.writeln('${i.number}. ${i.name}');
    if (i.decision.isNotEmpty) out.writeln('Besluit: ${i.decision}');
    for (final (d, v) in _votesOf(c, i)) {
      if (c.secrecyOfDoc(d) != Secrecy.openbaar) continue;
      out.writeln('Stemming over ${d.name}: ${v.result}');
    }
  }
  return out.toString();
}

class _DecisionsScreenState extends State<DecisionsScreen> {
  final _text = <String, TextEditingController>{};
  bool _saving = false;

  @override
  void dispose() {
    for (final t in _text.values) {
      t.dispose();
    }
    super.dispose();
  }

  TextEditingController _of(AgendaItem i) =>
      _text[i.subject] ??= TextEditingController(text: i.decision);

  bool _changed(Council c) => _text.entries
      .any((e) => (c.item(e.key)?.decision ?? '') != e.value.text.trim());

  Future<void> _save({bool close = false}) async {
    final c = context.council;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    await act(context, () async {
      await c.setDecisions(
          {for (final e in _text.entries) e.key: e.value.text.trim()});
      if (close) await c.setMeetingEnded(widget.meeting, true);
      messenger.showSnackBar(SnackBar(
          content: Text(close
              ? 'Besluiten bewaard, vergadering afgesloten'
              : 'Besluiten bewaard')));
    });
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _leave() async {
    final nav = Navigator.of(context);
    final drop = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Niet bewaarde besluiten'),
        content: const Text('Wat je hebt ingevuld gaat verloren.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Verder invullen')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Niet bewaren')),
        ],
      ),
    );
    if (drop == true) nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final clerk = context.clerk;
    final m = c.meeting(widget.meeting);
    if (m == null) {
      return const Scaffold(
          body: Center(child: Text('Deze vergadering bestaat niet meer.')));
    }
    final items = [
      for (final i in c.agenda(m.subject))
        if (i.kind != ItemKind.kop || i.decision.isNotEmpty) i
    ];
    return PopScope(
      canPop: !clerk || !_changed(c),
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _leave();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Besluitenlijst'), actions: [
          IconButton(
            tooltip: 'Kopieer als tekst',
            icon: const Icon(Icons.copy_outlined),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              await Clipboard.setData(ClipboardData(text: decisionsText(c, m)));
              messenger.showSnackBar(
                  const SnackBar(content: Text('Besluitenlijst gekopieerd')));
            },
          ),
          if (clerk)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: const Text('Bewaren')),
            ),
        ]),
        body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
            children: [
              Readable(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Heading(Text(m.name,
                          style: Theme.of(context).textTheme.headlineSmall)),
                      const SizedBox(height: 4),
                      Text(
                          '${capitalize(fmtDay(m.startsAt))}, ${fmtTime(m.startsAt)}',
                          style: TextStyle(color: om.muted)),
                      const SizedBox(height: 16),
                      for (final i in items) ...[
                        _item(context, c, i, clerk),
                        const SizedBox(height: 12),
                      ],
                      if (items.isEmpty)
                        Text('Er staan geen punten op de agenda.',
                            style: TextStyle(color: om.muted)),
                      if (clerk &&
                          m.state == MeetingState.planned &&
                          !c.isConcept(m.subject))
                        Align(
                          alignment: Alignment.centerLeft,
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.event_available),
                            label: const Text('Bewaren en vergadering sluiten'),
                            onPressed:
                                _saving ? null : () => _save(close: true),
                          ),
                        ),
                    ]),
              ),
            ]),
      ),
    );
  }

  Widget _item(BuildContext context, Council c, AgendaItem i, bool clerk) {
    final om = context.om;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Heading(Text('${i.number}. ${i.name}',
              style:
                  const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
          for (final (d, v) in _votesOf(c, i)) ...[
            const SizedBox(height: 6),
            Text('${d.name}: ${v.result}', style: TextStyle(color: om.muted)),
          ],
          const SizedBox(height: 10),
          if (!clerk)
            Text(i.decision.isEmpty ? 'Nog geen besluit genoteerd' : i.decision,
                style: TextStyle(
                    color: i.decision.isEmpty ? om.muted : om.ink,
                    fontWeight: i.decision.isEmpty ? null : FontWeight.w600))
          else ...[
            TextField(
              key: ValueKey('besluit-${i.subject}'),
              controller: _of(i),
              minLines: 1,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Besluit bij ${i.number}',
                suffixIcon: PopupMenuButton<String>(
                  tooltip: 'Veelgebruikte besluiten',
                  icon: const Icon(Icons.arrow_drop_down),
                  onSelected: (t) => setState(() => _of(i).text = t),
                  itemBuilder: (_) => [
                    for (final t in _usual)
                      PopupMenuItem(value: t, child: Text(t)),
                  ],
                ),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}
