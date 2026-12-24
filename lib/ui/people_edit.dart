import 'package:flutter/material.dart';

import '../data/council.dart';
import '../data/models.dart';
import '../data/rights.dart';
import 'common.dart';
import 'follow_ups.dart';
import 'manage.dart';
import 'picture.dart';
import 'theme.dart';

String gremiumKindLabel(GremiumKind k) => switch (k) {
      GremiumKind.raad => 'Raad',
      GremiumKind.commissie => 'Commissie',
      GremiumKind.fractie => 'Fractie',
      GremiumKind.college => 'College',
    };

/// What went wrong, in the words of the check that stopped it.
void _failed(BuildContext context, Object e) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(switch (e) {
      StateError s => s.message,
      ArgumentError a => '${a.message}',
      _ => 'Dat lukte niet: $e',
    })));

/// The card of a member, for the clerk: new, or [member] to change, block or
/// remove.
class MemberEditor extends StatefulWidget {
  const MemberEditor({super.key, this.member});
  final String? member;

  static Route<void> route([String? member]) => MaterialPageRoute(
      builder: (_) => MemberEditor(member: member), fullscreenDialog: true);

  @override
  State<MemberEditor> createState() => _MemberEditorState();
}

class _MemberEditorState extends State<MemberEditor> {
  final _name = TextEditingController();
  final _role = TextEditingController();
  String _party = '';
  final Set<MemberAccess> _roles = {};
  final Set<String> _gremia = {};

