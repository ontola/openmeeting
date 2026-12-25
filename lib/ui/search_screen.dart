import 'dart:async';

import 'package:atomic_sync/atomic_sync.dart';
import 'package:flutter/material.dart';

import '../data/council.dart';
import '../data/models.dart';
import '../data/ns.dart';
import '../data/recent_searches.dart';
import 'agenda_item_screen.dart';
import 'document_screen.dart';
import 'common.dart';
import 'doc_thumb.dart';
import 'dossiers.dart';
import 'planning.dart';
import 'recording.dart';
import 'follow_ups.dart';
import 'meeting_screen.dart';
import 'remarks.dart';
import 'theme.dart';

/// The search field. The home shell focuses it when the Zoeken tab opens,
/// so the keyboard is there at once.
final searchFocus = FocusNode(debugLabel: 'zoeken');

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _q = TextEditingController();
  SearchType? _type;
  String? _gremium;
  DocKind? _kind;
  DateTimeRange? _period;
  bool _newest = false;

  List<Resource> _hits = const [];

  /// Counts the searches: only the last one's answer is shown.
  int _count = 0;
  bool _searching = false;

  /// Searches again when the council changed, too.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _find();
  }

  /// Another query or filter.
  void _change(VoidCallback change) {
    setState(change);
    _find();
  }

  Future<void> _find() async {
    final mine = ++_count;
    _searching = true;
    var hits = const <Resource>[];
    try {
      hits = await context.council
          .search(_q.text, filter: _filter, newest: _newest);
    } on StoreException catch (e) {
      debugPrint('[search] $e');
    }
    if (!mounted || mine != _count) return;
    setState(() {
      _hits = hits;
      _searching = false;
    });
  }

  @override
  void dispose() {
    _remember?.cancel();
    _ask?.cancel();
    _q.dispose();
    super.dispose();
  }

  /// A search counts once you stop typing.
  Timer? _remember;

  /// The server is asked once you pause: that is a request.
  Timer? _ask;

  /// What the server is or will be asked, or null.
  String? _asking;

  /// The request is under way. Without a connection it ends at once.
  bool _waiting = false;

  void _askServer() {
    _ask?.cancel();
    final c = context.council;
    final query = _q.text;
    _asking = c.canAskServer(query) ? query : null;
    _waiting = false;
    if (_asking == null) return;
    _ask = Timer(const Duration(milliseconds: 500), () async {
      if (mounted) setState(() => _waiting = true);
      await c.searchServer(query);
      if (mounted && _asking == query) {
        setState(() {
          _asking = null;
          _waiting = false;
        });
      }
    });
  }

  void _typed() {
    _change(_askServer);
    _remember?.cancel();
    final history = recentSearches.value;
    _remember = Timer(const Duration(seconds: 2), () => history.add(_q.text));
  }

  void _again(String query) => _change(() {
        _q.text = query;
        recentSearches.value.add(query);
        _askServer();
      });

  SearchFilter get _filter => SearchFilter(
        from: _period?.start,
        to: _period?.end,
        gremium: _gremium,
        kinds: {if (_kind != null) _kind!},
        types: {
          if (_kind != null) SearchType.stuk else if (_type != null) _type!
        },
      );

  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final om = context.om;
    final filter = _filter;
    final hits = _hits.take(100).toList();
    final remarks = c.searchRemarks(_q.text, filter);
    final spoken = c.searchSpoken(_q.text, filter);
    final moments = c.searchMoments(_q.text, filter);
    final searching = _q.text.trim().isNotEmpty || filter.isActive;
    final narrow = MediaQuery.sizeOf(context).width < 600;
    final typeMenu = MenuChip<SearchType?>(
      icon: Icons.filter_list,
      label: _types.firstWhere((t) => t.$1 == _type).$2,
      active: _type != null,
      options: _types,
      onPick: (t) => _change(() {
        _type = t;
        _kind = null;
      }),
    );
    final filters = <Widget>[
      MenuChip<String?>(
        icon: Icons.groups_outlined,
        label: c.gremium(_gremium)?.name ?? 'Elk gremium',
        active: _gremium != null,
        options: [
          (null, 'Elk gremium'),
          for (final g in c.gremia) (g.subject, g.name),
        ],
        onPick: (g) => _change(() => _gremium = g),
      ),
      MenuChip<DocKind?>(
        icon: Icons.description_outlined,
        label: _kind == null ? 'Elke soort stuk' : docKindLabel(_kind!),
        active: _kind != null,
        options: [
          (null, 'Elke soort stuk'),
          for (final k in DocKind.values) (k, docKindLabel(k)),
        ],
        onPick: (k) => _change(() => _kind = k),
      ),
      PeriodChip(
        period: _period,
        onPick: (p) => _change(() => _period = p),
      ),
      if (_q.text.trim().isNotEmpty)
        MenuChip<bool>(
          icon: Icons.sort,
          label: _newest ? 'Nieuwste eerst' : 'Beste eerst',
          active: _newest,
          options: const [(false, 'Beste eerst'), (true, 'Nieuwste eerst')],
          onPick: (n) => _change(() => _newest = n),
        ),
    ];
    return SafeArea(
      child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            Readable(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Heading(Text('Zoeken',
                        style: Theme.of(context).textTheme.headlineMedium)),
                    const SizedBox(height: 12),
                    Named('Zoek in vergaderingen, stukken en reacties',
                        child: TextField(
                          focusNode: searchFocus,
                          controller: _q,
                          onChanged: (_) => _typed(),
                          onSubmitted: recentSearches.value.add,
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.search),
                            hintText:
                                'Zoek in vergaderingen, stukken en reacties',
                            suffixIcon: _q.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: 'Wissen',
                                    icon: const Icon(Icons.close),
                                    onPressed: () => _change(() {
                                          _q.clear();
                                          _askServer();
                                        })),
                          ),
                        )),
                    const SizedBox(height: 6),
                    Text(
                        'Alle woorden moeten voorkomen. OR voor een van beide, -woord om uit te sluiten, "aanhalingstekens" voor een zin.',
                        style: TextStyle(color: om.muted, fontSize: 12)),
                    const SizedBox(height: 10),
                    if (narrow)
                      // On a phone: every filter a dropdown, in one row.
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final w in [typeMenu, ...filters])
                              Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: w),
                          ],
                        ),
                      )
                    else ...[
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        for (final (t, label) in _types)
                          ChoiceChip(
                            label: Text(label),
                            selected: _type == t && _kind == null,
                            onSelected: (_) => _change(() {
                              _type = t;
                              _kind = null;
                            }),
                          ),
                      ]),
                      const SizedBox(height: 8),
                      Wrap(spacing: 8, runSpacing: 8, children: filters),
                    ],
                    const SizedBox(height: 12),
                    if (!searching) ...[
                      _Recent(onPick: _again),
                      const DossierList(),
                      const OverviewsCard(),
                    ],
                    if (searching && c.textsToLoad > 0)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                        child: Text(
                            c.textsToLoad == 1
                                ? 'De tekst van 1 stuk wordt nog opgehaald.'
                                : 'De tekst van ${c.textsToLoad} stukken wordt '
                                    'nog opgehaald.',
                            style: TextStyle(color: om.muted, fontSize: 12)),
                      ),
                    if (searching && _waiting)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                        child: Text('Ook op de server wordt gezocht.',
                            style: TextStyle(color: om.muted, fontSize: 12)),
                      ),
                    if (searching &&
                        _asking == null &&
                        !_searching &&
                        hits.isEmpty &&
                        remarks.isEmpty &&
                        moments.isEmpty &&
                        spoken.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Center(
                            child: Semantics(
                                liveRegion: true,
                                child: Text('Niets gevonden.',
                                    style: TextStyle(color: om.muted)))),
                      ),
                    if (hits.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                        // Said out loud while you type (WCAG 4.1.3).
                        child: Semantics(
                          container: true,
                          liveRegion: true,
                          child: Text(
                              '${hits.length}${hits.length == 100 ? '+' : ''} ${hits.length == 1 ? 'resultaat' : 'resultaten, ${_newest || _q.text.trim().isEmpty ? 'nieuwste' : 'beste'} eerst'}',
                              style: TextStyle(color: om.muted, fontSize: 12)),
                        ),
                      ),
                      Card(
                          child: Column(children: [
                        for (final r in hits) _Hit(r: r, query: _q.text)
                      ])),
                    ],
                    if (remarks.isNotEmpty) ...[
                      SectionTitle('Reacties (${remarks.length})',
                          icon: Icons.chat_bubble_outline),
                      Card(
                          child: Column(children: [
                        for (final r in remarks) RemarkTile(remark: r)
                      ])),
                    ],
                    if (moments.isNotEmpty) ...[
                      SectionTitle('In opnames (${moments.length})',
                          icon: Icons.play_circle_outline),
                      Card(
                          child: Column(children: [
                        for (final m in moments) MomentTile(moment: m)
                      ])),
                    ],
                    if (spoken.isNotEmpty) ...[
                      SectionTitle('Gesproken (${spoken.length})',
                          icon: Icons.record_voice_over_outlined),
                      Card(
                          child: Column(children: [
                        for (final (rec, seg) in spoken)
                          SpokenTile(
                              recording: rec, segment: seg, query: _q.text)
                      ])),
                    ],
                  ]),
            ),
          ]),
    );
  }

  static const _types = <(SearchType?, String)>[
    (null, 'Alles'),
    (SearchType.vergadering, 'Vergaderingen'),
    (SearchType.agendapunt, 'Agendapunten'),
    (SearchType.stuk, 'Stukken'),
    (SearchType.dossier, 'Dossiers'),
    (SearchType.toezegging, 'Toezeggingen'),
    (SearchType.vraag, 'Schriftelijke vragen'),
    (SearchType.planning, 'Planning'),
    (SearchType.opmerking, 'Reacties'),
    (SearchType.gesproken, 'Gesproken'),
  ];
}

