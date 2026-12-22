import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../data/council.dart';
import '../data/models.dart';
import 'agenda_tools.dart';
import 'calendar_item.dart';
import 'common.dart';
import 'decisions_screen.dart';
import 'participants.dart';
import 'publish.dart';
import 'role.dart';
import 'theme.dart';

/// Making and changing meetings, agenda items and documents (the clerk's
/// work, or a caucus planning its own meetings). Every change is one signed
/// commit; the server decides who may write where.

/// A new meeting, or [meeting] to change.
class MeetingEditor extends StatefulWidget {
  const MeetingEditor({super.key, this.meeting});
  final String? meeting;

  static Route<String?> route([String? meeting]) => MaterialPageRoute(
      builder: (_) => MeetingEditor(meeting: meeting), fullscreenDialog: true);

  @override
  State<MeetingEditor> createState() => _MeetingEditorState();
}

class _MeetingEditorState extends State<MeetingEditor> {
  final _name = TextEditingController();
  final _location = TextEditingController();
  String? _gremium;

  /// Who the clerk picked; null is the members of the gremium.
  List<String>? _participants;
  Secrecy _secrecy = Secrecy.openbaar;
  CalendarKind _kind = CalendarKind.vergadering;
  final _text = TextEditingController();
  bool _signUp = false;
  String? _dossier;
  late DateTime _day;
  TimeOfDay _start = const TimeOfDay(hour: 20, minute: 0);
  TimeOfDay? _end = const TimeOfDay(hour: 22, minute: 0);

  /// For a new meeting: start with the gremium's standard agenda, and plan
  /// more of them.
  bool _standard = true;
  Repeat _repeat = Repeat.none;
  int _times = 6;

  bool _nameTouched = false;
  bool _saving = false;
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    final c = context.council;
    final m = c.meeting(widget.meeting);
    final now = DateTime.now();
    if (m != null) {
      _name.text = m.name;
      _location.text = m.location;
      _gremium = m.gremium;
      _secrecy = m.secrecy;
      _kind = m.kind;
      _text.text = m.description;
      _signUp = m.signUp;
      _dossier = c.plannedDossier(m.subject);
      _participants = m.participants.isEmpty ? null : m.participants;
      _day = DateTime(m.startsAt.year, m.startsAt.month, m.startsAt.day);
      _start = TimeOfDay.fromDateTime(m.startsAt);
      _end = m.endsAt == null ? null : TimeOfDay.fromDateTime(m.endsAt!);
      _nameTouched = true;
    } else {
      _gremium =
          (c.myGremia.isNotEmpty ? c.myGremia : c.gremia).firstOrNull?.subject;
      _day = DateTime(now.year, now.month, now.day + 7);
      _name.text = c.gremium(_gremium)?.name ?? '';
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _location.dispose();
    _text.dispose();
    super.dispose();
  }

  /// The clerk's new meetings start as a concept. A fractie plans its own
  /// meetings, which need no publishing.
  bool _asConcept(BuildContext context) =>
      widget.meeting == null &&
      context.clerk &&
      context.council.gremium(_gremium)?.kind != GremiumKind.fractie;

  /// A geheime commissie and a fractie always meet behind closed doors.
  bool _choosesSecrecy(BuildContext context) {
    final g = context.council.gremium(_gremium);
    return context.clerk &&
        g != null &&
        !g.secret &&
        g.kind != GremiumKind.fractie;
  }

  DateTime _at(TimeOfDay t) =>
      DateTime(_day.year, _day.month, _day.day, t.hour, t.minute);

