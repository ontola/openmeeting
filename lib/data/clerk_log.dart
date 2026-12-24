part of 'council.dart';

/// Something a clerk did, as kept in the log: what, about which thing, by
/// whom and when. In the concept drive, which only the clerks read: the log
/// names what is geheim. Each entry is a commit signed by who did it. The app
/// has no way to change or delete one, but the server does not stop a clerk
/// who goes around the app.
class LogEntry extends View {
  LogEntry(super.r);

  /// What was done, such as "Stuk gepubliceerd" ([name]) and what changed
  /// ([description]).
  String? get about => link(OmProp.about);

  /// What [about] was called then; it can be gone or renamed now.
  String get aboutName => text(OmProp.aboutName);
  String? get by => link(OmProp.author);
  DateTime get at => time(OmProp.postedAt) ?? DateTime(1970);
}

/// What the log calls each kind of thing. Anything else is not logged.
const _logKinds = {
  AtomicNs.meeting: 'Vergadering',
  OmClass.agendaItem: 'Agendapunt',
  OmClass.document: 'Stuk',
  OmClass.vote: 'Stemming',
  OmClass.gremium: 'Gremium',
  OmClass.member: 'Lid',
  OmClass.recording: 'Opname',
  OmClass.secrecyRecord: 'Motivering geheimhouding',
  OmClass.dossier: 'Dossier',
  OmClass.dossierEntry: 'Dossieronderdeel',
  OmClass.commitment: 'Toezegging',
  OmClass.question: 'Schriftelijke vragen',
  OmClass.planned: 'Onderwerp langetermijnagenda',
};

/// The properties whose change is worth a line, as the log calls them.
/// Order, numbers and drives follow from something else.
const _logProps = {
  Props.name: 'naam',
  Props.description: 'toelichting',
  OmProp.role: 'functie',
  OmProp.party: 'fractie',
  OmProp.access: 'rollen',
  OmProp.agent: 'account',
  OmProp.members: 'leden',
  OmProp.standardAgenda: 'standaardagenda',
  OmProp.gremium: 'gremium',
  OmProp.startsAt: 'begin',
  OmProp.endsAt: 'einde',
  OmProp.location: 'plaats',
  OmProp.participants: 'deelnemers',
  OmProp.calendarKind: 'soort',
  OmProp.signUp: 'aanmelden',
  OmProp.secrecy: 'openbaarheid',
  OmProp.secrecyGround: 'grondslag',
  OmProp.secrecyReason: 'motivering',
  OmProp.secrecyBy: 'opgelegd door',
  OmProp.secrecyUntil: 'tot',
  OmProp.secrecyEndsWhen: 'tot wanneer',
  OmProp.itemKind: 'soort',
  OmProp.decision: 'besluit',
  OmProp.linkedDocuments: 'stukken van een andere agenda',
  OmProp.docKind: 'soort',
  OmProp.documentUrl: 'link',
  OmProp.caseNumber: 'zaak',
  OmProp.voteResult: 'uitslag',
  OmProp.chapters: 'hoofdstukken',
  OmProp.speakers: 'sprekers',
  OmProp.searchTerms: 'zoekwoorden',
  OmProp.eventDate: 'datum',
  OmProp.followUpStatus: 'stand',
  OmProp.dueDate: 'uiterlijk',
  OmProp.responsible: 'verantwoordelijk',
  OmProp.followUpNote: 'notitie',
  OmProp.submitters: 'indieners',
  OmProp.submittedAt: 'ingediend op',
  OmProp.plannedFor: 'gepland voor',
  OmProp.planKind: 'soort',
  OmProp.welcomeText: 'welkomsttekst',
  OmProp.learningUrl: 'leeromgeving',
  OmProp.downloads: 'downloaden',
  OmProp.brandColor: 'kleur',
  OmProp.logo: 'logo',
  OmProp.photo: 'foto',
};

