part of 'council.dart';

/// Preparing a meeting: who takes part, and putting agenda items together.
extension AgendaWork on Council {
  /// Who takes part in [meeting], by name: who the clerk picked, else the
  /// members of its gremium. On a meeting of a geheim gremium only its
  /// members, as nobody else can read that it exists.
  List<Member> participants(Meeting meeting) {
    final own = meeting.participants;
    return participantsIn(meeting.gremium, own.isEmpty ? null : own);
  }

  /// [participants] for a [gremium] and the people [picked], also before
  /// there is a meeting.
  List<Member> participantsIn(String? gremium, List<String>? picked) {
    final g = this.gremium(gremium);
    final members = g?.members ?? const <String>[];
    return [
      for (final s in {...picked ?? members})
        if (!(g?.secret ?? false) || members.contains(s))
          if (member(s) case final m?) m
    ]..sort((a, b) => a.name.compareTo(b.name));
  }

  /// Sets who takes part in [meeting]. Exactly the members of its gremium,
  /// or null, is not stored, so it follows the gremium when that changes. A
  /// geheim meeting is readable for exactly these people.
  Future<void> setParticipants(String meeting, List<String>? picked) async {
    final r = _all[meeting];
    if (r == null) return;
    final own = _ownList(Meeting(r).gremium, picked);
    own == null
        ? r.remove(OmProp.participants)
        : r.set(OmProp.participants, own);
    await _saveMeeting(r);
  }

  /// [picked] as it is stored: null when it is what the gremium gives.
  List<String>? _ownList(String? gremium, List<String>? picked) {
    if (picked == null || picked.isEmpty) return null;
    final own = {for (final m in participantsIn(gremium, picked)) m.subject};
    final members = {
      for (final m in participantsIn(gremium, null)) m.subject,
    };
    return own.isEmpty || setEquals(own, members) ? null : own.toList();
  }

  /// [subject], or the agenda item it was merged into.
  String current(String subject) {
    if (_all.containsKey(subject)) return subject;
    final merged = _merged ??= {
      for (final r in _of(OmClass.agendaItem))
        for (final s in AgendaItem(r).mergedFrom) s: r.subject,
    };
    return merged[subject] ?? subject;
  }

  /// The agenda items [item] can be merged into: on the same agenda and just
  /// as confidential, so nothing becomes readable for more people. An item
  /// with sub-items only goes into a main item. None once the meeting ended.
  List<AgendaItem> mergeTargets(AgendaItem item) {
    final m = meetingOf(item);
    if (m == null || m.state == MeetingState.ended) return const [];
    final items = agenda(m.subject);
    final hasSubs = items.any((i) => i.parent == item.subject);
    return [
      for (final i in items)
        if (i.subject != item.subject &&
            i.parent != item.subject &&
            secrecyOfItem(i) == secrecyOfItem(item) &&
            (!hasSubs || i.parent == m.subject))
          i
    ];
  }