  Future<void> _save() async {
    final c = context.council;
    final gremium = _gremium;
    if (gremium == null) return;
    final concept = _asConcept(context);
    final secrecy = _choosesSecrecy(context) ? _secrecy : null;
    setState(() => _saving = true);
    final start = _at(_start);
    var end = _end == null ? null : _at(_end!);
    if (end != null && !end.isAfter(start)) {
      end = end.add(const Duration(days: 1));
    }
    try {
      final String subject;
      if (widget.meeting == null) {
        final length = end?.difference(start);
        String? first;
        for (final at in _repeat.dates(start, _times)) {
          final made = await c.createMeeting(
              gremium: gremium,
              name: _name.text,
              start: at,
              end: length == null ? null : at.add(length),
              location: _location.text,
              participants: _participants,
              secrecy: secrecy ?? Secrecy.openbaar,
              kind: _kind,
              text: _text.text,
              signUp: _signUp,
              concept: concept);
          if (_standard && _kind == CalendarKind.vergadering) {
            await c.addStandardAgenda(made);
          }
          if (_dossier != null && c.canPlanDossier(made)) {
            await c.fileInDossier(made, _dossier);
          }
          first ??= made;
        }
        subject = first!;
      } else {
        subject = widget.meeting!;
        await c.updateMeeting(subject,
            gremium: gremium,
            name: _name.text,
            start: start,
            end: end,
            location: _location.text,
            participants: _participants ?? const [],
            secrecy: secrecy,
            kind: _kind,
            text: _text.text,
            signUp: _signUp);
        if (c.isConcept(subject)) await c.fileInDossier(subject, _dossier);
      }
      if (mounted) Navigator.of(context).pop(subject);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Opslaan lukte niet: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final gremia = c.gremia;
    return Scaffold(
      appBar: AppBar(
        title:
            Text(widget.meeting == null ? 'Nieuwe vergadering' : 'Vergadering'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: _saving || _gremium == null ? null : _save,
              child: const Text('Bewaren'),
            ),
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Readable(
          width: 560,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // The top bar has too little room for large text.
            if (context.largeText) ...[
              Heading(Text(
                  widget.meeting == null ? 'Nieuwe vergadering' : 'Vergadering',
                  style: Theme.of(context).textTheme.titleLarge)),
              const SizedBox(height: 16),
            ],
            DropdownButtonFormField<CalendarKind>(
              isExpanded: true,
              initialValue: _kind,
              decoration: const InputDecoration(labelText: 'Soort'),
              items: [
                for (final k in CalendarKind.values)
                  DropdownMenuItem(value: k, child: Text(calendarKindLabel(k))),
              ],
              onChanged: (k) => setState(() => _kind = k ?? _kind),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _gremium,
              decoration: const InputDecoration(labelText: 'Gremium'),
              items: [
                for (final g in gremia)
                  DropdownMenuItem(
                    value: g.subject,
                    child: Row(children: [
                      CircleAvatar(radius: 5, backgroundColor: gremiumColor(g)),
                      const SizedBox(width: 10),
                      Flexible(
                          child: Text(g.name, overflow: TextOverflow.ellipsis)),
                      if (g.secret) ...[
                        const SizedBox(width: 8),
                        Icon(Icons.visibility_off_outlined,
                            semanticLabel: 'Geheim', size: 16, color: om.muted),
                      ],
                    ]),
                  ),
              ],
              onChanged: (g) => setState(() {
                if (!_nameTouched) _name.text = c.gremium(g)?.name ?? '';
                if (g != _gremium) _participants = null;
                _gremium = g;
              }),
            ),
            if (c.gremium(_gremium)?.secret ?? false)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                    'Geheime commissie: alleen haar leden zien deze vergadering.',
                    style: TextStyle(color: om.muted, fontSize: 13)),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.visibility_off_outlined, size: 18),
                label: const Text('Geheime commissie toevoegen'),
                onPressed: () async {
                  final g =
                      await Navigator.of(context).push(GremiumEditor.route());
                  if (g != null && mounted) {
                    setState(() {
                      _gremium = g;
                      _participants = null;
                      if (!_nameTouched) {
                        _name.text = context.council.gremium(g)?.name ?? '';
                      }
                    });
                  }
                },
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              onChanged: (_) => _nameTouched = true,
              decoration: const InputDecoration(labelText: 'Naam'),
            ),
            const SizedBox(height: 16),
            _PickerField(
              icon: Icons.event,
              label: 'Datum',
              value: capitalize(fmtDay(_day)),
              onTap: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _day,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(DateTime.now().year + 5),
                );
                if (d != null) setState(() => _day = d);
              },
            ),
            const SizedBox(height: 16),
            _Pair([
              _PickerField(
                icon: Icons.schedule,
                label: 'Begin',
                value: _start.format(context),
                onTap: () async {
                  final t = await showTimePicker(
                      context: context, initialTime: _start);
                  if (t != null) setState(() => _start = t);
                },
              ),
              _PickerField(
                icon: Icons.schedule_outlined,
                label: 'Einde',
                value: _end?.format(context) ?? 'Geen',
                onClear:
                    _end == null ? null : () => setState(() => _end = null),
                onTap: () async {
                  final t = await showTimePicker(
                      context: context,
                      initialTime: _end ??
                          TimeOfDay(
                              hour: (_start.hour + 2) % 24,
                              minute: _start.minute));
                  if (t != null) setState(() => _end = t);
                },
              ),
            ]),
            const SizedBox(height: 16),
            TextField(
              controller: _location,
              decoration: const InputDecoration(
                  labelText: 'Locatie', hintText: 'Raadzaal, of online'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _text,
              minLines: 2,
              maxLines: 8,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Toelichting'),
            ),
            if (_choosesSecrecy(context) &&
                (widget.meeting == null || c.isConcept(widget.meeting)))
              DossierField(value: _dossier, onChanged: (d) => _dossier = d),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Leden kunnen zich aanmelden'),
              value: _signUp,
              onChanged: (on) => setState(() => _signUp = on),
            ),
            const SizedBox(height: 16),
            _PickerField(
              icon: Icons.groups_outlined,
              label: 'Deelnemers',
              value: participantsLabel(context, _gremium, _participants),
              onTap: () async {
                final picked = await pickParticipants(context,
                    gremium: _gremium,
                    secrecy: _secrecy,
                    now: [
                      for (final m in c.participantsIn(_gremium, _participants))
                        m.subject
                    ]);
                if (picked != null) setState(() => _participants = picked);
              },
            ),
            if (_choosesSecrecy(context)) ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<Secrecy>(
                isExpanded: true,
                initialValue: _secrecy,
                decoration: const InputDecoration(labelText: 'Openbaarheid'),
                items: [
                  for (final s in Secrecy.values)
                    DropdownMenuItem(value: s, child: Text(secrecyLabel(s))),
                ],
                onChanged: (s) => setState(() => _secrecy = s ?? _secrecy),
              ),
              if (_secrecy != Secrecy.openbaar)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                      _secrecy == Secrecy.besloten
                          ? 'Alleen de raad, het college en de griffie zien '
                              'deze vergadering en alles erin.'
                          : 'Alleen de deelnemers en de griffie zien deze '
                              'vergadering en alles erin.',
                      style: TextStyle(color: om.muted, fontSize: 13)),
                ),
            ],
            if (widget.meeting == null) ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<Repeat>(
                isExpanded: true,
                initialValue: _repeat,
                decoration: const InputDecoration(labelText: 'Herhalen'),
                items: [
                  for (final r in Repeat.values)
                    DropdownMenuItem(value: r, child: Text(r.label)),
                ],
                onChanged: (r) => setState(() => _repeat = r ?? _repeat),
              ),
              if (_repeat != Repeat.none) ...[
                const SizedBox(height: 16),
                DropdownButtonFormField<int>(
                  isExpanded: true,
                  initialValue: _times,
                  decoration:
                      const InputDecoration(labelText: 'Aantal vergaderingen'),
                  items: [
                    for (var n = 2; n <= 26; n++)
                      DropdownMenuItem(value: n, child: Text('$n')),
                  ],
                  onChanged: (n) => setState(() => _times = n ?? _times),
                ),
                const SizedBox(height: 6),
                Text(
                    'De laatste is op ${fmtDay(_repeat.dates(_at(_start), _times).last)}. '
                    'Daarna pas je elke vergadering apart aan.',
                    style: TextStyle(color: om.muted, fontSize: 13)),
              ],
              if (c.gremium(_gremium)?.standardAgenda case final s?
                  when s.isNotEmpty && _kind == CalendarKind.vergadering)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Standaardagenda gebruiken'),
                  subtitle: Text(s.map((i) => i.name).join(', ')),
                  value: _standard,
                  onChanged: (on) => setState(() => _standard = on),
                ),
            ],
            const SizedBox(height: 20),
            Text(
                _kind != CalendarKind.vergadering
                    ? _asConcept(context)
                        ? 'Dit begint als concept, dat alleen de griffie ziet.'
                        : 'Stukken voeg je daarna toe.'
                    : _asConcept(context)
                        ? 'De vergadering begint als concept, dat alleen de griffie '
                            'ziet. Je voegt daarna agendapunten en stukken toe en '
                            'publiceert als alles klaar is.'
                        : 'Agendapunten en stukken voeg je daarna toe in de vergadering.',
                style: TextStyle(color: om.muted)),
          ]),
        ),
      ]),
    );
  }
}

