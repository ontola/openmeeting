import 'package:flutter/material.dart' hide View;

import '../data/council.dart';
import 'common.dart';
import 'follow_ups.dart' show ExportButton;
import 'remarks.dart' show routeFor;
import 'theme.dart';

/// What the clerks did, by day, the latest first.
class ClerkLogScreen extends StatefulWidget {
  const ClerkLogScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const ClerkLogScreen());

  @override
  State<ClerkLogScreen> createState() => _ClerkLogScreenState();
}

class _ClerkLogScreenState extends State<ClerkLogScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    String by(LogEntry e) => c.member(e.by)?.name ?? 'Onbekend';
    final words = _query.toLowerCase().split(' ');
    final entries = [
      for (final e in c.clerkLog)
        if ('${e.name} ${e.aboutName} ${e.description} ${by(e)} '
                    '${fmtDate(e.at)}'
                .toLowerCase()
            case final text when words.every(text.contains))
          e
    ];
    // A day, or an entry of it.
    final rows = <Object>[];
    for (final (n, e) in entries.indexed) {
      if (n == 0 || fmtDate(entries[n - 1].at) != fmtDate(e.at)) {
        rows.add(fmtDate(e.at));
      }
      rows.add(e);
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Logboek'), actions: [
        if (entries.isNotEmpty)
          ExportButton(
            name: 'logboek',
            secret: true,
            rows: () => [
              const ['Wanneer', 'Wie', 'Wat', 'Onderwerp', 'Wijziging'],
              for (final e in entries)
                [
                  '${fmtDate(e.at)} ${fmtTime(e.at)}',
                  by(e),
                  e.name,
                  e.aboutName,
                  e.description,
                ],
            ],
          ),
      ]),
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        itemCount: rows.length + 1,
        itemBuilder: (context, n) {
          if (n == 0) {
            return Readable(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                        'Wat de griffie in de app heeft gewijzigd. Alleen de '
                        'griffie ziet dit. Wat in een fractie of privé '
                        'gebeurt, staat er niet in.',
                        style: TextStyle(color: om.muted, fontSize: 13)),
                    const SizedBox(height: 12),
                    TextField(
                      onChanged: (q) => setState(() => _query = q.trim()),
                      decoration: const InputDecoration(
                          labelText: 'Zoeken in logboek',
                          prefixIcon: Icon(Icons.search)),
                    ),
                    if (entries.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Center(
                            child: Text(_query.isEmpty
                                ? 'Er is nog niets gewijzigd.'
                                : 'Niets gevonden.')),
                      ),
                  ]),
            );
          }
          final row = rows[n - 1];
          if (row is! LogEntry) {
            return Readable(child: SectionTitle(row as String));
          }
          final about = row.about;
          final route = about == null ? null : routeFor(context, about);
          return Readable(
            child: Column(children: [
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                title: Text(row.aboutName.isEmpty ? row.name : row.aboutName,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text([
                  if (row.aboutName.isNotEmpty) row.name,
                  if (row.description.isNotEmpty) row.description,
                  '${fmtTime(row.at)} · ${by(row)}',
                ].join('\n')),
                trailing:
                    route == null ? null : const Icon(Icons.chevron_right),
                onTap: route == null
                    ? null
                    : () => Navigator.of(context).push(route),
              ),
              const Divider(),
            ]),
          );
        },
      ),
    );
  }
}
