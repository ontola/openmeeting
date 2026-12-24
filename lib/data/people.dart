part of 'council.dart';

/// The clerk's administration of people and gremia.
extension People on Council {
  /// A card for somebody new. They join with a link (see [claimFor]).
  Future<String> addMember({
    required String name,
    String role = '',
    String party = '',
    Set<MemberAccess> roles = const {MemberAccess.raadslid},
    Set<String> gremia = const {},
  }) async {
    final title = name.trim();
    if (title.isEmpty) throw ArgumentError('Geef een naam');
    final r = await _create(await _cards(), OmClass.member, {
      Props.name: title,
      if (role.trim().isNotEmpty) OmProp.role: role.trim(),
      if (party.trim().isNotEmpty) OmProp.party: party.trim(),
      OmProp.access: storedAccess(roles),
    });
    await _inGremia(r.subject, party.trim(), gremia);
    await applyRights();
    return r.subject;
  }

  /// Changes a card. Another [party] also changes whose fractie drive they
  /// read.
  Future<void> updateMember(
    String member, {
    required String name,
    required String role,
    required String party,
    required Set<MemberAccess> roles,
    required Set<String> gremia,
  }) async {
    final r = _all[member];
    if (r == null) return;
    if (name.trim().isEmpty) throw ArgumentError('Geef een naam');
    _keepClerk(member, roles);
    r.set(Props.name, name.trim());
    for (final (prop, text) in [(OmProp.role, role), (OmProp.party, party)]) {
      text.trim().isEmpty ? r.remove(prop) : r.set(prop, text.trim());
    }
    await _save(r);
    await _inGremia(member, party.trim(), gremia);
    await setRoles(member, roles);
  }

  /// Why [member]'s card has to stay, or null when it can go. What they did
  /// in the council stays on the record under their name; such a card can be
  /// blocked instead.
  String? removeBlocked(String member) {
    if (member == drives.me) return 'Je kunt je eigen kaart niet verwijderen.';
    final used = _all.values.any((r) =>
        r.getLink(OmProp.voter) == member ||
        r.getLink(OmProp.responsible) == member ||
        r.getLinks(OmProp.submitters).contains(member));
    return used || _remarks.any((r) => r.member?.subject == member)
        ? 'Deze persoon heeft gestemd, iets ingediend of gereageerd. Neem '
            'alle rollen weg, dan blijft dat onder de naam staan.'
        : null;
  }

  Future<void> removeMember(String member) async {
    final blocked = removeBlocked(member);
    if (blocked != null) throw StateError(blocked);
    final m = this.member(member);
    if (m == null) return;
    _keepClerk(member, const {});
    await setRoles(member, const {});
    await _inGremia(member, '', const {}, secret: true);
    await deleteTree(member);
    await applyRights();
  }

  /// There is always a clerk who can sign in: without one nobody could give
  /// anybody rights any more.
  void _keepClerk(String member, Set<MemberAccess> to) {
    if (to.contains(MemberAccess.griffie)) return;
    final agent = agentOf(this.member(member)!);
    if (agent != null &&
        clerkAgents.length == 1 &&
        clerkAgents.first == agent) {
      throw StateError('Er moet minstens één griffier met toegang blijven.');
    }
  }

  /// Puts [member] in [chosen] and the fractie called [party], and takes them
  /// out of the others. Geheime gremia have their own screen.
  Future<void> _inGremia(String member, String party, Set<String> chosen,
      {bool secret = false}) async {
    for (final g in gremia) {
      if (g.secret && !secret) continue;
      final want = g.kind == GremiumKind.fractie
          ? party.isNotEmpty && g.name == party
          : chosen.contains(g.subject);
      if (g.members.contains(member) == want) continue;
      await setGremiumMembers(g.subject, [
        for (final m in g.members)
          if (m != member) m,
        if (want) member,
      ]);
    }
  }

  /// Where the member cards are.
  Future<String> _cards() async {
    for (final r in _of(OmClass.member)) {
      if (r.getLink(Props.parent) case final p?) return p;
    }
    return _folder('Leden');
  }

  /// A gremium everyone sees. A fractie gets a drive of its own, that only
  /// its members read once the first of them has joined.
  Future<String> addGremium(String name, GremiumKind kind,
      {List<String> members = const []}) async {
    final title = name.trim();
    if (title.isEmpty) throw ArgumentError('Geef een naam');
    if (gremia.any((g) => g.name.toLowerCase() == title.toLowerCase())) {
      throw ArgumentError('Er is al een gremium met deze naam');
    }
    final fractie = kind == GremiumKind.fractie;
    final parent = _of(OmClass.gremium)
            .where((r) => driveOf(r.subject) == drives.council)
            .map((r) => r.getLink(Props.parent))
            .nonNulls
            .firstOrNull ??
        await _folder('Gremia');
    final drive = fractie ? await store.createDrive(title) : null;
    final r = await _create(parent, OmClass.gremium, {
      Props.name: title,
      OmProp.gremiumKind: kind.name,
      OmProp.members: members,
      if (drive != null) OmProp.gremiumDrive: LinkValue(drive.subject),
      OmProp.color: _colors[gremia.length % _colors.length],
      Props.sortOrder: gremia.length,
    });
    if (fractie) {
      for (final m in members) {
        final card = _all[m];
        if (card == null || Member(card).party == title) continue;
        card.set(OmProp.party, title);
        await _save(card);
      }
      await applyRights();
    }
    return r.subject;
  }

