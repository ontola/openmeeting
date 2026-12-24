import 'package:atomic_sync/atomic_sync.dart' show Comment, Props;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/council.dart';
import '../data/models.dart';
import '../data/ns.dart';
import 'agenda_item_screen.dart';
import 'audience.dart';
import 'common.dart';
import 'document_screen.dart';
import 'meeting_screen.dart';
import 'meldingen_screen.dart';
import 'pdf_screen.dart' show pdfSourceOf;
import 'submissions.dart';
import 'theme.dart';

/// Comments (reacties) on anything: a button with the count, a panel with the
/// conversation (a side panel on a tablet, a sheet on a phone), the list of
/// comments addressed to me, and how to open what a comment is about.

/// A speech-bubble button with the number of comments on [about].
class RemarksButton extends StatelessWidget {
  const RemarksButton(
      {super.key, required this.about, required this.title, this.onSpot});
  final String about;
  final String title;

  /// Shows where a comment placed on the PDF sits (see [RemarksThread]).
  final void Function(Remark remark)? onSpot;

  @override
  Widget build(BuildContext context) {
    final n = context.council.remarkCount(about);
    return Tooltip(
      message: n == 0 ? 'Reageren' : '$n ${n == 1 ? 'reactie' : 'reacties'}',
      child: Semantics(
          button: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => showRemarks(context,
                about: about, title: title, onSpot: onSpot),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: n == 0
                    ? Icon(Icons.chat_bubble_outline,
                        color: context.om.ink, size: 22)
                    // The tooltip already says how many.
                    : ExcludeSemantics(child: RemarkCount(n, large: true)),
              ),
            ),
          )),
    );
  }
}

/// How many comments there are, the same everywhere: the speech bubble and
/// the number on the caucus green. In lists it is only shown; in a title bar
/// [RemarksButton] makes it open the comments.
class RemarkCount extends StatelessWidget {
  const RemarkCount(this.n, {super.key, this.large = false});
  final int n;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    return Semantics(
        label: '$n ${n == 1 ? 'reactie' : 'reacties'}',
        excludeSemantics: true,
        child: Container(
          padding: EdgeInsets.symmetric(
              horizontal: large ? 10 : 8, vertical: large ? 6 : 3),
          decoration: BoxDecoration(
            color: om.caucus,
            borderRadius: BorderRadius.circular(large ? 10 : 6),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.chat_bubble_outline,
                size: large ? 16 : 13, color: om.caucusInk),
            const SizedBox(width: 4),
            Text('$n',
                style: TextStyle(
                    fontSize: large ? 14 : 12,
                    fontWeight: FontWeight.w700,
                    color: om.caucusInk,
                    height: 1.2)),
          ]),
        ));
  }
}

/// Opens the comments on [about]: beside the content on a wide screen, as a
/// sheet from below on a phone.
Future<void> showRemarks(BuildContext context,
    {required String about,
    required String title,
    String? focus,
    void Function(Remark remark)? onSpot}) {
  final wide = MediaQuery.sizeOf(context).width >= 900;
  final panel =
      _RemarksPanel(about: about, title: title, focus: focus, onSpot: onSpot);
  if (wide) {
    return showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Sluiten',
      barrierColor: Colors.black26,
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (context, _, __) => Align(
        alignment: Alignment.centerRight,
        child: Material(
          elevation: 8,
          color: context.om.paper,
          child: SizedBox(width: 440, height: double.infinity, child: panel),
        ),
      ),
      transitionBuilder: (context, a, _, child) => SlideTransition(
        position: Tween(begin: const Offset(1, 0), end: Offset.zero)
            .animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: child,
      ),
    );
  }
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.om.paper,
    builder: (context) =>
        FractionallySizedBox(heightFactor: 0.88, child: panel),
  );
}