/// What was searched before on this device, to search again.
class _Recent extends StatelessWidget {
  const _Recent({required this.onPick});
  final void Function(String query) onPick;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: recentSearches,
        builder: (context, history, _) => ValueListenableBuilder(
          valueListenable: history,
          builder: (context, searches, _) => searches.isEmpty
              ? const SizedBox.shrink()
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                      const SectionTitle('Eerder gezocht', icon: Icons.history),
                      Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            for (final s in searches)
                              ActionChip(
                                  label: Text(s), onPressed: () => onPick(s)),
                            TextButton(
                                onPressed: history.clear,
                                child: const Text('Wissen')),
                          ]),
                      const SizedBox(height: 8),
                    ]),
        ),
      );
}

class _Hit extends StatelessWidget {
  const _Hit({required this.r, required this.query});
  final Resource r;
  final String query;
  @override
  Widget build(BuildContext context) {
    final c = context.council;
    final name = r.getString(Props.name) ?? '';
    if (r.isA(OmClass.dossier)) return DossierTile(dossier: Dossier(r));
    if (c.followUp(r.subject) case final f? when !f.isMotion) {
      return FollowUpTile(followUp: f);
    }
    if (c.planTopic(r.subject) case final t?) return PlanTopicTile(topic: t);
    final match = r.isA(OmClass.document) ? c.fileMatch(Doc(r), query) : null;
    final (icon, kind, open) = switch (r) {
      _ when r.isA(AtomicNs.meeting) => (
          Icons.event_outlined,
          'Vergadering ${fmtShortDay(Meeting(r).startsAt)}',
          () => Navigator.of(context).push(MeetingScreen.route(r.subject))
        ),
      _ when r.isA(OmClass.agendaItem) => (
          Icons.list_alt,
          'Agendapunt · ${c.meetingOf(AgendaItem(r))?.name ?? ''}',
          () => Navigator.of(context).push(AgendaItemScreen.route(r.subject))
        ),
      _ when r.isA(OmClass.document) => (
          Icons.description_outlined,
          [
            docKindLabel(Doc(r).kind),
            if (c.meetingOfDoc(Doc(r)) case final m?)
              '${m.name} ${fmtShortDay(m.startsAt)}',
          ].join(' · '),
          () => Navigator.of(context)
              .push(DocumentScreen.route(r.subject, page: match?.page ?? 1))
        ),
      _ => (
          Icons.description_outlined,
          '',
          () => Navigator.of(context).push(DocumentScreen.route(r.subject))
        ),
    };
    return ListTile(
      leading: r.isA(OmClass.document)
          ? DocThumb(doc: Doc(r), width: 40)
          : SizedBox(width: 40, child: Icon(icon)),
      title: Text(name,
          maxLines: context.lines(2), overflow: TextOverflow.ellipsis),
      subtitle: Wrap(spacing: 6, runSpacing: 4, children: [
        Text(kind, maxLines: context.lines(1), overflow: TextOverflow.ellipsis),
        if (r.isA(OmClass.document) &&
            c.secrecyOfDoc(Doc(r)) != Secrecy.openbaar)
          SecrecyTag(c.secrecyOfDoc(Doc(r))),
        if (r.isA(OmClass.agendaItem) &&
            AgendaItem(r).secrecy != Secrecy.openbaar)
          SecrecyTag(AgendaItem(r).secrecy),
        if (match != null)
          Text.rich(
            TextSpan(children: [
              if (match.page != null) TextSpan(text: 'Blz. ${match.page}: '),
              TextSpan(text: match.before),
              TextSpan(
                  text: match.found,
                  style: TextStyle(
                      fontWeight: FontWeight.w800, color: context.om.ink)),
              TextSpan(text: match.after),
            ]),
            maxLines: context.lines(3),
            overflow: TextOverflow.ellipsis,
          ),
      ]),
      onTap: open,
    );
  }
}
