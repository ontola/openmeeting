/// Who may read and write what in a council, as Atomic rights.
///
/// Atomic has no roles or groups: a resource lists the agents that may read
/// (`read`), change (`write`) or add children to it (`append`), and rights add
/// up along the parent chain. A device syncs whole drives, and a server only
/// hands out a drive whose root the agent may read. So OpenMeeting splits its
/// data over drives by audience, and a role is nothing more than being in the
/// right drives' lists:
///
/// | Drive                         | read                          | write        |
/// |-------------------------------|-------------------------------|--------------|
/// | gemeente (openbaar)           | everyone with a role          | griffie      |
/// | besloten                      | griffie, raadsleden, college  | griffie      |
/// | concept (not published yet)   | griffie                       | griffie      |
/// | geheim, one per set of readers| griffie + those readers       | griffie      |
/// | geheim gremium                | griffie + its members         | griffie      |
/// | fractie                       | its members                   | its members  |
/// | my annotations                | me                            | me           |
///
/// A vote (Stemming) gets `append` for the members who vote, so each adds
/// their own ballot (Stem) with themselves as its only writer.
///
/// [plan] only computes; `Council.applyRights` writes the lists. The server
/// enforces them: `server/tests/it/drive_audiences.rs` in atomic-server.
library;

import 'models.dart';

/// What someone is in the council, for rights. Kept on the member card
/// ([OmProp.access]); without it, guessed from the role text.
enum MemberAccess {
  /// The clerk: manages meetings, agendas, documents, secrecy and votes.
  griffie,

  /// A council member: reads besloten, votes.
  raadslid,

  /// Burgemeester and wethouders: read besloten, do not vote.
  college,

  /// A fractie member who is not in the council (fractieassistent,
  /// burgerlid): reads what is openbaar and their own fractie drive.
  fractie,

  /// No rights (a former member, a card without a person).
  geen,
}

/// [m]'s access: the stored one, else from the role on the card.
MemberAccess accessFromRole(String role, {String stored = ''}) {
  for (final a in MemberAccess.values) {
    if (a.name == stored) return a;
  }
  final r = role.toLowerCase();
  if (r.contains('griff')) return MemberAccess.griffie;
  if (r.contains('burgemeester') || r.contains('wethouder')) {
    return MemberAccess.college;
  }
  if (r.contains('raadslid') || r.contains('fractievoorzitter')) {
    return MemberAccess.raadslid;
  }
  if (r.contains('fractie') ||
      r.contains('burgerlid') ||
      r.contains('commissielid')) {
    return MemberAccess.fractie;
  }
  return MemberAccess.geen;
}

/// The agent of a member card, or null when no person signs as it yet.
String? agentOf(Member m) {
  final a = m.agent;
  return a == m.subject ? null : a;
}

/// The rights one resource should carry. A null list is left as it is.
class Grant {
  const Grant(this.subject, {this.read, this.write, this.append});

  final String subject;
  final Set<String>? read;
  final Set<String>? write;
  final Set<String>? append;

  @override
  String toString() => 'Grant($subject, read: $read, write: $write, '
      'append: $append)';
}

/// Everything [plan] needs to know about a council.
class RightsInput {
  const RightsInput({
    required this.council,
    required this.members,
    this.besloten,
    this.concept,
    this.geheim = const {},
    this.secretGremia = const [],
    this.fracties = const {},
    this.openVotes = const {},
  });

  /// The gemeente drive.
  final String council;

  /// Every member card, with its [MemberAccess].
  final Map<Member, MemberAccess> members;

  /// The besloten drive, if there is one yet.
  final String? besloten;

  /// The drive with meetings that are not published, if there is one yet.
  final String? concept;

  /// The geheim drives and the agents who read each (besides the clerks).
  final Map<String, Set<String>> geheim;

  /// Geheim gremia with their own drive.
  final List<Gremium> secretGremia;

  /// Each fractie drive and the party it belongs to (as on member cards).
  final Map<String, String> fracties;

  /// Each open vote and the member cards that vote in it.
  final Map<String, List<String>> openVotes;
}

/// The lists every drive and open vote of a council should carry.
List<Grant> plan(RightsInput i) {
  Set<String> agents(bool Function(Member m, MemberAccess a) where) => {
        for (final e in i.members.entries)
          if (where(e.key, e.value) && agentOf(e.key) != null) agentOf(e.key)!,
      };
  final clerks = agents((_, a) => a == MemberAccess.griffie);
  final byCard = {
    for (final m in i.members.keys)
      if (agentOf(m) != null && i.members[m] != MemberAccess.geen)
        m.subject: agentOf(m)!,
  };

  return [
    Grant(i.council,
        read: agents((_, a) => a != MemberAccess.geen), write: clerks),
    if (i.besloten != null)
      Grant(i.besloten!,
          read: agents((_, a) =>
              a == MemberAccess.griffie ||
              a == MemberAccess.raadslid ||
              a == MemberAccess.college),
          write: clerks),
    if (i.concept != null) Grant(i.concept!, read: clerks, write: clerks),
    for (final e in i.geheim.entries)
      Grant(e.key, read: {...clerks, ...e.value}, write: clerks),
    for (final g in i.secretGremia)
      if (g.drive != null)
        Grant(g.drive!,
            read: {
              ...clerks,
              for (final m in g.members)
                if (byCard[m] != null) byCard[m]!,
            },
            write: clerks),
    for (final e in i.fracties.entries)
      () {
        final members =
            agents((m, a) => a != MemberAccess.geen && m.party == e.value);
        return Grant(e.key, read: members, write: members);
      }(),
    for (final e in i.openVotes.entries)
      Grant(e.key, append: {
        for (final m in e.value)
          if (byCard[m] != null) byCard[m]!,
      }),
  ];
}