class _RemarksPanel extends StatelessWidget {
  const _RemarksPanel(
      {required this.about, required this.title, this.focus, this.onSpot});
  final String about;
  final String title;
  final String? focus;
  final void Function(Remark remark)? onSpot;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 4, 0),
          child: Row(children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Heading(Text('Reacties',
                        style: Theme.of(context).textTheme.titleLarge)),
                    Text(title,
                        maxLines: context.lines(1),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: context.om.muted)),
                  ]),
            ),
            IconButton(
              tooltip: 'Sluiten',
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close),
            ),
          ]),
        ),
        Expanded(
            child: RemarksThread(
                about: about,
                focus: focus,
                scroll: true,
                // Close the sheet so the spot on the PDF can be seen.
                onSpot: onSpot == null
                    ? null
                    : (r) {
                        Navigator.of(context).pop();
                        onSpot!(r);
                      })),
      ]),
    );
  }
}

/// The comments on [about] with a box to write one. [scroll]: a list of its
/// own (in a panel), else part of the page around it.
class RemarksThread extends StatefulWidget {
  const RemarksThread(
      {super.key,
      required this.about,
      this.focus,
      this.scroll = false,
      this.onSpot});
  final String about;
  final String? focus;
  final bool scroll;

  /// For a comment placed on the PDF (a note): shows its spot. Without it
  /// the page is only named.
  final void Function(Remark remark)? onSpot;

  @override
  State<RemarksThread> createState() => _RemarksThreadState();
}

class _RemarksThreadState extends State<RemarksThread> {
  final _text = TextEditingController();
  late final _field = FocusNode(onKeyEvent: _onKey);