  /// Merges [from] into [into], which becomes [name]: its documents with
  /// their votes, its sub-items and toezeggingen move along, its explanation
  /// is added, and [from] itself goes. Comments and drafts of others cannot
  /// be changed by the clerk; [current] leads them to [into].
  Future<void> mergeItem(String from, String into, {String? name}) async {
    final f = item(from), t = item(into);
    final m = f == null ? null : meetingOf(f);
    if (f == null ||
        t == null ||
        m == null ||
        !mergeTargets(f).any((i) => i.subject == t.subject)) {
      throw StateError('Deze agendapunten kunnen niet worden samengevoegd');
    }
    String join(String a, String b) =>
        a == b ? a : [a, b].where((s) => s.isNotEmpty).join('\n\n');
    final moving = docs(from, withHeld: true, linked: false);
    var docAt = docs(into, withHeld: true)
        .fold(0, (n, d) => math.max(n, d.sortOrder + 1));
    var subAt = _of(OmClass.agendaItem)
        .where((r) => r.getLink(Props.parent) == into)
        .fold(0, (n, r) => math.max(n, AgendaItem(r).sortOrder + 1));

    // First the link, so there is no moment without one.
    if (name != null && name.trim().isNotEmpty) {
      t.r.set(Props.name, name.trim());
    }
    for (final (prop, text) in [
      (Props.description, join(t.description, f.description)),
      (OmProp.decision, join(t.decision, f.decision)),
    ]) {
      if (text.isNotEmpty) t.r.set(prop, text);
    }
    t.r.set(
        OmProp.mergedFrom, {...t.mergedFrom, ...f.mergedFrom, from}.toList());
    if ({...t.linkedDocs, ...f.linkedDocs} case final all when all.isNotEmpty) {
      t.r.set(OmProp.linkedDocuments, all.toList());
    }
    await _save(t.r);

    for (final d in moving) {
      d.r.set(Props.sortOrder, docAt++);
      // Also on one filed from a draft, which is under its item.
      if (d.r.getLink(OmProp.agendaItem) != null) {
        d.r.set(OmProp.agendaItem, LinkValue(into));
      }
      // Besloten or geheim, in its own drive: it stays there.
      if (d.parent == from) {
        await _moveTree(d.r, into);
      } else {
        await _save(d.r);
      }
    }
    final under = {
      for (final s in [...await store.backend.childSubjects(from)]) s,
      for (final r in _all.values)
        if (r.getLink(Props.parent) == from) r.subject,
    };
    for (final s in under) {
      final r = _all[s] ?? await store.getResourceOrNull(s);
      if (r == null || r.getLink(Props.parent) != from) continue;
      if (r.isA(OmClass.agendaItem)) r.set(Props.sortOrder, subAt++);
      await _moveTree(r, into);
    }
    for (final d in dossiersOf(from)) {
      final entries = _entries(d.subject).toList();
      final there = entries.any((e) => e.about == into);
      for (final e in entries.where((e) => e.about == from)) {
        if (there) {
          await deleteTree(e.subject);
        } else {
          e.r.set(OmProp.about, LinkValue(into));
          await _save(e.r);
        }
      }
    }
    _all.remove(from);
    await f.r.destroy();
    await _log('Agendapunt samengevoegd',
        about: into, name: f.name, detail: 'met: ${t.name}');
    _notify();
    await _renumber(m.subject);
  }

  /// Whether [item] may be in the standard agenda, which everyone who reads
  /// the gremium reads.
  bool fitsStandardAgenda(AgendaItem item) =>
      secretGremiumOf(item.subject) != null ||
      secrecyOfItem(item) == Secrecy.openbaar;

  /// Keeps [items] of an agenda as the standard agenda of [gremium], with
  /// their name, kind and explanation; an empty list removes it. The council
  /// can read a gremium, so nothing besloten or geheim goes in.
  Future<void> setStandardAgenda(String gremium, List<AgendaItem> items) async {
    final g = this.gremium(gremium);
    if (g == null) return;
    final chosen = {
      for (final i in items)
        if (fitsStandardAgenda(i)) i.subject: i
    };
    List<StandardItem> under(bool Function(AgendaItem) at) => [
          for (final i in chosen.values.where(at))
            StandardItem(i.name,
                kind: i.kind,
                description: i.description,
                items: under((s) => s.parent == i.subject)),
        ];
    final list = under((i) => !chosen.containsKey(i.parent));
    list.isEmpty
        ? g.r.remove(OmProp.standardAgenda)
        : g.r.set(OmProp.standardAgenda,
            JsonValue.encode([for (final i in list) i.toJson()]));
    await _save(g.r);
  }

  /// Adds the standard agenda of its gremium to [meeting].
  Future<void> addStandardAgenda(String meeting) async {
    final items = gremium(this.meeting(meeting)?.gremium)?.standardAgenda;
    if (items == null || items.isEmpty) return;
    Future<void> add(String parent, List<StandardItem> items) async {
      for (final i in items) {
        final made = await _addItemUnder(parent,
            name: i.name, kind: i.kind, description: i.description);
        await add(made, i.items);
      }
    }

    await add(meeting, items);
    await _renumber(meeting);
  }