/// Two fields beside each other, or below each other when there is no room.
class _Pair extends StatelessWidget {
  const _Pair(this.fields);
  final List<Widget> fields;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => box.maxWidth < 340 * context.textScale
            ? Column(children: [
                fields.first,
                const SizedBox(height: 16),
                fields.last,
              ])
            : Row(children: [
                Expanded(child: fields.first),
                const SizedBox(width: 12),
                Expanded(child: fields.last),
              ]),
      );
}

class _PickerField extends StatelessWidget {
  const _PickerField(
      {required this.icon,
      required this.label,
      required this.value,
      required this.onTap,
      this.onClear});
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) => Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            prefixIcon: Icon(icon),
            suffixIcon: onClear == null
                ? null
                : IconButton(
                    tooltip: 'Wissen',
                    icon: const Icon(Icons.close),
                    onPressed: onClear),
          ),
          child: Text(value),
        ),
      ));
}

/// The menu of a meeting: change, add an item, cancel, delete.
class MeetingMenu extends StatelessWidget {
  const MeetingMenu({super.key, required this.meeting});
  final Meeting meeting;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final cancelled = meeting.state == MeetingState.cancelled;
    final ended = meeting.state == MeetingState.ended;
    final concept = c.isConcept(meeting.subject);
    final agenda = meeting.kind == CalendarKind.vergadering;
    return PopupMenuButton<void Function()>(
      tooltip: 'Vergadering beheren',
      icon: const Icon(Icons.more_vert),
      onSelected: (run) => run(),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: () =>
              Navigator.of(context).push(MeetingEditor.route(meeting.subject)),
          child: const ListTile(
              leading: Icon(Icons.edit_outlined), title: Text('Bewerken')),
        ),
        if (agenda)
          PopupMenuItem(
            value: () => showItemEditor(context, meeting: meeting.subject),
            child: const ListTile(
                leading: Icon(Icons.playlist_add),
                title: Text('Agendapunt toevoegen')),
          ),
        if (agenda && !ended)
          PopupMenuItem(
            value: () => showCopyItems(context, meeting.subject),
            child: const ListTile(
                leading: Icon(Icons.copy_all_outlined),
                title: Text('Agendapunten overnemen')),
          ),
        if (c.agenda(meeting.subject).any(c.fitsStandardAgenda))
          PopupMenuItem(
            value: () => showStandardAgenda(context, meeting),
            child: const ListTile(
                leading: Icon(Icons.bookmark_add_outlined),
                title: Text('Bewaren als standaardagenda')),
          ),
        if (concept)
          PopupMenuItem(
            value: () => showPublish(context, meeting.subject),
            child: const ListTile(
                leading: Icon(Icons.publish_outlined),
                title: Text('Publiceren')),
          )
        else ...[
          if (agenda)
            PopupMenuItem(
              value: () => Navigator.of(context)
                  .push(DecisionsScreen.route(meeting.subject)),
              child: const ListTile(
                  leading: Icon(Icons.task_alt),
                  title: Text('Besluiten vastleggen')),
            ),
          if (ended)
            PopupMenuItem(
              value: () =>
                  act(context, () => c.setMeetingEnded(meeting.subject, false)),
              child: const ListTile(
                  leading: Icon(Icons.lock_open_outlined),
                  title: Text('Vergadering heropenen')),
            )
          else ...[
            PopupMenuItem(
              value: () => takeBack(context, meeting.subject),
              child: const ListTile(
                  leading: Icon(Icons.unpublished_outlined),
                  title: Text('Terug naar concept')),
            ),
            PopupMenuItem(
              value: () => c.setMeetingCancelled(meeting.subject, !cancelled),
              child: ListTile(
                  leading: Icon(
                      cancelled ? Icons.event_available : Icons.event_busy),
                  title: Text(cancelled ? 'Weer inplannen' : 'Annuleren')),
            ),
          ],
        ],
        PopupMenuItem(
          value: () async {
            if (await confirmDelete(context, 'deze vergadering',
                    'De agenda, stukken en stemmingen gaan ook weg.') &&
                context.mounted) {
              final nav = Navigator.of(context);
              await c.deleteTree(meeting.subject);
              nav.pop();
            }
          },
          child: const ListTile(
              leading: Icon(Icons.delete_outline), title: Text('Verwijderen')),
        ),
      ],
    );
  }
}