  /// On a keyboard, Enter posts (or picks the first @-suggestion) and
  /// Shift+Enter adds a line. Not while an input method is composing.
  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent ||
        (e.logicalKey != LogicalKeyboardKey.enter &&
            e.logicalKey != LogicalKeyboardKey.numpadEnter) ||
        HardwareKeyboard.instance.isShiftPressed ||
        _text.value.composing.isValid) {
      return KeyEventResult.ignored;
    }
    final first = _suggestions.firstOrNull;
    if (first != null) {
      _pick(first);
    } else if (_text.text.trim().isNotEmpty) {
      _send();
    }
    return KeyEventResult.handled;
  }

  /// Members matching the `@woord` being typed.
  List<Member> get _suggestions {
    final query = _mentionQuery;
    if (query == null) return const [];
    final c = context.council;
    return [
      for (final m in c.members)
        if (m.subject != c.drives.me &&
            m.name.toLowerCase().contains(query.toLowerCase()))
          m
    ].take(6).toList();
  }

  /// The comments seen so far, to scroll to the one I just placed.
  Set<String>? _seen;
  String? _justPosted;

  /// Picked by the member; until then the default for [widget.about].
  Audience? _pickedAudience;
  Remark? _replyTo;
  Remark? _editing;

  /// Members picked in the mention list, by the `@Naam` shown in the field.
  final Map<String, Member> _picked = {};

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    _field.dispose();
    super.dispose();
  }

  /// The `@woord` being typed before the cursor, if any.
  String? get _mentionQuery {
    final sel = _text.selection;
    if (!sel.isValid || !sel.isCollapsed) return null;
    final before = _text.text.substring(0, sel.baseOffset);
    final m =
        RegExp(r'(?:^|\s)@([\p{L}\-]*)$', unicode: true).firstMatch(before);
    return m?.group(1);
  }

  void _pick(Member m) {
    final sel = _text.selection.baseOffset;
    final before = _text.text.substring(0, sel);
    final at = before.lastIndexOf('@');
    final label = '@${m.name}';
    final text =
        '${_text.text.substring(0, at)}$label ${_text.text.substring(sel)}';
    _picked[label] = m;
    _text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: at + label.length + 1),
    );
    _field.requestFocus();
  }

  /// The members mentioned in the field now.
  List<Member> get _mentioned => [
        for (final e in _picked.entries)
          if (_text.text.contains(e.key)) e.value
      ];

  Audience get _to =>
      _pickedAudience ?? Audience(context.council.defaultChannel(widget.about));

  Audience get _effectiveTo => _replyTo?.to ?? _editing?.to ?? _to;

  String _markup() {
    var out = _text.text.trim();
    final labels = _picked.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final label in labels) {
      final m = _picked[label]!;
      out = out.replaceAll(label, Comment.mention(m.agent, m.name));
    }
    return out;
  }

  Future<void> _send() async {
    final c = context.council;
    final text = _markup();
    if (text.isEmpty) return;
    final editing = _editing;
    final replyTo = _replyTo;
    setState(() {
      _text.clear();
      _picked.clear();
      _editing = null;
      _replyTo = null;
    });
    await act(context, () async {
      if (editing != null) {
        await c.editRemark(editing.id, text);
      } else {
        await c.postRemark(widget.about, text, to: _to, replyTo: replyTo?.id);
      }
    });
  }

  void _startEdit(Remark r) {
    final c = context.council;
    _picked.clear();
    final plain = r.text.replaceAllMapped(
        RegExp(r'\[@[^\]]*?id="([^"]+)"[^\]]*?label="([^"]*)"[^\]]*\]'), (m) {
      final who = c.memberByAgent(m.group(1));
      final label = '@${m.group(2)}';
      if (who != null) _picked[label] = who;
      return label;
    });
    setState(() {
      _editing = r;
      _replyTo = null;
      _text.text = plain;
    });
    _field.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final all = c.remarks(widget.about);
    final seen = _seen;
    _seen = {for (final r in all) r.id};
    if (seen != null) {
      for (final r in all) {
        // Mine and new here: placed from the box or from a pin on the PDF.
        if (r.mine && !seen.contains(r.id)) _justPosted = r.id;
      }
    }
    final ids = {for (final r in all) r.id};
    String rootOf(Remark r) {
      var cur = r;
      for (var i = 0; i < 20; i++) {
        final up = cur.replyTo;
        if (up == null || !ids.contains(up)) return cur.id;
        cur = all.firstWhere((x) => x.id == up);
      }
      return cur.id;
    }

    final roots = [
      for (final r in all)
        if (rootOf(r) == r.id) r
    ];
    final replies = <String, List<Remark>>{};
    for (final r in all) {
      final root = rootOf(r);
      if (root != r.id) (replies[root] ??= []).add(r);
    }

    final list = <Widget>[
      if (all.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text('Nog geen reacties. Begin het gesprek.',
              style: TextStyle(color: om.muted)),
        ),
      for (final r in roots) ...[
        _Bubble(
          remark: r,
          highlight: r.id == widget.focus,
          reveal: r.id == _justPosted,
          onSpot: widget.onSpot,
          onReply: () {
            setState(() {
              _replyTo = r;
              _editing = null;
            });
            _field.requestFocus();
          },
          onEdit: () => _startEdit(r),
        ),
        for (final x in replies[r.id] ?? const <Remark>[])
          Padding(
            padding: const EdgeInsets.only(left: 36),
            child: _Bubble(
              remark: x,
              highlight: x.id == widget.focus,
              reveal: x.id == _justPosted,
              onSpot: widget.onSpot,
              onReply: () {
                setState(() {
                  _replyTo = x;
                  _editing = null;
                });
                _field.requestFocus();
              },
              onEdit: () => _startEdit(x),
            ),
          ),
      ],
    ];

    final composer = _composer(context);
    if (!widget.scroll) {
      return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [...list, const SizedBox(height: 8), composer]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8), children: list),
      ),
      Padding(
        padding: EdgeInsets.fromLTRB(
            12, 4, 12, 12 + MediaQuery.viewInsetsOf(context).bottom),
        child: composer,
      ),
    ]);
  }

  Widget _composer(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final to = _effectiveTo;
    final suggestions = _suggestions;
    final blind = [
      for (final m in _mentioned)
        if (!c.canReadIn(m, to, about: widget.about)) m
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_replyTo != null || _editing != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(children: [
            Icon(_editing != null ? Icons.edit_outlined : Icons.reply,
                size: 16, color: om.muted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                  _editing != null
                      ? 'Reactie bewerken'
                      : 'Antwoord aan ${_replyTo!.mine ? 'jezelf' : _replyTo!.member?.name ?? 'onbekend'}',
                  style: TextStyle(color: om.muted, fontSize: 13)),
            ),
            IconButton(
              tooltip: 'Annuleren',
              onPressed: () => setState(() {
                if (_editing != null) _text.clear();
                _editing = null;
                _replyTo = null;
              }),
              icon: const Icon(Icons.close, size: 18),
            ),
          ]),
        ),
      if (suggestions.isNotEmpty)
        SizedBox(
          height: 48 * context.textScale,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final m in suggestions)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ActionChip(
                  avatar: Initials(m, size: 22),
                  label: Text(m.name),
                  onPressed: () => _pick(m),
                ),
              ),
          ]),
        ),
      if (blind.isNotEmpty)
        Semantics(
            container: true,
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(children: [
                Icon(Icons.visibility_off_outlined, size: 16, color: om.live),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                      '${blind.map((m) => m.name).join(', ')} ${blind.length == 1 ? 'kan' : 'kunnen'} een reactie aan ${c.audienceLabel(to)} niet lezen.',
                      style: TextStyle(color: om.live, fontSize: 13)),
                ),
              ]),
            )),
      if (to.group != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(audienceHint(c, to),
              style: TextStyle(color: om.muted, fontSize: 13)),
        ),
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        _ChannelMenu(
          to: to,
          options: c.audiencesFor(widget.about),
          locked: _replyTo != null || _editing != null,
          onChanged: (to) => setState(() => _pickedAudience = to),
          onPeople: c.canShareWithPeople(widget.about)
              ? () async {
                  final to = await pickPeople(context, widget.about);
                  if (to != null && mounted) {
                    setState(() => _pickedAudience = to);
                  }
                }
              : null,
        ),
        const SizedBox(width: 2),
        Expanded(
          child: Named(
              _editing != null
                  ? 'Reactie bewerken'
                  : _replyTo != null
                      ? 'Antwoord schrijven'
                      : 'Reactie schrijven',
              child: TextField(
                controller: _text,
                focusNode: _field,
                minLines: 1,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Reactie, @ om iemand te noemen',
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                  filled: true,
                  fillColor: om.card,
                ),
              )),
        ),
        const SizedBox(width: 6),
        IconButton.filled(
          tooltip: _editing != null ? 'Opslaan' : 'Versturen',
          style: IconButton.styleFrom(
              backgroundColor: channelInk(context, to.channel)),
          onPressed: _text.text.trim().isEmpty ? null : _send,
          icon: Icon(_editing != null ? Icons.check : Icons.send, size: 18),
        ),
      ]),
    ]);
  }
}