  Future<String> _addItemUnder(String parent,
      {required String name,
      required ItemKind kind,
      required String description,
      Secrecy secrecy = Secrecy.openbaar,
      Resource? copyOf}) async {
    final order = _of(OmClass.agendaItem)
        .where((r) => r.getLink(Props.parent) == parent)
        .fold(0, (n, r) => math.max(n, AgendaItem(r).sortOrder + 1));
    final r = await _create(parent, OmClass.agendaItem, {
      Props.name: name,
      OmProp.itemKind: kind.name,
      OmProp.itemNumber: '${order + 1}',
      Props.sortOrder: order,
      if (description.isNotEmpty) Props.description: description,
      if (secrecy != Secrecy.openbaar) OmProp.secrecy: secrecy.name,
      if (secrecy == Secrecy.geheim) OmProp.secrecySince: DateTime.now(),
      // The council decides on the case the committee prepared.
      for (final p in [OmProp.caseUrl, OmProp.caseNumber])
        if (copyOf?.getString(p) case final v?) p: v,
    });
    return r.subject;
  }

  /// The meetings whose items [meeting] can take over, latest first: with an
  /// agenda, and none of another gremium that meets behind closed doors: a
  /// geheim one or a fractie.
  List<Meeting> copySources(String meeting) {
    final g = this.meeting(meeting)?.gremium;
    bool closed(Gremium? g) =>
        g != null && (g.secret || g.kind == GremiumKind.fractie);
    return [
      for (final m in _meetings.reversed)
        if (m.subject != meeting &&
            (m.gremium == g || !closed(gremium(m.gremium))) &&
            agenda(m.subject).any(canCopy))
          m
    ];
  }

  /// Not what is geheim: its readers were chosen for that one meeting.
  bool canCopy(AgendaItem item) => _levelToCopy(item) != Secrecy.geheim;

  /// What a copy of [item] is marked as. In a geheim gremium's drive all is
  /// geheim already, and only its own meetings take over from it.
  Secrecy _levelToCopy(AgendaItem item) =>
      gremium(meetingOf(item)?.gremium)?.secret ?? false
          ? item.secrecy
          : secrecyOfItem(item);

  /// Adds copies of [items] of another meeting to the end of [meeting]'s
  /// agenda, with their explanation, sub-items among [items] and documents.
  /// A document is the same one on both agendas ([linkDoc]), so what is
  /// written on it and a new version show on both. Only one of a concept is
  /// copied with its file: the clerk may still change or drop it. Decisions
  /// and votes stay with the meeting they were made in. Returns the names of
  /// the documents that were left out or came without their file.
  Future<List<String>> copyItems(List<String> items, String meeting) async {
    final target = this.meeting(meeting);
    final from = [
      for (final s in items)
        if (item(s) case final i?) i
    ];
    if (target == null ||
        from.any((i) =>
            !canCopy(i) ||
            !copySources(meeting)
                .any((m) => m.subject == meetingOf(i)?.subject))) {
      throw StateError('Deze agendapunten kunnen niet worden overgenomen');
    }
    final missing = <String>[];
    final made = <String, String>{};
    for (final i in from) {
      final copy = made[i.subject] = await _addItemUnder(
          made[i.parent] ?? meeting,
          name: i.name,
          kind: i.kind,
          description: i.description,
          secrecy: _levelToCopy(i),
          copyOf: i.r);
      for (final d in docs(i.subject)) {
        if (linkBlocked(d.subject, copy) == null) {
          await linkDoc(d.subject, copy);
          continue;
        }
        final secrecy = secrecyOf(d);
        // One written in the app has its text in the document itself.
        if (secrecy == Secrecy.geheim || d.r.isA(Classes.documentV2)) {
          missing.add(d.name);
          continue;
        }
        final info = fileOf(d);
        final bytes = d.file == null ? null : await fileBytes(d.file!);
        if (d.file != null && (info == null || bytes == null)) {
          missing.add(d.name);
        }
        await addDoc(copy,
            name: d.name,
            kind: d.kind,
            url: d.url,
            secrecy: secrecy,
            file: info == null || bytes == null
                ? null
                : PickedFile(info.filename, bytes, mimetype: info.mimetype));
      }
    }
    await _renumber(meeting);
    return missing;
  }
}
