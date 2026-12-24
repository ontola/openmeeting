import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../data/archive_export.dart';
import '../data/open_export.dart';
import 'common.dart';
import 'publication_section.dart';
import 'theme.dart';

/// Everything openbaar as a file for another system.
class ExportScreen extends StatelessWidget {
  const ExportScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const ExportScreen());

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    Widget tile(IconData icon, String title, String subtitle, String file,
            Uint8List Function(OpenExport) bytes) =>
        ListTile(
          leading: SizedBox(width: 40, child: Icon(icon)),
          title:
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.download_outlined),
          onTap: () => act(
              context,
              () => FilePicker.saveFile(
                  dialogTitle: 'Gegevens opslaan',
                  fileName: file,
                  bytes: bytes(OpenExport(c)))),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Gegevens exporteren')),
      body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: [
            Readable(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                        'Vergaderingen, agendapunten, stukken, stemmingen, '
                        'opnames, moties, toezeggingen en vragen. Alleen wat '
                        'openbaar is; besloten en geheim gaan niet mee.',
                        style: TextStyle(color: context.om.muted)),
                    const SizedBox(height: 12),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(children: [
                        tile(
                            Icons.table_chart_outlined,
                            'Tabellen (CSV)',
                            'Voor een rapportage of een SQL-database: een bestand '
                                'per tabel, met vaste ids',
                            'openmeeting-tabellen.zip',
                            (e) => e.tables()),
                        const Divider(),
                        tile(
                            Icons.data_object,
                            'JSON',
                            'Met de veldnamen van Open Raadsinformatie',
                            'openmeeting.json',
                            (e) => e.json()),
                        const Divider(),
                        tile(Icons.code, 'XML', 'Dezelfde gegevens als XML',
                            'openmeeting.xml', (e) => e.xml()),
                      ]),
                    ),
                    if (c.isClerk) const PublicationSection(),
                    if (ArchiveExport.years(c) case final years
                        when years.isNotEmpty) ...[
                      const SectionTitle('Voor het archief'),
                      Text(
                          'Gehouden vergaderingen met hun stukken, en bij elk '
                          'stuk de metadata in MDTO. De bestanden zijn zoals ze '
                          'zijn geüpload. Van een opname gaat alleen het adres '
                          'mee.',
                          style: TextStyle(color: context.om.muted)),
                      const SizedBox(height: 12),
                      Card(
                        clipBehavior: Clip.antiAlias,
                        child: Column(children: [
                          for (final (n, y) in years.entries.indexed) ...[
                            if (n > 0) const Divider(),
                            ListTile(
                              leading: const SizedBox(
                                  width: 40,
                                  child: Icon(Icons.inventory_2_outlined)),
                              title: Text('${y.key}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700)),
                              subtitle: Text(y.value == 1
                                  ? '1 vergadering'
                                  : '${y.value} vergaderingen'),
                              trailing: const Icon(Icons.download_outlined),
                              onTap: () => _archive(context, y.key),
                            ),
                          ],
                        ]),
                      ),
                    ],
                  ]),
            ),
          ]),
    );
  }

  Future<void> _archive(BuildContext context, int year) =>
      act(context, () async {
        final messenger = ScaffoldMessenger.of(context);
        final export = ArchiveExport(context.council);
        final bytes = await export.year(year);
        await FilePicker.saveFile(
            dialogTitle: 'Archiefpakket opslaan',
            fileName: 'archief-$year.zip',
            bytes: bytes);
        final n = export.missing.length;
        if (n == 0) return;
        messenger.showSnackBar(SnackBar(
            content: Text('Van ${n == 1 ? '1 stuk' : '$n stukken'} is hier '
                'geen bestand. Welke dat zijn, staat in ontbreekt.txt.')));
      });
}