class _ChannelMenu extends StatelessWidget {
  const _ChannelMenu(
      {required this.to,
      required this.options,
      required this.locked,
      required this.onChanged,
      required this.onPeople});
  final Audience to;
  final List<Audience> options;
  final bool locked;
  final ValueChanged<Audience> onChanged;

  /// Picks people by name; null where that cannot be.
  final VoidCallback? onPeople;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final label = c.audienceLabel(to);
    final ink = channelInk(context, to.channel);
    // Only the icon, so the field keeps its width; the name is in the
    // tooltip and the menu.
    Widget icon(VoidCallback? onPressed) => IconButton(
          tooltip: locked
              ? to.group == null
                  ? 'Een antwoord blijft in $label'
                  : 'Een antwoord blijft bij $label'
              : to.group == null
                  ? '$label: ${audienceHint(c, to).toLowerCase()}'
                  : audienceHint(c, to),
          color: ink,
          disabledColor: ink.withValues(alpha: 0.6),
          onPressed: onPressed,
          icon: Icon(channelIcon(to.channel), size: 20),
        );
    if (locked) return icon(null);
    return MenuAnchor(
      menuChildren: [
        for (final o in options)
          MenuItemButton(
            leadingIcon: Icon(channelIcon(o.channel),
                color: channelInk(context, o.channel)),
            trailingIcon: o == to ? const Icon(Icons.check, size: 18) : null,
            onPressed: () => onChanged(o),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(c.audienceLabel(o)),
                  Text(audienceHint(c, o),
                      style: TextStyle(fontSize: 12, color: context.om.muted)),
                ]),
          ),
        if (onPeople != null)
          MenuItemButton(
            leadingIcon: const Icon(Icons.add),
            onPressed: onPeople,
            child: const Text('Personen kiezen'),
          ),
      ],
      builder: (context, controller, _) => icon(
          () => controller.isOpen ? controller.close() : controller.open()),
    );
  }
}

