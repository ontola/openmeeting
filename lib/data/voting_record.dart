part of 'council.dart';

/// A closed vote and what was voted: by one member, or by a fractie.
class VotingLine {
  const VotingLine(this.doc, this.vote, this.cast);
  final Doc doc;
  final Vote vote;
  final Map<Choice, int> cast;
}

extension VotingRecord on Council {
  /// How [voters] (member cards) voted, the latest vote first. Open and
  /// cancelled votes are left out, and those they did not take part in.
  List<VotingLine> votingRecord(Set<String> voters) {
    final cast = <String, Map<Choice, int>>{};
    for (final r in _of(OmClass.ballot)) {
      final b = Ballot(r);
      final vote = r.getLink(Props.parent), choice = b.choice;
      if (vote == null || choice == null || !voters.contains(b.voter)) continue;
      final t = cast[vote] ??= {for (final c in Choice.values) c: 0};
      t[choice] = t[choice]! + 1;
    }
    final out = [
      for (final MapEntry(:key, :value) in cast.entries)
        if (_all[key] case final r?)
          if (Vote(r) case final v when v.closedAt != null && !v.isCancelled)
            if (doc(v.about) case final d?) VotingLine(d, v, value),
    ];
    return out..sort((a, b) => b.vote.closedAt!.compareTo(a.vote.closedAt!));
  }

  /// The members per fractie, by name; those without one (college, griffie)
  /// under ''. Who has no access any more is not listed.
  Map<String, List<Member>> get membersByParty {
    final out = <String, List<Member>>{};
    for (final m in members) {
      if (accessOf(m) == MemberAccess.geen && m.party.isEmpty) continue;
      (out[m.party] ??= []).add(m);
    }
    final names = out.keys.toList()
      ..sort((a, b) => a.isEmpty == b.isEmpty
          ? a.compareTo(b)
          : a.isEmpty
              ? 1
              : -1);
    return {for (final n in names) n: out[n]!};
  }
}