/// The menu of an agenda item in the agenda: change, move, delete.
class ItemMenu extends StatelessWidget {
  const ItemMenu({super.key, required this.item, required this.meeting});
  final AgendaItem item;
  final String meeting;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    return PopupMenuButton<void Function()>(
      tooltip: 'Agendapunt beheren',
      icon: Icon(Icons.more_vert, color: context.om.muted),
      onSelected: (run) => run(),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: () =>
              showItemEditor(context, meeting: meeting, item: item.subject),
          child: const ListTile(
              leading: Icon(Icons.edit_outlined), title: Text('Bewerken')),
        ),
        PopupMenuItem(
          value: () => c.moveItem(item.subject, -1),
          child: const ListTile(
              leading: Icon(Icons.arrow_upward), title: Text('Omhoog')),
        ),
        PopupMenuItem(
          value: () => c.moveItem(item.subject, 1),
          child: const ListTile(
              leading: Icon(Icons.arrow_downward), title: Text('Omlaag')),
        ),
        PopupMenuItem(
          value: () => showDocEditor(context, item: item.subject),
          child: const ListTile(
              leading: Icon(Icons.note_add_outlined),
              title: Text('Stuk toevoegen')),
        ),
        if (c.mergeTargets(item).isNotEmpty)
          PopupMenuItem(
            value: () => showMergeItem(context, item),
            child: const ListTile(
                leading: Icon(Icons.merge), title: Text('Samenvoegen')),
          ),
        PopupMenuItem(
          value: () async {
            if (await confirmDelete(context, 'dit agendapunt',
                    'De stukken en stemmingen eronder gaan ook weg.') &&
                context.mounted) {
              await c.deleteItem(item.subject);
            }
          },
          child: const ListTile(
              leading: Icon(Icons.delete_outline), title: Text('Verwijderen')),
        ),
      ],
    );
  }
}