/// [text] with mention markup shown as bold `@Naam`.
List<InlineSpan> remarkSpans(BuildContext context, String text) {
  final out = <InlineSpan>[];
  final re = RegExp(r'\[@[^\]]*?label="([^"]*)"[^\]]*\]');
  var last = 0;
  for (final m in re.allMatches(text)) {
    if (m.start > last) out.add(TextSpan(text: text.substring(last, m.start)));
    out.add(TextSpan(
        text: '@${m.group(1)}',
        style: TextStyle(fontWeight: FontWeight.w700, color: context.om.seal)));
    last = m.end;
  }
  if (last < text.length) out.add(TextSpan(text: text.substring(last)));
  return out;
}

class _Bubble extends StatefulWidget {
  const _Bubble({
    required this.remark,
    required this.onReply,
    required this.onEdit,
    this.highlight = false,
    this.reveal = false,
    this.onSpot,
  });
  final Remark remark;
  final VoidCallback onReply;
  final VoidCallback onEdit;
  final bool highlight;

  /// Scroll it into view: just placed.
  final bool reveal;
  final void Function(Remark remark)? onSpot;

  @override
  State<_Bubble> createState() => _BubbleState();
}

class _BubbleState extends State<_Bubble> {
  /// The Meer menu, also opened by a long press on my own comment.
  final menu = MenuController();

  Remark get remark => widget.remark;
  VoidCallback get onReply => widget.onReply;
  VoidCallback get onEdit => widget.onEdit;
  bool get highlight => widget.highlight;

  bool _onOld(BuildContext context) {
    final d = context.council.doc(remark.about);
    return d != null && context.council.isOnOldVersion(d, remark);
  }

  @override
  void initState() {
    super.initState();
    if (highlight || widget.reveal) _reveal();
  }

  @override
  void didUpdateWidget(_Bubble old) {
    super.didUpdateWidget(old);
    if ((highlight && !old.highlight) || (widget.reveal && !old.reveal)) {
      _reveal();
    }
  }