/// A step that has a word of its own: when the property is set, and when it
/// is taken away.
const _logSteps = {
  OmProp.publishedAt: ('gepubliceerd', 'terug naar concept'),
  OmProp.heldBack: ('apart gehouden als concept', 'vrijgegeven'),
  OmProp.meetingStatus: ('geannuleerd', 'weer gepland'),
  AtomicNs.meetingEndedAt: ('afgesloten', 'heropend'),
  OmProp.closedAt: ('gesloten', 'heropend'),
  OmProp.cancelledAt: ('geannuleerd', 'heropend'),
  OmProp.secrecyLiftedAt: ('opgeheven', 'weer van kracht'),
};

extension ClerkLog on Council {
  /// What the clerks did, the latest first.
  List<LogEntry> get clerkLog =>
      _of(OmClass.logEntry).map(LogEntry.new).toList()
        ..sort((a, b) => b.at.compareTo(a.at));

  /// What the log calls [r], or null when changes to it are not logged: only
  /// what the clerks manage is. What a fractie or a member keeps for itself
  /// never gets in, not even its name.
  String? _logKind(Resource r) {
    if (r.subject == drives.council) return 'Instellingen';
    final kind = [
      for (final e in _logKinds.entries)
        if (r.isA(e.key)) e.value
    ].firstOrNull;
    if (kind == null || !_mayLog) return null;
    final drive = driveOf(r.subject);
    final managed = drive != null &&
        (drive == drives.council ||
            drive == _concepts ||
            drive == _confidential ||
            (_all[drives.council]?.getLinks(OmProp.geheimDrives) ?? const [])
                .contains(drive) ||
            gremia.any((g) => g.secret && g.drive == drive));
    return managed ? kind : null;
  }

  /// A clerk does; so does the demo, where nobody has an account yet.
  bool get _mayLog {
    final clerks = clerkAgents;
    if (clerks.isNotEmpty && !clerks.contains(me.agent)) return false;
    // The concepts of another clerk, that did not arrive here yet.
    return _concepts != null ||
        _all[drives.council]?.getLink(OmProp.conceptDrive) == null;
  }

  String _logName(Resource r) =>
      r.getString(Props.name) ??
      _all[r.getLink(OmProp.about)]?.getString(Props.name) ??
      '';

  /// Saves [r] and writes down what changed.
  Future<void> _saveLogged(Resource r) async {
    if (r.isNew) {
      await r.save();
      _all[r.subject] = r;
      if (_logKind(r) case final kind?) await _logNew(r, kind);
      return;
    }
    final kind = _logKind(r);
    final before = kind == null || !r.isDirty
        ? null
        : _loggable(r, (await store.backend.getResource(r.subject)).props);
    await r.save();
    if (before == null) return;
    final after = _loggable(r, r.props);
    bool same(String p) => before[p] == after[p];
    // A document is under its item, or elsewhere with a link to it: only
    // another item is a change.
    Value? place(Map<String, Value> props) =>
        props[OmProp.agendaItem] ?? props[Props.parent];
    final steps = [
      for (final MapEntry(:key, value: (on, off)) in _logSteps.entries)
        if (before.containsKey(key) != after.containsKey(key))
          after.containsKey(key) ? on : off,
      if (!same(OmProp.file))
        before.containsKey(OmProp.file)
            ? 'bestand vervangen'
            : 'bestand toegevoegd',
    ];
    final changes = [
      for (final MapEntry(:key, value: label) in _logProps.entries)
        if (!same(key)) _change(label, key, before[key], after[key]),
      if (r.isA(OmClass.document) && place(before) != place(after))
        _change('agendapunt', OmProp.agendaItem, place(before), place(after)),
    ];
    if (steps.isEmpty && changes.isEmpty) return;
    await _log('$kind ${steps.isEmpty ? 'gewijzigd' : steps.join(' en ')}',
        about: r.subject, name: _logName(r), detail: changes.join('\n'));
  }

  /// [props] of [r] as the log compares them. Until a clerk set them,
  /// somebody's roles follow from the role on the card.
  Map<String, Value> _loggable(Resource r, Map<String, Value> props) {
    if (!r.isA(OmClass.member) || props.containsKey(OmProp.access)) {
      return props;
    }
    final role =
        switch (props[OmProp.role]) { StringValue s => s.value, _ => '' };
    return {
      ...props,
      OmProp.access: StringValue(storedAccess(accessFromRole(role))),
    };
  }