  /// The photo as it will be saved, once one was picked or taken away.
  PickedFile? _photo;
  bool _newPhoto = false;
  bool _hasPhoto = false;
  bool _saving = false;
  bool _init = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_init) return;
    _init = true;
    final c = context.council;
    final m = c.member(widget.member);
    if (m == null) {
      _role.text = 'Raadslid';
      _roles.add(MemberAccess.raadslid);
      _gremia.addAll([
        for (final g in c.gremia)
          if (g.kind == GremiumKind.raad && !g.secret) g.subject
      ]);
      return;
    }
    _name.text = m.name;
    _hasPhoto = c.photoOf(m) != null;
    _role.text = m.role;
    _party = m.party;
    _roles.addAll(c.rolesOf(m));
    _gremia.addAll([
      for (final g in c.gremia)
        if (g.members.contains(m.subject)) g.subject
    ]);
  }

  @override
  void dispose() {
    _name.dispose();
    _role.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() run) async {
    final nav = Navigator.of(context);
    setState(() => _saving = true);
    try {
      await run();
      nav.pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _failed(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final id = widget.member;
    final parties = {
      for (final g in c.gremia)
        if (g.kind == GremiumKind.fractie) g.name,
      for (final m in c.members)
        if (m.party.isNotEmpty) m.party,
    }.toList()
      ..sort();
    final gremia = [
      for (final g in c.gremia)
        if (!g.secret && g.kind != GremiumKind.fractie) g
    ];
    final blocked = id == null ? null : c.removeBlocked(id);
    return Scaffold(
      appBar: AppBar(title: const Text('Lid'), actions: [
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: ListenableBuilder(
            listenable: _name,
            builder: (_, __) => FilledButton(
              onPressed: _saving || _name.text.trim().isEmpty
                  ? null
                  : () => _run(() async {
                        var member = id;
                        if (member == null) {
                          member = await c.addMember(
                              name: _name.text,
                              role: _role.text,
                              party: _party,
                              roles: _roles,
                              gremia: _gremia);
                        } else {
                          await c.updateMember(member,
                              name: _name.text,
                              role: _role.text,
                              party: _party,
                              roles: _roles,
                              gremia: _gremia);
                        }
                        if (_newPhoto) await c.setPhoto(member, _photo);
                      }),
              child: const Text('Bewaren'),
            ),
          ),
        ),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Readable(
          width: 560,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              controller: _name,
              autofocus: id == null,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Naam'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _role,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                  labelText: 'Functie', hintText: 'Raadslid'),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _party,
              decoration: const InputDecoration(labelText: 'Fractie'),
              items: [
                const DropdownMenuItem(value: '', child: Text('Geen')),
                for (final p in parties)
                  DropdownMenuItem(value: p, child: Text(p)),
              ],
              onChanged: (p) => setState(() => _party = p ?? ''),
            ),
            const SizedBox(height: 16),
            const SizedBox(height: 16),
            PictureField(
              label: 'Foto',
              has: _hasPhoto,
              size: 256,
              preview: _newPhoto && _photo != null
                  ? ClipOval(
                      child: Image.memory(_photo!.bytes,
                          width: 56, height: 56, fit: BoxFit.cover))
                  : _hasPhoto
                      ? Initials(c.member(id), size: 56)
                      : Icon(Icons.account_circle_outlined,
                          size: 56, color: om.muted),
              onChanged: (f) => setState(() {
                _photo = f;
                _newPhoto = true;
                _hasPhoto = f != null;
              }),
            ),
            const SectionTitle('Rollen'),
            Wrap(spacing: 8, children: [
              for (final a in MemberAccess.values)
                FilterChip(
                  label: Text(a.label),
                  selected: _roles.contains(a),
                  onSelected: (on) =>
                      setState(() => on ? _roles.add(a) : _roles.remove(a)),
                ),
            ]),
            const SizedBox(height: 4),
            Text(
                _roles.isEmpty
                    ? 'Zonder rol heeft deze persoon geen toegang.'
                    : 'Bij meer rollen tellen de rechten op.',
                style: TextStyle(color: om.muted, fontSize: 13)),
            const SectionTitle('Lid van'),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(children: [
                for (final g in gremia)
                  CheckboxListTile(
                    value: _gremia.contains(g.subject),
                    title: Text(g.name),
                    onChanged: (on) => setState(() => on == true
                        ? _gremia.add(g.subject)
                        : _gremia.remove(g.subject)),
                  ),
              ]),
            ),
            if (id != null) ...[
              const SizedBox(height: 20),
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.badge_outlined, size: 18),
                  label: const Text('Gegevens van deze persoon'),
                  onPressed: () =>
                      Navigator.of(context).push(PersonalDataScreen.route(id)),
                ),
                if (blocked == null)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('Verwijderen'),
                    onPressed: _saving
                        ? null
                        : () async {
                            if (await confirmDelete(context, 'dit lid',
                                    'De kaart en de toegang gaan weg.') &&
                                mounted) {
                              await _run(() => c.removeMember(id));
                            }
                          },
                  ),
              ]),
              if (blocked != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('Verwijderen kan niet. $blocked',
                      style: TextStyle(color: om.muted, fontSize: 13)),
                ),
            ],
          ]),
        ),
      ]),
    );
  }
}

/// What the app keeps about somebody, to look into or hand over.
class PersonalDataScreen extends StatelessWidget {
  const PersonalDataScreen({super.key, required this.member});
  final String member;

  static Route<void> route(String member) =>
      MaterialPageRoute(builder: (_) => PersonalDataScreen(member: member));

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final data = c.personalData(member);
    return Scaffold(
      appBar: AppBar(title: const Text('Persoonsgegevens'), actions: [
        ExportButton(
          name: 'persoonsgegevens',
          secret: true,
          rows: () => [
            const ['Soort', 'Gegeven', 'Datum'],
            for (final (kind, text, at) in data) [kind, text, at ?? ''],
          ],
        ),
      ]),
      body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: [
            Readable(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                        'Alles over deze persoon wat jij kunt lezen. Wat in een '
                        'fractie of privé is geschreven, ziet de griffie niet en '
                        'staat hier dus niet bij.',
                        style: TextStyle(color: om.muted, fontSize: 13)),
                    const SizedBox(height: 12),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(children: [
                        for (final (n, (kind, text, at)) in data.indexed) ...[
                          if (n > 0) const Divider(),
                          ListTile(
                            title: Text(text),
                            subtitle: Text([kind, if (at != null) fmtDate(at)]
                                .join(' · ')),
                          ),
                        ],
                      ]),
                    ),
                  ]),
            ),
          ]),
    );
  }
}