/// Merges [item] into another one on the same agenda: which, and what it is
/// called then.
Future<void> showMergeItem(BuildContext context, AgendaItem item) async {
  final c = context.council;
  final targets = c.mergeTargets(item);
  if (targets.isEmpty) return;
  // Most often the item right before it.
  final items = c.agenda(c.meetingOf(item)!.subject);
  final at = items.indexWhere((i) => i.subject == item.subject);
  var into = targets.lastWhere(
      (t) => items.indexWhere((i) => i.subject == t.subject) < at,
      orElse: () => targets.first);
  final name = TextEditingController(text: into.name);
  final count = c.docs(item.subject).length;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('Agendapunt samenvoegen'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('"${item.name}" gaat op in een ander agendapunt. '
                      '${switch (count) {
                    0 => 'De toelichting gaat mee.',
                    1 => 'Het stuk en de toelichting gaan mee.',
                    _ => 'De $count stukken en de toelichting gaan mee.',
                  }}'),
                  const SizedBox(height: 16),
                  // Not a dropdown: that cuts off a long name in large text.
                  _PickerField(
                    icon: Icons.merge,
                    label: 'Samenvoegen met',
                    value: '${into.number}. ${into.name}',
                    onTap: () async {
                      final t = await showDialog<AgendaItem>(
                        context: context,
                        builder: (context) => SimpleDialog(
                          title: const Text('Samenvoegen met'),
                          children: [
                            for (final t in targets)
                              ListTile(
                                contentPadding:
                                    const EdgeInsets.symmetric(horizontal: 24),
                                selected: t.subject == into.subject,
                                title: Text('${t.number}. ${t.name}'),
                                onTap: () => Navigator.pop(context, t),
                              ),
                          ],
                        ),
                      );
                      if (t == null) return;
                      setState(() {
                        into = t;
                        name.text = t.name;
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: name,
                    minLines: 1,
                    maxLines: 3,
                    decoration: const InputDecoration(
                        labelText: 'Titel na samenvoegen'),
                  ),
                ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuleren')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Samenvoegen')),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  await act(
      context, () => c.mergeItem(item.subject, into.subject, name: name.text));
}

const _itemKinds = {
  ItemKind.bespreekpunt: 'Bespreekpunt',
  ItemKind.hamerstuk: 'Hamerstuk',
  ItemKind.kop: 'Kopje (zonder bespreking)',
};

/// A new agenda item on [meeting], or [item] to change.
Future<void> showItemEditor(BuildContext context,
    {required String meeting, String? item}) async {
  final c = context.council;
  final existing = c.item(item);
  final name = TextEditingController(text: existing?.name);
  final description = TextEditingController(text: existing?.description);
  final decision = TextEditingController(text: existing?.decision);
  var kind = existing?.kind ?? ItemKind.bespreekpunt;
  final files = context.clerk &&
      (item == null ? c.canPlanDossier(meeting) : c.isConcept(item));
  var dossier = c.plannedDossier(item);
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(existing == null ? 'Agendapunt toevoegen' : 'Agendapunt'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                controller: name,
                autofocus: existing == null,
                decoration: const InputDecoration(labelText: 'Titel'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<ItemKind>(
                isExpanded: true,
                initialValue: kind,
                decoration: const InputDecoration(labelText: 'Soort'),
                items: [
                  for (final e in _itemKinds.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (k) => setState(() => kind = k ?? kind),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: description,
                minLines: 2,
                maxLines: 6,
                decoration: const InputDecoration(labelText: 'Toelichting'),
              ),
              if (files)
                DossierField(value: dossier, onChanged: (d) => dossier = d),
              if (existing != null) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: decision,
                  minLines: 1,
                  maxLines: 4,
                  decoration: const InputDecoration(
                      labelText: 'Besluit', hintText: 'Na afloop invullen'),
                ),
              ],
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuleren')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Bewaren')),
        ],
      ),
    ),
  );
  if (ok != true) return;
  if (existing == null) {
    final made = await c.addItem(meeting,
        name: name.text, kind: kind, description: description.text);
    if (dossier != null) await c.fileInDossier(made, dossier);
  } else {
    if (files) await c.fileInDossier(existing.subject, dossier);
    await c.updateItem(existing.subject,
        name: name.text,
        kind: kind,
        description: description.text,
        decision: decision.text);
  }
}