  Future<void> _logNew(Resource r, String kind) => _log(
        '$kind ${r.isA(OmClass.vote) ? 'geopend' : 'toegevoegd'}',
        about: r.subject,
        name: _logName(r),
        detail: [
          if (r.isA(OmClass.dossierEntry))
            'dossier: ${_logName(_all[r.getLink(Props.parent)] ?? r)}',
          for (final p in const [OmProp.access, OmProp.secrecy])
            if (r.get(p) case final v?) '${_logProps[p]}: ${_shown(p, v)}',
        ].join('\n'),
      );

  String _change(String label, String prop, Value? was, Value? now) {
    if (was is ArrayValue || now is ArrayValue) {
      Set<String> names(Value? v) => {
            if (v is ArrayValue)
              for (final i in v.items) _shown(prop, i)
          };
      final a = names(was), b = names(now);
      return '$label: ${[
        for (final n in b.difference(a)) '$n erbij',
        for (final n in a.difference(b)) '$n eraf',
      ].join(', ')}';
    }
    if (prop == OmProp.logo || prop == OmProp.photo) {
      return '$label ${now == null ? 'weggehaald' : 'gekozen'}';
    }
    if ((was ?? now) is JsonValue) return '$label aangepast';
    return '$label: ${_shown(prop, was)} → ${_shown(prop, now)}';
  }

  String _shown(String prop, Value? v) {
    if (prop == OmProp.agent) return v == null ? 'geen' : 'gekoppeld';
    String day(DateTime d) =>
        DateFormat(d.hour == 0 && d.minute == 0 ? 'd-M-y' : 'd-M-y HH:mm')
            .format(d);
    final text = switch (v) {
      null => 'leeg',
      LinkValue(:final subject) =>
        _all[subject]?.getString(Props.name) ?? 'onbekend',
      TimestampValue t => day(t.dateTime.toLocal()),
      BooleanValue(:final value) => value ? 'aan' : 'uit',
      StringValue(:final value) when prop == OmProp.access =>
        [for (final a in accessFromRole('', stored: value)) a.label].join(', '),
      StringValue(:final value) ||
      MarkdownValue(:final value) ||
      UriValue(:final value) ||
      SlugValue(:final value) ||
      DateValue(:final value) =>
        _all[value]?.getString(Props.name) ?? value,
      _ => '$v',
    };
    if (text.isEmpty) return 'geen';
    return text.length > 200 ? '${text.substring(0, 200)}…' : text;
  }

  /// Writes one line, after those before it.
  Future<void> _log(String what,
      {String? about, String name = '', String detail = ''}) {
    final at = DateTime.now();
    final before = _logging;
    Future<void> write() async {
      if (before != null) await before;
      final r = store.newResource(parent: await _conceptDrive(), isA: [
        OmClass.logEntry
      ], props: {
        Props.name: what,
        if (about != null) OmProp.about: LinkValue(about),
        if (name.isNotEmpty) OmProp.aboutName: name,
        if (detail.isNotEmpty) Props.description: detail,
        OmProp.author: LinkValue(drives.me),
        OmProp.postedAt: at,
      });
      await r.save();
      _all[r.subject] = r;
    }

    final run = write();
    late final Future<void> done;
    done = run.then((_) {}, onError: (_) {}).whenComplete(() {
      if (_logging == done) _logging = null;
    });
    _logging = done;
    return run;
  }

  /// Who reads the geheim [about] from now on.
  Future<void> _logReaders(String about) async {
    final r = _all[about];
    final read = _all[driveOf(about)]?.getLinks(Props.read) ?? const [];
    if (r == null || _logKind(r) == null) return;
    await _log('Lezers van geheim stuk',
        about: about,
        name: _logName(r),
        detail: [
          for (final m in members)
            if (read.contains(agentOf(m))) m.name
        ].join(', '));
  }
}