/// The gremia and fracties, below the people.
class GremiaCard extends StatelessWidget {
  const GremiaCard({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        for (final g in c.gremia) ...[
          ListTile(
            leading: SizedBox(
                width: 24,
                child: Center(
                    child: CircleAvatar(
                        radius: 6, backgroundColor: gremiumColor(g)))),
            title: Text(g.name),
            subtitle: Text([
              gremiumKindLabel(g.kind),
              g.members.length == 1 ? '1 lid' : '${g.members.length} leden',
              if (g.secret) 'geheim',
            ].join(' · ')),
            trailing: PopupMenuButton<void Function()>(
              tooltip: 'Beheren: ${g.name}',
              icon: const Icon(Icons.more_vert),
              onSelected: (run) => run(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: () => editGremium(context, g),
                  child: const ListTile(
                      leading: Icon(Icons.edit_outlined),
                      title: Text('Naam wijzigen')),
                ),
                // A fractie's members follow from the party on their cards.
                if (g.kind != GremiumKind.fractie)
                  PopupMenuItem(
                    value: () => Navigator.of(context)
                        .push(GremiumEditor.route(g.subject)),
                    child: const ListTile(
                        leading: Icon(Icons.groups_outlined),
                        title: Text('Leden kiezen')),
                  ),
                PopupMenuItem(
                  value: () => _remove(context, g),
                  child: const ListTile(
                      leading: Icon(Icons.delete_outline),
                      title: Text('Verwijderen')),
                ),
              ],
            ),
          ),
          const Divider(),
        ],
        AddTile(
            icon: Icons.group_add_outlined,
            label: 'Gremium of fractie toevoegen',
            onTap: () => editGremium(context)),
      ]),
    );
  }

  Future<void> _remove(BuildContext context, Gremium g) async {
    final c = context.council;
    final blocked = c.removeGremiumBlocked(g.subject);
    if (blocked != null) {
      _failed(context, StateError('Verwijderen kan niet. $blocked'));
      return;
    }
    if (!await confirmDelete(context, g.name, 'De leden blijven bestaan.') ||
        !context.mounted) {
      return;
    }
    await act(context, () => c.removeGremium(g.subject));
  }
}

/// A new gremium, or another name for [g].
Future<void> editGremium(BuildContext context, [Gremium? g]) {
  final c = context.council;
  final name = TextEditingController(text: g?.name);
  var kind = GremiumKind.commissie;
  return showForm(
    context,
    title: g == null ? 'Gremium toevoegen' : 'Naam wijzigen',
    required: name,
    fields: (context, setState) => [
      TextField(
        controller: name,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Naam'),
      ),
      if (g == null) ...[
        const SizedBox(height: 16),
        DropdownButtonFormField<GremiumKind>(
          isExpanded: true,
          initialValue: kind,
          decoration: const InputDecoration(labelText: 'Soort'),
          items: [
            for (final k in GremiumKind.values)
              DropdownMenuItem(value: k, child: Text(gremiumKindLabel(k))),
          ],
          onChanged: (k) => setState(() => kind = k ?? kind),
        ),
        const SizedBox(height: 8),
        Text(
            kind == GremiumKind.fractie
                ? 'Een fractie krijgt een eigen afgeschermde ruimte. Kies haar '
                    'daarna op de kaart van elk lid.'
                : 'Daarna kies je de leden. Een geheime commissie maak je bij '
                    'een nieuwe vergadering.',
            style: TextStyle(color: context.om.muted, fontSize: 13)),
      ],
    ],
    save: () => g == null
        ? c.addGremium(name.text, kind)
        : c.renameGremium(g.subject, name.text),
  );
}