/// A new document on [item], or [doc] to change: its name, kind and its
/// file, uploaded from this device (kept as an Atomic File under the
/// document) or a link to it. Picking a file names the document after it, and
/// shows what was picked. Without a file or link the document is announced:
/// the clerk adds the file when it comes in.
Future<void> showDocEditor(BuildContext context,
    {required String item, Doc? doc}) async {
  final c = context.council;
  final name = TextEditingController(text: doc?.name);
  final url = TextEditingController(text: doc?.url);
  final had = doc == null ? null : c.fileOf(doc);
  var kind = doc?.kind ?? DocKind.voorstel;
  var held = doc?.heldBack ?? false;
  final onConcept = c.isConcept(item);
  final files = context.clerk &&
      (doc == null ? c.canPlanDossier(item) : c.isConcept(doc.subject));
  var dossier = c.plannedDossier(doc?.subject);
  PickedFile? file;
  String? pickError;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final picked = file;
        return AlertDialog(
          title: Text(doc == null ? 'Stuk toevoegen' : 'Stuk bewerken'),
          scrollable: true,
          content: SizedBox(
            width: 480,
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilledButton.tonalIcon(
                          icon: const Icon(Icons.upload_file),
                          label: Text(picked == null && had == null
                              ? 'Bestand kiezen'
                              : 'Ander bestand'),
                          onPressed: () async {
                            FocusScope.of(context).unfocus();
                            final result = await pickFile();
                            if (result == null) return;
                            setState(() {
                              pickError = result.$2;
                              final next = result.$1;
                              if (next == null) return;
                              // Name it after the file, unless a name was typed.
                              if (name.text.trim().isEmpty ||
                                  name.text == file?.title) {
                                name.text = next.title;
                              }
                              file = next;
                            });
                          },
                        ),
                        // What was picked, or why not, said out loud (WCAG 4.1.3).
                        Semantics(
                          container: true,
                          liveRegion: true,
                          child: Text(
                            pickError ??
                                (picked == null
                                    ? had?.filename ??
                                        'PDF, Word, afbeelding of ander bestand'
                                    : '${fileKindLabel(picked.mimetype, picked.name)} · ${fmtSize(picked.bytes.length)}'),
                            style: TextStyle(
                                color: pickError != null
                                    ? Theme.of(context).colorScheme.error
                                    : context.om.muted),
                          ),
                        ),
                      ]),
                  if (picked != null) ...[
                    const SizedBox(height: 12),
                    PickedPreview(file: picked),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: name,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(labelText: 'Titel'),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<DocKind>(
                    isExpanded: true,
                    initialValue: kind,
                    decoration: const InputDecoration(labelText: 'Soort'),
                    items: [
                      for (final k in DocKind.values)
                        DropdownMenuItem(
                            value: k, child: Text(docKindLabel(k))),
                    ],
                    onChanged: (k) => setState(() => kind = k ?? kind),
                  ),
                  if (picked == null && had == null) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: url,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                          labelText: 'Of een link', hintText: 'https://'),
                    ),
                  ],
                  if (files)
                    DossierField(value: dossier, onChanged: (d) => dossier = d),
                  if (doc == null) ...[
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Nog concept'),
                      subtitle: Text(onConcept
                          ? 'Blijft bij de griffie als je de agenda publiceert'
                          : 'Alleen de griffie ziet het stuk'),
                      value: held,
                      onChanged: (v) => setState(() => held = v),
                    ),
                  ],
                ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Annuleren')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(doc == null ? 'Toevoegen' : 'Bewaren')),
          ],
        );
      },
    ),
  );
  if (ok != true || !context.mounted) return;
  await act(context, () async {
    if (doc == null) {
      final made = await c.addDoc(item,
          name: name.text,
          kind: kind,
          url: file == null ? url.text : '',
          heldBack: held,
          file: file);
      if (dossier != null) await c.fileInDossier(made, dossier);
    } else {
      await c.updateDoc(doc.subject,
          name: name.text,
          kind: kind,
          url: file == null ? url.text : '',
          file: file);
      if (files) await c.fileInDossier(doc.subject, dossier);
    }
  });
}

/// Chooses the dossier a new meeting, agenda item or document goes in. One
/// that is a concept goes in when it is published. Absent without dossiers.
class DossierField extends StatelessWidget {
  const DossierField({super.key, required this.value, required this.onChanged});
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final main = c.dossiers();
    if (main.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: DropdownButtonFormField<String?>(
        isExpanded: true,
        initialValue: value,
        decoration: const InputDecoration(labelText: 'Dossier'),
        items: [
          const DropdownMenuItem(child: Text('Geen')),
          for (final d in main) ...[
            DropdownMenuItem(value: d.subject, child: Text(d.name)),
            for (final s in c.dossiers(parent: d.subject))
              DropdownMenuItem(
                  value: s.subject, child: Text('${d.name}: ${s.name}')),
          ],
        ],
        onChanged: onChanged,
      ),
    );
  }
}

/// Picks several files at once and adds each as a document on [item], in the
/// order they were picked.
Future<void> addManyDocs(BuildContext context, {required String item}) async {
  final c = context.council;
  final messenger = ScaffoldMessenger.of(context);
  final result =
      await FilePicker.pickFiles(withData: true, allowMultiple: true);
  if (result == null || !context.mounted) return;
  final files = <PickedFile>[], refused = <String>[];
  for (final f in result.files) {
    final (file, problem) = _checked(f);
    file == null ? refused.add('${f.name}: $problem') : files.add(file);
  }
  await act(context, () => c.addDocs(item, files));
  if (refused.isNotEmpty) {
    messenger.showSnackBar(
        SnackBar(content: Text('Niet toegevoegd: ${refused.join('; ')}')));
  }
}

/// Asks which agenda item of its meeting [doc] goes to, or to the meeting
/// itself when it is not on the agenda.
Future<void> _moveDocTo(BuildContext context, Doc doc) async {
  final c = context.council;
  final m = c.meetingOfDoc(doc);
  if (m == null) return;
  final now = doc.agendaItem;
  final target = await showDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Waar hoort dit stuk bij?'),
      children: [
        for (final (subject, label) in [
          for (final i in c.agenda(m.subject))
            (i.subject, '${i.number}. ${i.name}'),
          (m.subject, 'De vergadering, zonder agendapunt'),
        ])
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            title: Text(label),
            selected: subject == now,
            trailing: subject == now ? const Icon(Icons.check) : null,
            onTap: () => Navigator.pop(context, subject),
          ),
      ],
    ),
  );
  if (target == null || target == now || !context.mounted) return;
  await act(context, () => c.moveDocTo(doc.subject, target));
}

