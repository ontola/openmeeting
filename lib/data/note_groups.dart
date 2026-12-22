part of 'council.dart';

/// People I share notes with, or who share theirs with me: a drive that only
/// they read and write. Its maker keeps the pointer to it on their own claim,
/// where the others find it. So everyone can see that someone has such a
/// drive, but not with whom.
class NoteGroup extends View {
  NoteGroup(super.r);

  /// The member cards of everyone in it, its maker too.
  List<String> get members => links(OmProp.members);
  String? get maker => link(OmProp.author);
}

extension NoteGroups on Council {
  List<NoteGroup> get noteGroups => [
        for (final d in _groups)
          if (_all[d] case final r?) NoteGroup(r)
      ]..sort((a, b) => groupName(a.subject).compareTo(groupName(b.subject)));

  /// Who is in the group with drive [group], besides me.
  String groupName(String? group) {
    final r = _all[group];
    if (r == null) return 'Gekozen personen';
    final names = [
      for (final m in NoteGroup(r).members)
        if (m != drives.me) member(m)?.name ?? 'Onbekend'
    ]..sort();
    return names.length < 2
        ? names.join()
        : '${names.sublist(0, names.length - 1).join(', ')} en ${names.last}';
  }

  /// The name of [to] for who picks or reads it.
  String audienceLabel(Audience to) =>
      to.channel == Channel.groep ? groupName(to.group) : to.channel.label;

  /// [audienceLabel] within a sentence.
  String audienceInline(Audience to) =>
      to.group == null ? to.channel.label.toLowerCase() : groupName(to.group);

  /// Whether [m] can read [about] itself. Notes on it can go to no one else:
  /// they tell what it says.
  bool _readsAbout(Member m, String about) {
    if (_secrecyOf(about) == Secrecy.geheim) return false;
    final drive = driveOf(about);
    if (drive == drives.caucus) return m.party == me.party;
    if (_secrecyOf(about) == Secrecy.besloten || drive == _confidential) {
      return const {
        MemberAccess.griffie,
        MemberAccess.raadslid,
        MemberAccess.college
      }.contains(accessOf(m));
    }
    return drive == drives.council;
  }

  /// Whether notes on [about] can go to people I pick.
  bool canShareWithPeople(String about) =>
      channelsFor(about).contains(Channel.fractie);

  /// Who I can pick to share notes on [about] with.
  List<Member> peopleFor(String about) => [
        if (canShareWithPeople(about))
          for (final m in members)
            if (m.subject != drives.me &&
                accessOf(m) != MemberAccess.geen &&
                _readsAbout(m, about))
              m
      ];

  /// Everyone a note on [about] can go to: the channels, and the groups whose
  /// members can all read [about].
  List<Audience> audiencesFor(String about) {
    final people = {for (final m in peopleFor(about)) m.subject, drives.me};
    return [
      for (final ch in channelsFor(about)) Audience(ch),
      if (canShareWithPeople(about))
        for (final g in noteGroups)
          if (people.containsAll(g.members)) Audience.group(g.subject),
    ];
  }

  /// The group of exactly [people] and me, made when there is none yet.
  Future<Audience> shareWith(Iterable<String> people) async {
    final want = {...people, drives.me};
    if (want.length < 2) throw StateError('Kies minstens één persoon');
    for (final g in noteGroups) {
      if (g.members.length == want.length && want.containsAll(g.members)) {
        return Audience.group(g.subject);
      }
    }
    final d = await store.createDrive('Gedeelde aantekeningen');
    d.set(OmProp.author, LinkValue(drives.me));
    d.set(
        OmProp.members, [for (final m in want.toList()..sort()) LinkValue(m)]);
    _setReaders(d);
    await d.save();
    _all[d.subject] = d;
    final at = _myClaim ?? await store.getResource(drives.me);
    at.set(OmProp.groupDrives, [
      for (final s in {...at.getLinks(OmProp.groupDrives), d.subject})
        LinkValue(s)
    ]);
    _groups = {..._groups, d.subject};
    await _save(at);
    _follows(d.subject);
    return Audience.group(d.subject);
  }

  /// Puts the accounts of a group's members on its lists. Someone without
  /// access to the council gets none here either. False when they were right.
  bool _setReaders(Resource drive) {
    final agents = {
      me.agent,
      for (final s in NoteGroup(drive).members)
        if (member(s) case final m? when accessOf(m) != MemberAccess.geen)
          if (agentOf(m) case final agent?) agent
    }.toList()
      ..sort();
    if (listEquals(drive.getLinks(Props.read).toList()..sort(), agents) &&
        listEquals(drive.getLinks(Props.write).toList()..sort(), agents)) {
      return false;
    }
    drive.set(Props.read, agents);
    drive.set(Props.write, agents);
    return true;
  }

  /// Every group drive someone in the council points to.
  Set<String> get _claimedGroups => {
        for (final r in _all.values)
          if (r.isA(OmClass.claim) || r.isA(OmClass.member))
            ...r.getLinks(OmProp.groupDrives)
      };

  /// Loads the groups I am in, and keeps the lists of the ones I made in line
  /// with the member cards: someone linked their account, or lost access.
  Future<void> _findGroups() async {
    final mine = <String>{};
    for (final d in _claimedGroups) {
      final r = await store.getResourceOrNull(d);
      if (r == null) {
        // Not here: mine to read or not, only the server knows.
        if (_askedGroups.add(d)) _follows(d);
        continue;
      }
      if (!NoteGroup(r).members.contains(drives.me)) continue;
      _all[d] = r;
      mine.add(d);
      if (NoteGroup(r).maker == drives.me && _setReaders(r)) await r.save();
    }
    final added = mine.difference(_groups);
    final gone = _groups.difference(mine);
    _groups = mine;
    for (final d in added) {
      await _walk(d, 0);
      _follows(d);
    }
    if (gone.isNotEmpty) {
      _all.removeWhere((s, r) => gone.contains(s) || gone.contains(driveOf(s)));
    }
    if (added.isNotEmpty) unawaited(meldingen?.followNewDrives());
    if (added.isNotEmpty || gone.isNotEmpty) _scheduleRemarks();
  }

  /// Has the app sync [drive] from now on, where it syncs at all.
  void _follows(String drive) {
    final follow = followDrive;
    if (follow != null) unawaited(follow(drive));
  }
}
