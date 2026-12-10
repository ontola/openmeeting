/// Joining a council on a server: the link the clerk sends a member.
///
/// The clerk makes a claim (Koppeling) under the member's card and an invite
/// that gives whoever opens it the right to write that claim, once. The member
/// opens the link in the app: their device connects to the server, accepts
/// the invite there (so their agent lands in the claim's `write` list) and
/// remembers the council. The clerk's app then sees the claim's new writer,
/// puts that agent on the card and applies the rights (`Council.applyRights`),
/// after which the member's device syncs the drives it may read.
///
/// The member never writes their own card, so they cannot give themselves a
/// role. A claim only says which agent opened the link.
library;

/// What a join link carries, besides the invite itself.
class JoinLink {
  const JoinLink({
    required this.server,
    required this.invite,
    required this.council,
    required this.caucus,
    required this.member,
  });

  /// The Atomic server the council lives on (`https://…`).
  final String server;

  /// The invite link for the claim (`https://…/app/invite?token=…`).
  final String invite;

  /// The gemeente drive.
  final String council;

  /// The member's fractie drive.
  final String caucus;

  /// The member's card.
  final String member;

  static const scheme = 'openmeeting';

  /// `openmeeting://join?server=…&invite=…&council=…&caucus=…&member=…`
  String encode() => Uri(scheme: scheme, host: 'join', queryParameters: {
        'server': server,
        'invite': invite,
        'council': council,
        'caucus': caucus,
        'member': member,
      }).toString();

  /// The link in [text] (pasted, perhaps with words around it), or null.
  static JoinLink? parse(String text) {
    final at = text.indexOf('$scheme://join');
    if (at < 0) return null;
    final end = text.indexOf(RegExp(r'\s'), at);
    final uri = Uri.tryParse(text.substring(at, end < 0 ? null : end));
    if (uri == null) return null;
    final q = uri.queryParameters;
    final server = q['server'], invite = q['invite'];
    final council = q['council'], caucus = q['caucus'], member = q['member'];
    if ([server, invite, council, caucus, member]
        .any((v) => v == null || v.isEmpty)) {
      return null;
    }
    if (!server!.startsWith('https://') && !server.startsWith('http://')) {
      return null;
    }
    return JoinLink(
        server: server,
        invite: invite!,
        council: council!,
        caucus: caucus!,
        member: member!);
  }
}
