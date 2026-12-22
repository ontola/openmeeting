import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/council.dart';
import '../data/models.dart';
import 'theme.dart';

/// Gives the screens below it the [Council] and rebuilds them when it changes.
class CouncilScope extends InheritedNotifier<Council> {
  const CouncilScope(
      {super.key, required Council council, required super.child})
      : super(notifier: council);

  static Council of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CouncilScope>()!.notifier!;
}

extension CouncilContext on BuildContext {
  Council get council => CouncilScope.of(this);
}

/// Runs a write and shows a short error when it fails.
Future<void> act(BuildContext context, Future<void> Function() run) async {
  try {
    await run();
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Dat lukte niet: $e')));
    }
  }
}

final _dayFmt = DateFormat('EEEE d MMMM', 'nl');
final _shortDay = DateFormat('EEE d MMM', 'nl');
final _dateFmt = DateFormat('d MMM y', 'nl');
final _timeFmt = DateFormat('HH:mm', 'nl');

String fmtTime(DateTime t) => _timeFmt.format(t);
String fmtShortDay(DateTime t) => _shortDay.format(t);

/// "donderdag 5 november 2026", also for today: for text that is kept.
String fmtFullDate(DateTime t) => DateFormat('EEEE d MMMM y', 'nl').format(t);

/// "5 nov 2026": with the year, for what spans years.
String fmtDate(DateTime t) => _dateFmt.format(t);

/// "januari 2027".
String fmtMonth(DateTime t) => DateFormat('MMMM y', 'nl').format(t);

/// "vandaag", "morgen", "donderdag 5 november".
String fmtDay(DateTime t, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final d = DateTime(t.year, t.month, t.day);
  final diff = d.difference(today).inDays;
  if (diff == 0) return 'vandaag';
  if (diff == 1) return 'morgen';
  if (diff == -1) return 'gisteren';
  return _dayFmt.format(t);
}

String capitalize(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

Color gremiumColor(Gremium? g) => Color(0xFF000000 | (g?.color ?? 0x6B6B6B));

/// A small coloured label.
class Tag extends StatelessWidget {
  const Tag(this.label, {super.key, this.color, this.background, this.icon});
  final String label;
  final Color? color;
  final Color? background;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final fg = color ?? context.om.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background ?? fg.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 4)
        ],
        // Wraps where large text (200%) leaves too little room.
        Flexible(
          child: Text(label,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: fg,
                  height: 1.2)),
        ),
      ]),
    );
  }
}

/// A round avatar with initials, in the party's tint.
class Initials extends StatelessWidget {
  const Initials(this.member, {super.key, this.size = 32, this.ring});
  final Member? member;
  final double size;
  final Color? ring;

  static const _partyTints = {
    'Groen Eemdal': Color(0xFF4C7A2A),
    'Eemdal Lokaal': Color(0xFF1F6FA8),
    'Liberaal Eemdal': Color(0xFFD08A1A),
    'Samen Sociaal': Color(0xFFC0392B),
    'Christelijk Eemdal': Color(0xFF6B4FA0),
  };

  @override
  Widget build(BuildContext context) {
    final tint = _partyTints[member?.party] ?? context.om.muted;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.16),
        shape: BoxShape.circle,
        border: ring == null ? null : Border.all(color: ring!, width: 2),
      ),
      child: Text(member?.initials ?? '?',
          style: TextStyle(
              fontSize: size * 0.38, fontWeight: FontWeight.w800, color: tint)),
    );
  }
}

/// A section title in a list.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text,
      {super.key, this.trailing, this.icon, this.color});
  final String text;
  final Widget? trailing;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.om.muted;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
      child: Row(children: [
        if (icon != null) ...[
          Icon(icon, size: 16, color: c),
          const SizedBox(width: 6)
        ],
        Expanded(
          child: Text(text.toUpperCase(),
              style: TextStyle(
                  fontSize: 12,
                  letterSpacing: 1.1,
                  fontWeight: FontWeight.w800,
                  color: c)),
        ),
        if (trailing != null) trailing!,
      ]),
    );
  }
}

String docKindLabel(DocKind k) => switch (k) {
      DocKind.voorstel => 'Voorstel',
      DocKind.besluitvormingsstuk => 'Besluit',
      DocKind.ingekomen_stuk => 'Ingekomen stuk',
      DocKind.mededeling => 'Mededeling',
      DocKind.motie => 'Motie',
      DocKind.amendement => 'Amendement',
      DocKind.bijlage => 'Bijlage',
    };

/// Fits [child] to a readable width on a tablet or desktop.
class Readable extends StatelessWidget {
  const Readable({super.key, required this.child, this.width = 760});
  final Widget child;
  final double width;
  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width), child: child),
      );
}

/// The label for besloten or geheim; nothing for openbaar.
class SecrecyTag extends StatelessWidget {
  const SecrecyTag(this.secrecy, {super.key});
  final Secrecy secrecy;
  @override
  Widget build(BuildContext context) => switch (secrecy) {
        Secrecy.openbaar => const SizedBox.shrink(),
        Secrecy.besloten => const Tag('Besloten',
            icon: Icons.lock_outline, color: Color(0xFFB26A00)),
        Secrecy.geheim =>
          Tag('Geheim', icon: Icons.lock, color: context.om.live),
      };
}

