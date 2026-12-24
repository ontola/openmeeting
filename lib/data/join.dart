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
///
/// The same link opens the council in a browser, as
/// `https://<web app>/#join?…`: behind the `#`, so the invite is not sent to
/// the site that serves the app. Without an invite it only says where the
/// council is, for a member whose agent has access already.
library;

/// What a join link carries, besides the invite itself.
class JoinLink {
  const JoinLink({
    required this.server,
    this.invite,
    required this.council,
    required this.caucus,
    required this.member,
  });

  /// The Atomic server the council lives on (`https://…`).
  final String server;

  /// The invite link for the claim (`https://…/app/invite?token=…`), null
  /// for a link that only says where the council is.
  final String? invite;

  /// The gemeente drive.
  final String council;

  /// The member's fractie drive.
  final String caucus;

  /// The member's card.
  final String member;

  static const scheme = 'openmeeting';

  Map<String, String> get _query => {
        'server': server,
        if (invite case final i?) 'invite': i,
        'council': council,
        'caucus': caucus,
        'member': member,
      };

  /// `openmeeting://join?server=…&invite=…&council=…&caucus=…&member=…`
  String encode() =>
      Uri(scheme: scheme, host: 'join', queryParameters: _query).toString();

  /// The link that opens the council in the web app at [app].
  String encodeWeb(String app) => Uri.parse(app)
      .replace(fragment: 'join?${Uri(queryParameters: _query).query}')
      .toString();

  static final _start = RegExp(r'openmeeting://join\?|https?://\S*?#/?join\?');

  /// The link in [text] (pasted, perhaps with words around it), or null.
  static JoinLink? parse(String text) {
    final start = _start.firstMatch(text);
    if (start == null) return null;
    final end = text.indexOf(RegExp(r'\s'), start.end);
    final Map<String, String> q;
    try {
      q = Uri.splitQueryString(
          text.substring(start.end, end < 0 ? null : end));
    } catch (_) {
      return null;
    }
    final server = q['server'], invite = q['invite'];
    final council = q['council'], caucus = q['caucus'], member = q['member'];
    if ([server, council, caucus, member].any((v) => v == null || v.isEmpty)) {
      return null;
    }
    if (!server!.startsWith('https://') && !server.startsWith('http://')) {
      return null;
    }
    return JoinLink(
        server: server,
        invite: invite == null || invite.isEmpty ? null : invite,
        council: council!,
        caucus: caucus!,
        member: member!);
  }
}