  /// Renames [gremium]; for a fractie also on the cards of its members, which
  /// name their party.
  Future<void> renameGremium(String gremium, String name) async {
    final g = this.gremium(gremium);
    final title = name.trim();
    if (g == null || title.isEmpty || g.name == title) return;
    if (gremia.any((o) =>
        o.subject != gremium && o.name.toLowerCase() == title.toLowerCase())) {
      throw ArgumentError('Er is al een gremium met deze naam');
    }
    final before = g.name;
    g.r.set(Props.name, title);
    await _save(g.r);
    if (g.kind != GremiumKind.fractie) return;
    for (final r in _of(OmClass.member).toList()) {
      if (Member(r).party != before) continue;
      r.set(OmProp.party, title);
      await _save(r);
    }
    await applyRights();
  }

  /// Why [gremium] has to stay, or null when it can go.
  String? removeGremiumBlocked(String gremium) {
    final g = this.gremium(gremium);
    if (g == null) return 'Dit gremium bestaat niet meer.';
    if (_meetings.any((m) => m.gremium == gremium)) {
      return 'Er staan vergaderingen van dit gremium in de app.';
    }
    return g.kind == GremiumKind.fractie &&
            _of(OmClass.member).any((r) => Member(r).party == g.name)
        ? 'Deze fractie heeft nog leden.'
        : null;
  }

  Future<void> removeGremium(String gremium) async {
    final blocked = removeGremiumBlocked(gremium);
    if (blocked != null) throw StateError(blocked);
    if (this.gremium(gremium)!.secret) {
      await setGremiumMembers(gremium, const []);
    }
    await deleteTree(gremium);
  }

  /// What the app keeps about [member] and I can read: a kind, what it says,
  /// and its day.
  List<(String, String, DateTime?)> personalData(String member) {
    final m = this.member(member);
    if (m == null) return const [];
    String nameOf(String? s) => resource(s)?.getString(Props.name) ?? '';
    final votes = [
      for (final r in _of(OmClass.vote))
        for (final b in ballots(r.subject))
          if (b.voter == member)
            (
              'Stem',
              '${nameOf(Vote(r).about)}: ${b.choice?.name ?? 'geen keuze'}',
              Vote(r).closedAt ?? Vote(r).openedAt
            )
    ];
    return [
      ('Naam', m.name, null),
      if (m.role.isNotEmpty) ('Functie', m.role, null),
      if (m.party.isNotEmpty) ('Fractie', m.party, null),
      for (final a in rolesOf(m)) ('Rol', a.label, null),
      if (photoOf(m) != null) ('Foto', 'staat op de kaart', null),
      ('Account', agentOf(m) ?? 'nog niet gekoppeld', null),
      for (final g in gremia)
        if (g.members.contains(member)) ('Lid van', g.name, null),
      for (final e in clerkLog)
        if (e.by == member || e.about == member)
          (
            'Logboek',
            [e.name, if (e.about != member) e.aboutName].join(': '),
            e.at
          ),
      ...votes,
      for (final r in _all.values) ...[
        if (r.getLinks(OmProp.submitters).contains(member))
          ('Ingediend', nameOf(r.subject), _meetingFor(r)?.startsAt),
        if (r.getLink(OmProp.responsible) == member)
          ('Verantwoordelijk voor', nameOf(r.subject), null),
        if (r.isA(AtomicNs.meeting) && Meeting(r).participants.contains(member))
          ('Deelnemer', nameOf(r.subject), Meeting(r).startsAt),
      ],
      for (final r in _all.values)
        if (r.subject == member || r.getLink(Props.parent) == member)
          for (final s in r.getLinks(OmProp.attends))
            ('Aangemeld', nameOf(s), meeting(s)?.startsAt),
      for (final r in _of(OmClass.recording))
        for (final s in _recording(r).speakers)
          if (s.member == member)
            (
              'Spreker',
              nameOf(r.getLink(Props.parent)),
              meeting(r.getLink(Props.parent))?.startsAt
            ),
      for (final r in _remarks)
        if (r.member?.subject == member)
          ('Reactie (${r.channel.name})', r.plain, r.at),
    ];
  }
}

const _colors = ['2E6F8E', '7A5195', 'B5651D', '3F7D58', 'A23B52', '55606E'];