/// Picks a document of another agenda to put on [item] as well.
Future<void> linkExistingDoc(BuildContext context, String item) async {
  final c = context.council;
  final docs = c.linkableDocs(item);
  final picked = await showDialog<Doc>(
    context: context,
    builder: (_) => _LinkDocDialog(docs: docs, council: c),
  );
  if (picked == null || !context.mounted) return;
  await act(context, () => c.linkDoc(picked.subject, item));
}

class _LinkDocDialog extends StatefulWidget {
  const _LinkDocDialog({required this.docs, required this.council});
  final List<Doc> docs;
  final Council council;

  @override
  State<_LinkDocDialog> createState() => _LinkDocDialogState();
}

class _LinkDocDialogState extends State<_LinkDocDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    final words = _query.toLowerCase().split(' ');
    final found = [
      for (final d in widget.docs)
        if (widget.council.meetingOfDoc(d) case final m?)
          if (words.every('${d.name} ${m.name}'.toLowerCase().contains)) (d, m)
    ];
    return AlertDialog(
      title: const Text('Stuk van een andere agenda'),
      content: SizedBox(
        width: 480,
        child: CustomScrollView(shrinkWrap: true, slivers: [
          SliverList.list(children: [
            Text(
                'Het stuk staat daarna op beide agenda\'s, zonder kopie. '
                'Wie het mag lezen verandert niet.',
                style: TextStyle(color: om.muted, fontSize: 13)),
            const SizedBox(height: 12),
            TextField(
              decoration: const InputDecoration(
                  labelText: 'Zoeken', prefixIcon: Icon(Icons.search)),
              onChanged: (q) => setState(() => _query = q.trim()),
            ),
            if (found.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text('Geen stukken gevonden.',
                    style: TextStyle(color: om.muted)),
              ),
          ]),
          SliverList.builder(
            itemCount: found.length,
            itemBuilder: (_, n) {
              final (d, m) = found[n];
              return ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(d.name),
                subtitle: Text('${m.name}, ${fmtShortDay(m.startsAt)}'),
                onTap: () => Navigator.pop(context, d),
              );
            },
          ),
        ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuleren')),
      ],
    );
  }
}

/// The clerk's menu on a document in the list of its agenda item.
class DocMenu extends StatelessWidget {
  const DocMenu({super.key, required this.doc});
  final Doc doc;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    return PopupMenuButton<void Function()>(
      tooltip: 'Stuk beheren',
      icon: Icon(Icons.more_vert, color: context.om.muted),
      onSelected: (run) => run(),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: () =>
              showDocEditor(context, item: doc.agendaItem ?? '', doc: doc),
          child: const ListTile(
              leading: Icon(Icons.edit_outlined), title: Text('Bewerken')),
        ),
        if (doc.heldBack || c.holdBlocked(doc.subject) == null)
          PopupMenuItem(
            value: () =>
                act(context, () => c.setHeldBack(doc.subject, !doc.heldBack)),
            child: ListTile(
                leading: Icon(
                    doc.heldBack ? Icons.publish_outlined : Icons.edit_note),
                title: Text(doc.heldBack
                    ? (c.isConcept(doc.agendaItem)
                        ? 'Meepubliceren met de agenda'
                        : 'Publiceren')
                    : 'Nog concept houden')),
          ),
        PopupMenuItem(
          value: () => _moveDocTo(context, doc),
          child: const ListTile(
              leading: Icon(Icons.drive_file_move_outline),
              title: Text('Naar ander agendapunt')),
        ),
        PopupMenuItem(
          value: () => act(context, () => c.moveDoc(doc.subject, -1)),
          child: const ListTile(
              leading: Icon(Icons.arrow_upward), title: Text('Omhoog')),
        ),
        PopupMenuItem(
          value: () => act(context, () => c.moveDoc(doc.subject, 1)),
          child: const ListTile(
              leading: Icon(Icons.arrow_downward), title: Text('Omlaag')),
        ),
        PopupMenuItem(
          value: () async {
            if (await confirmDelete(context, 'dit stuk',
                    'Stemmingen, opmerkingen en annotaties erop gaan ook weg.') &&
                context.mounted) {
              await act(context, () => c.deleteTree(doc.subject));
            }
          },
          child: const ListTile(
              leading: Icon(Icons.delete_outline), title: Text('Verwijderen')),
        ),
      ],
    );
  }
}