  /// Scrolls the marked comment into view (from a pin on the PDF).
  void _reveal() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          Scrollable.ensureVisible(context,
              alignment: widget.reveal && !highlight ? 1 : 0.3,
              duration: const Duration(milliseconds: 250));
        }
      });

  @override
  Widget build(BuildContext context) {
    final om = context.om;
    final r = remark;
    final who = r.mine ? 'Jij' : r.member?.name ?? 'Onbekend';
    final ink = channelInk(context, r.channel);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Initials(r.member, size: 28),
        const SizedBox(width: 8),
        Expanded(
          child: GestureDetector(
            onLongPress: r.mine ? menu.open : null,
            // A note: tapping it shows its spot on the PDF.
            onTap: r.spot != null && widget.onSpot != null
                ? () => widget.onSpot!(r)
                : null,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              decoration: BoxDecoration(
                // Neutral: the channel is named in the corner, not painted.
                color: om.card,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: highlight ? om.seal : om.line,
                    width: highlight ? 2 : 1),
              ),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                        child: Row(children: [
                          Flexible(
                            child: Text(
                                '$who · ${fmtShortDay(r.at)} ${fmtTime(r.at)}${r.editedAt != null ? ' · bewerkt' : ''}',
                                maxLines: context.lines(1),
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 12,
                                    color: om.muted,
                                    fontWeight: FontWeight.w600)),
                          ),
                          // A note: where on the PDF, on the same line.
                          if (r.spot case final spot?)
                            Semantics(
                                button: widget.onSpot != null,
                                label: 'Plek op bladzijde ${spot.page}'
                                    '${_onOld(context) ? ' van een vorige versie' : ''}',
                                excludeSemantics: true,
                                onTap: widget.onSpot == null
                                    ? null
                                    : () => widget.onSpot!(r),
                                child: InkWell(
                                  onTap: widget.onSpot == null
                                      ? null
                                      : () => widget.onSpot!(r),
                                  borderRadius: BorderRadius.circular(4),
                                  child: Padding(
                                    // At least 24 high (WCAG 2.5.8).
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 6),
                                    child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.place_outlined,
                                              size: 13, color: om.seal),
                                          const SizedBox(width: 2),
                                          Text(
                                              'blz. ${spot.page}'
                                              '${_onOld(context) ? ', vorige versie' : ''}',
                                              style: TextStyle(
                                                  fontSize: 12,
                                                  color: om.seal,
                                                  fontWeight: FontWeight.w600)),
                                        ]),
                                  ),
                                )),
                        ]),
                      ),
                      Tooltip(
                        // Only the icon: the name and date get the room.
                        message: audienceHint(context.council, r.to),
                        child:
                            Icon(channelIcon(r.channel), size: 14, color: ink),
                      ),
                    ]),
                    if (r.to.group != null)
                      Text('Gedeeld met ${context.council.audienceLabel(r.to)}',
                          style: TextStyle(fontSize: 12, color: om.muted)),
                    const SizedBox(height: 2),
                    if (context.council.remark(r.replyTo) case final to?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Row(children: [
                          Icon(Icons.reply, size: 13, color: om.muted),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              'Antwoord aan ${to.mine ? 'jou' : to.member?.name ?? 'onbekend'}: ${to.text.replaceAll('\n', ' ')}',
                              maxLines: context.lines(1),
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 12,
                                  color: om.muted,
                                  fontStyle: FontStyle.italic),
                            ),
                          ),
                        ]),
                      ),
                    Text.rich(TextSpan(children: remarkSpans(context, r.text))),
                    Wrap(alignment: WrapAlignment.end, children: [
                      if (r.mine)
                        MenuAnchor(
                          controller: menu,
                          menuChildren: [
                            MenuItemButton(
                              leadingIcon: const Icon(Icons.edit_outlined),
                              onPressed: onEdit,
                              child: const Text('Bewerken'),
                            ),
                            MenuItemButton(
                              leadingIcon: const Icon(Icons.delete_outline),
                              onPressed: () => _delete(context),
                              child: const Text('Verwijderen'),
                            ),
                          ],
                          builder: (context, _, __) => TextButton(
                            style:
                                TextButton.styleFrom(foregroundColor: om.muted),
                            onPressed: () =>
                                menu.isOpen ? menu.close() : menu.open(),
                            child: const Text('Meer'),
                          ),
                        ),
                      TextButton(
                        onPressed: onReply,
                        child: const Text('Reageren'),
                      ),
                    ]),
                  ]),
            ),
          ),
        ),
      ]),
    );
  }

  Future<void> _delete(BuildContext context) async {
    final c = context.council;
    if (await confirmRemarkDelete(context) && context.mounted) {
      await act(context, () => c.deleteRemark(remark.id));
    }
  }
}

Future<bool> confirmRemarkDelete(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reactie verwijderen?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuleren')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Verwijderen')),
        ],
      ),
    ) ==
    true;

/// The title of what [subject] is (for a comments panel or a list).
String titleOf(BuildContext context, String subject) {
  final c = context.council;
  final r = c.resource(subject);
  if (r == null) return '';
  if (r.isA(OmClass.vote)) {
    final d = c.doc(r.getLink(Props.parent));
    return 'Stemming over ${d?.name ?? ''}';
  }
  return r.getString(Props.name) ?? '';
}

/// The screen of [subject]: a meeting, agenda item or document (a vote opens
/// its document). Null for anything else.
Route<void>? routeFor(BuildContext context, String subject, {String? focus}) {
  final res = context.council.resource(subject);
  if (res == null) return null;
  return res.isA(AtomicNs.meeting)
      ? MeetingScreen.route(subject)
      : res.isA(OmClass.agendaItem)
          ? AgendaItemScreen.route(subject)
          : res.isA(OmClass.question)
              ? QuestionScreen.route(subject)
              : res.isA(OmClass.document)
                  ? DocumentScreen.route(subject, focus: focus)
                  : res.isA(OmClass.vote) && res.getLink(Props.parent) != null
                      ? DocumentScreen.route(res.getLink(Props.parent)!)
                      : null;
}

