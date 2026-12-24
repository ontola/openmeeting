import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/council.dart';
import '../data/join.dart';
import '../data/models.dart';
import '../data/rights.dart';
import 'app.dart';
import 'common.dart';
import 'people_edit.dart';
import 'theme.dart';

/// The clerk's list of people: what each one is (griffie, raadslid, college,
/// fractie, or more than one), whether they joined, and a join link to send them.
class PeopleScreen extends StatelessWidget {
  const PeopleScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = CouncilScope.of(context);
    final config = AppConfig.of(context);
    final om = context.om;
    return Scaffold(
      appBar: AppBar(title: const Text('Leden en rollen')),
      body: ListView(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Text(
              'Een rol bepaalt wat iemand kan lezen. Iemand kan er meer '
              'hebben. Besloten stukken '
              'lezen griffie, raadsleden en college; fractieleden lezen wat '
              'openbaar is en hun eigen fractie.',
              style: TextStyle(color: om.muted)),
        ),
        if (config.putOnServer != null) _PutOnServer(config.putOnServer!),
        AddTile(
            icon: Icons.person_add_outlined,
            label: 'Lid toevoegen',
            onTap: () => Navigator.of(context).push(MemberEditor.route())),
        for (final m in c.members) _member(context, c, config, m),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 32),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [SectionTitle('Gremia en fracties'), GremiaCard()]),
        ),
      ]),
    );
  }

  Widget _member(BuildContext context, Council c, AppConfig config, Member m) {
    final about = Text([
      if (m.party.isNotEmpty) m.party,
      c.joined(m.subject) ? 'gekoppeld' : 'nog niet gekoppeld',
    ].join(' · '));
    final controls = Row(mainAxisSize: MainAxisSize.min, children: [
      _RolesMenu(m),
      if (config.invite != null)
        IconButton(
          tooltip: 'Uitnodiging voor ${m.name}',
          icon: const Icon(Icons.link),
          onPressed: () => _invite(context, c, config, m),
        ),
    ]);
    // Under the name when there is no room beside it.
    final below = MediaQuery.sizeOf(context).width < 360 * context.textScale;
    return ListTile(
      onTap: () => Navigator.of(context).push(MemberEditor.route(m.subject)),
      title: Text(m.name),
      subtitle: below
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [about, controls])
          : about,
      trailing: below ? null : controls,
    );
  }

  Future<void> _invite(
      BuildContext context, Council c, AppConfig config, Member m) async {
    final caucus = c.caucusFor(m.subject);
    if (caucus == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              'Geen fractiedrive voor ${m.party.isEmpty ? m.name : m.party}.')));
      return;
    }
    final claim = await c.claimFor(m.subject);
    final made = await config.invite!(claim);
    if (made == null || !context.mounted) return;
    final join = JoinLink(
        server: made.server,
        invite: made.invite,
        council: c.drives.council,
        caucus: caucus,
        member: m.subject);
    final web = config.webApp;
    final link = web == null ? join.encode() : join.encodeWeb(web);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Uitnodiging voor ${m.name}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Stuur deze link. Wie hem in OpenMeeting opent, wordt aan deze '
              'kaart gekoppeld. De link werkt één keer en twee weken lang.'
              '${web == null ? '' : ' Hij opent in de browser; in de app kun je hem plakken.'}'),
          const SizedBox(height: 12),
          SelectableText(link, style: const TextStyle(fontSize: 12)),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Sluiten')),
          FilledButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: link));
              Navigator.pop(context);
            },
            child: const Text('Kopiëren'),
          ),
        ],
      ),
    );
  }
}

/// What [member] is, and a menu to give or take a role. No roles: no access.
class _RolesMenu extends StatelessWidget {
  const _RolesMenu(this.member);
  final Member member;

  @override
  Widget build(BuildContext context) {
    final c = CouncilScope.of(context);
    final roles = c.rolesOf(member);
    final all = [for (final a in roles) a.label];
    final style = Theme.of(context).textTheme.bodyMedium;
    return MergeSemantics(
        child: Semantics(
            button: true,
            child: PopupMenuButton<MemberAccess>(
              tooltip: 'Rollen van ${member.name}',
              onSelected: (a) => act(
                  context,
                  () => c.setRoles(
                      member.subject,
                      roles.contains(a)
                          ? roles.difference({a})
                          : {...roles, a})),
              itemBuilder: (_) => [
                for (final a in MemberAccess.values)
                  CheckedPopupMenuItem(
                      value: a,
                      checked: roles.contains(a),
                      child: Text(a.label)),
              ],
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(
                      switch (all) {
                        [] => 'Geen toegang',
                        [final one] => one,
                        [final one, ...final more] => '$one +${more.length}',
                      },
                      semanticsLabel: all.isEmpty ? null : all.join(', '),
                      style: style),
                  const Icon(Icons.arrow_drop_down),
                ]),
              ),
            )));
  }
}

/// A council on this device only: members can be invited once the clerk put
/// it on the municipality's server.
class _PutOnServer extends StatefulWidget {
  const _PutOnServer(this.putOnServer);
  final Future<String?> Function() putOnServer;
  @override
  State<_PutOnServer> createState() => _PutOnServerState();
}

class _PutOnServerState extends State<_PutOnServer> {
  bool _busy = false;
  String? _note;

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _note = null;
    });
    String? note;
    try {
      note = await widget.putOnServer();
    } catch (e) {
      note = 'Dat lukte niet: $e';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _note = note;
    });
  }

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Deze gemeente staat alleen op dit toestel',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
              'Zet haar op de server van je gemeente om leden uit te nodigen. '
              'Daarna synchroniseert elk toestel de drives die het mag lezen.',
              style: TextStyle(color: om.muted)),
          if (_note != null) ...[
            const SizedBox(height: 8),
            Semantics(
              container: true,
              liveRegion: true,
              child: Text(_note!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _go,
            icon: _busy
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.cloud_upload_outlined),
            label: Text(_busy ? 'Bezig…' : 'Op de server zetten'),
          ),
        ]),
      ),
    );
  }
}