/// What was picked, before it is uploaded: the first page of a PDF, an
/// image, or the file's icon and name.
class PickedPreview extends StatelessWidget {
  const PickedPreview({super.key, required this.file});
  final PickedFile file;

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    final icon = Row(children: [
      Icon(fileIcon(file.mimetype), color: om.seal, size: 32),
      const SizedBox(width: 12),
      Expanded(
          child: Text(file.name, maxLines: 2, overflow: TextOverflow.ellipsis)),
    ]);
    final Widget body;
    if (file.isPdf) {
      body = SizedBox(
        height: 220,
        child: PdfDocumentViewBuilder(
          documentRef: PdfDocumentRefData(file.bytes, sourceName: file.name),
          builder: (context, d) => d == null
              ? const Center(child: CircularProgressIndicator())
              : PdfPageView(
                  document: d,
                  pageNumber: 1,
                  maximumDpi: 96,
                  alignment: Alignment.center),
          errorBuilder: (c, e, s) => icon,
        ),
      );
    } else if (file.isImage) {
      body = ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 220),
        child: Image.memory(file.bytes,
            fit: BoxFit.contain, errorBuilder: (c, e, s) => icon),
      );
    } else {
      body = Padding(padding: const EdgeInsets.all(12), child: icon);
    }
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: om.paper,
        border: Border.all(color: om.line),
        borderRadius: BorderRadius.circular(6),
      ),
      child: body,
    );
  }
}

/// Lets the person pick a file on this device. Null when they cancel; else
/// the file, or a reason it cannot be used.
Future<(PickedFile?, String?)?> pickFile() async {
  final result = await FilePicker.pickFiles(withData: true);
  final f = result?.files.singleOrNull;
  return f == null ? null : _checked(f);
}

/// [f] as a file to upload, or why it cannot be.
(PickedFile?, String?) _checked(PlatformFile f) {
  final bytes = f.bytes;
  if (bytes == null || bytes.isEmpty) return (null, 'Dit bestand is leeg');
  if (bytes.length > 64 * 1024 * 1024) {
    return (null, 'Dit bestand is groter dan 64 MB');
  }
  return (PickedFile(f.name, bytes), null);
}

/// Asks before deleting [what]; [detail] says what goes with it.
Future<bool> confirmDelete(
    BuildContext context, String what, String detail) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Verwijder $what?'),
      content: Text(detail),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuleren')),
        FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Verwijderen')),
      ],
    ),
  );
  return ok ?? false;
}

/// A new geheim gremium, or the members of [gremium]. For a geheim gremium
/// the members are also who can read it: only they (and the clerk managing
/// it) see that it exists, when it meets and what is on its agenda.
class GremiumEditor extends StatefulWidget {
  const GremiumEditor({super.key, this.gremium});
  final String? gremium;

  static Route<String?> route([String? gremium]) => MaterialPageRoute(
      builder: (_) => GremiumEditor(gremium: gremium), fullscreenDialog: true);

  @override
  State<GremiumEditor> createState() => _GremiumEditorState();
}

class _GremiumEditorState extends State<GremiumEditor> {
  final _name = TextEditingController();
  final Set<String> _members = {};
  bool _saving = false;
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    final c = context.council;
    final g = c.gremium(widget.gremium);
    if (g != null) {
      _name.text = g.name;
      _members.addAll(g.members);
    } else {
      _members.add(c.drives.me);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final c = context.council;
    setState(() => _saving = true);
    try {
      final members = [
        for (final m in c.members)
          if (_members.contains(m.subject)) m.subject
      ];
      final String subject;
      if (widget.gremium == null) {
        subject = await c.createSecretGremium(_name.text, members: members);
      } else {
        subject = widget.gremium!;
        await c.setGremiumMembers(subject, members);
      }
      if (mounted) Navigator.of(context).pop(subject);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Opslaan lukte niet: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final g = c.gremium(widget.gremium);
    final secret = g?.secret ?? true;
    final canSave = !_saving &&
        _members.isNotEmpty &&
        (widget.gremium != null || _name.text.trim().isNotEmpty);
    return Scaffold(
      appBar: AppBar(
        title: Text(g == null ? 'Geheime commissie' : 'Leden ${g.name}'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: canSave ? _save : null,
              child: const Text('Bewaren'),
            ),
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Readable(
          width: 560,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (secret)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.visibility_off_outlined, color: om.ink),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Text(
                              'Alleen de leden zien dat deze commissie bestaat, '
                              'wanneer ze vergadert en wat er op de agenda staat. '
                              'Alles erin is geheim, ook stukken, stemmingen en '
                              'reacties. Jij houdt toegang om haar te beheren.'),
                        ),
                      ]),
                ),
              ),
            const SizedBox(height: 16),
            if (widget.gremium == null) ...[
              TextField(
                controller: _name,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                    labelText: 'Naam',
                    hintText: 'Bijvoorbeeld Commissie Stiekem',
                    hintMaxLines: 2),
              ),
              const SizedBox(height: 16),
            ],
            const SectionTitle('Leden'),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(children: [
                for (final m in c.members)
                  CheckboxListTile(
                    value: _members.contains(m.subject),
                    onChanged: (on) => setState(() => on == true
                        ? _members.add(m.subject)
                        : _members.remove(m.subject)),
                    title: Text(m.name),
                    subtitle: Text([m.role, m.party]
                        .where((s) => s.isNotEmpty)
                        .join(', ')),
                  ),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }
}