/// Opens the screen of [subject] and then its comments, with [focus] marked.
Future<void> openRemark(BuildContext context, Remark r) async {
  final c = context.council;
  final res = c.resource(r.about);
  final nav = Navigator.of(context);
  if (res == null) return;
  // A PDF on a wide screen has the comments beside it already: the comment
  // is marked there, not in a second panel over it.
  final d = res.isA(OmClass.document) ? c.doc(r.about) : null;
  final beside = d != null &&
      MediaQuery.sizeOf(context).width >= 900 &&
      pdfSourceOf(context, d) != null;
  final screen = routeFor(context, r.about, focus: beside ? r.id : null);
  final title = titleOf(context, r.about);
  if (screen != null) nav.push(screen);
  if (beside) return;
  await Future<void>.delayed(const Duration(milliseconds: 350));
  if (!nav.mounted) return;
  await showRemarks(nav.context, about: r.about, title: title, focus: r.id);
}

/// What is for me: notifications (new and changed meetings and documents,
/// attenderingen) and comments by others that mention me or answer me,
/// newest first.
class ForMeScreen extends StatelessWidget {
  const ForMeScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const ForMeScreen());

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final list = c.forMe;
    final m = c.meldingen;
    Widget build(BuildContext context) {
      final items = m?.items ?? const [];
      final empty = list.isEmpty && items.isEmpty;
      return Scaffold(
        appBar: AppBar(title: const Text('Voor jou'), actions: [
          if (m != null && m.unread > 0)
            TextButton(
                onPressed: m.markAllRead, child: const Text('Alles gelezen')),
          if (m != null)
            IconButton(
              key: const ValueKey('meldingen-instellingen'),
              tooltip: 'Meldingen instellen',
              icon: const Icon(Icons.tune),
              onPressed: () =>
                  Navigator.of(context).push(MeldingenSettingsScreen.route(m)),
            ),
        ]),
        body: empty
            ? Center(
                child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                    m == null
                        ? 'Nog niets. Hier komen reacties waarin iemand je noemt of je antwoordt.'
                        : 'Nog niets. Hier komen nieuwe en gewijzigde vergaderingen en stukken, attenderingen, en reacties waarin iemand je noemt of je antwoordt.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: om.muted)),
              ))
            : ListView(children: [
                if (items.isNotEmpty) ...[
                  const _ListHeading('Meldingen'),
                  MeldingenList(meldingen: m!, max: 50),
                ],
                if (list.isNotEmpty) ...[
                  if (items.isNotEmpty) const _ListHeading('Reacties'),
                  for (final r in list) RemarkTile(remark: r),
                ],
              ]),
      );
    }

    return m == null
        ? build(context)
        : ListenableBuilder(
            listenable: m, builder: (context, _) => build(context));
  }
}

class _ListHeading extends StatelessWidget {
  const _ListHeading(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Semantics(
          header: true,
          child: Text(text,
              style: Theme.of(context)
                  .textTheme
                  .titleSmall
                  ?.copyWith(color: context.om.muted)),
        ),
      );
}

/// One comment in a list: who, on what, and the text.
class RemarkTile extends StatelessWidget {
  const RemarkTile({super.key, required this.remark});
  final Remark remark;

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final r = remark;
    final me = {c.drives.me, c.me.agent};
    final why = r.mentions.any(me.contains)
        ? 'noemde je'
        : r.replyTo != null && (c.remark(r.replyTo)?.mine ?? false)
            ? 'antwoordde je'
            : 'reageerde';
    return ListTile(
      leading: Initials(r.member, size: 36),
      title: Text.rich(
        TextSpan(children: remarkSpans(context, r.text)),
        maxLines: context.lines(2),
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
          '${r.mine ? 'Jij' : r.member?.name ?? 'Onbekend'} $why · ${titleOf(context, r.about)} · ${fmtShortDay(r.at)}',
          maxLines: context.lines(1),
          overflow: TextOverflow.ellipsis),
      trailing: Icon(channelIcon(r.channel),
          semanticLabel: context.council.audienceLabel(r.to),
          size: 18,
          color: channelInk(context, r.channel)),
      onTap: () => openRemark(context, r),
      tileColor: Colors.transparent,
      iconColor: om.muted,
    );
  }
}