String secrecyLabel(Secrecy s) => switch (s) {
      Secrecy.openbaar => 'Openbaar',
      Secrecy.besloten => 'Besloten',
      Secrecy.geheim => 'Geheim',
    };

/// The clerk's menu to make something openbaar, besloten or geheim.
class SecrecyMenu extends StatelessWidget {
  const SecrecyMenu({super.key, required this.current, required this.onPick});
  final Secrecy current;
  final Future<void> Function(Secrecy) onPick;
  @override
  Widget build(BuildContext context) => PopupMenuButton<Secrecy>(
        tooltip: 'Openbaarheid (griffie)',
        initialValue: current,
        onSelected: (s) => act(context, () => onPick(s)),
        itemBuilder: (_) => [
          const PopupMenuItem(
              enabled: false, child: Text('Openbaarheid (griffie)')),
          for (final s in Secrecy.values)
            CheckedPopupMenuItem(
                value: s, checked: s == current, child: Text(secrecyLabel(s))),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(
                current == Secrecy.openbaar
                    ? Icons.lock_open
                    : Icons.lock_outline,
                size: 18),
            const SizedBox(width: 4),
            Text(secrecyLabel(current)),
            const Icon(Icons.arrow_drop_down, size: 18),
          ]),
        ),
      );
}

/// A file's size as people say it: 840 kB, 2,4 MB.
String fmtSize(int bytes) {
  if (bytes < 1024) return '$bytes bytes';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} kB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1).replaceAll('.', ',')} MB';
}

/// The icon for a file of [mimetype].
IconData fileIcon(String mimetype) => switch (mimetype) {
      'application/pdf' => Icons.picture_as_pdf_outlined,
      final m when m.startsWith('image/') => Icons.image_outlined,
      final m when m.startsWith('audio/') => Icons.audio_file_outlined,
      final m when m.startsWith('video/') => Icons.video_file_outlined,
      final m
          when m.contains('sheet') || m.contains('excel') || m == 'text/csv' =>
        Icons.table_chart_outlined,
      final m when m.contains('presentation') || m.contains('powerpoint') =>
        Icons.slideshow_outlined,
      _ => Icons.insert_drive_file_outlined,
    };

/// What kind of file it is, in words: "PDF", "Afbeelding", "Word-document".
String fileKindLabel(String mimetype, String filename) {
  final m = mimetype;
  if (m == 'application/pdf') return 'PDF';
  if (m.startsWith('image/')) return 'Afbeelding';
  if (m.startsWith('audio/')) return 'Geluid';
  if (m.startsWith('video/')) return 'Video';
  if (m.contains('wordprocessing') || m == 'application/msword') {
    return 'Word-document';
  }
  if (m.contains('spreadsheet') || m.contains('excel')) return 'Spreadsheet';
  if (m.contains('presentation') || m.contains('powerpoint')) {
    return 'Presentatie';
  }
  if (m.startsWith('text/')) return 'Tekst';
  final ext = filename.contains('.') ? filename.split('.').last : '';
  return ext.isEmpty ? 'Bestand' : ext.toUpperCase();
}

/// The last row of a list for the clerk: add one.
class AddTile extends StatelessWidget {
  const AddTile(
      {super.key,
      required this.icon,
      required this.label,
      required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        leading: Icon(icon, color: context.om.seal),
        title: Text(label,
            style:
                TextStyle(color: context.om.seal, fontWeight: FontWeight.w700)),
        onTap: onTap,
      );
}

/// A filter as a chip with a menu of its options.
class MenuChip<T> extends StatelessWidget {
  const MenuChip({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.options,
    required this.onPick,
  });
  final IconData icon;
  final String label;
  final bool active;
  final List<(T, String)> options;
  final void Function(T) onPick;

  @override
  Widget build(BuildContext context) => MenuAnchor(
        menuChildren: [
          for (final (v, l) in options)
            MenuItemButton(onPressed: () => onPick(v), child: Text(l)),
        ],
        builder: (context, controller, _) => FilterChip(
          avatar: Icon(icon, size: 18),
          label: Text(label),
          selected: active,
          showCheckmark: false,
          onSelected: (_) =>
              controller.isOpen ? controller.close() : controller.open(),
        ),
      );
}

/// A dialog with [fields] that stays open, with the reason, when [save]
/// fails. Bewaren works once [required] is filled in.
Future<void> showForm(
  BuildContext context, {
  required String title,
  required TextEditingController required,
  required List<Widget> Function(BuildContext, StateSetter) fields,
  required Future<void> Function() save,
}) {
  String? error;
  return showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ...fields(context, setState),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                ),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Annuleren')),
          ListenableBuilder(
            listenable: required,
            builder: (context, _) => FilledButton(
              onPressed: required.text.trim().isEmpty
                  ? null
                  : () async {
                      try {
                        await save();
                        if (context.mounted) Navigator.pop(context);
                      } catch (e) {
                        if (!context.mounted) return;
                        setState(() => error = e is ArgumentError
                            ? '${e.message}'
                            : 'Bewaren lukte niet: $e');
                      }
                    },
              child: const Text('Bewaren'),
            ),
          ),
        ],
      ),
    ),
  );
}
