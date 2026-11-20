import 'package:atomic_flutter/atomic_flutter.dart' show AtomicAccountClient;
import 'package:atomic_store_flutter/atomic_store_flutter.dart';

/// The account portal people sign in with: atomic.place, which also hosts
/// the council's Cloud Server. A test portal with
/// `--dart-define=OM_ACCOUNT=https://…`.
const omAccountPortal =
    String.fromEnvironment('OM_ACCOUNT', defaultValue: 'https://atomic.place');

/// How the portal is named in the account panel.
String? get omAccountLabel =>
    omAccountPortal == 'https://atomic.place' ? 'atomic.place' : null;

/// The account's session, in the keychain. One instance for the whole app:
/// the account panel writes it on sign-in and clears it on sign-out; other
/// features (video calls) read it through [omAccountClient].
final omAccountSession = SecureAccountSessionStore();

/// A client signed in as the linked account, or null when no account is
/// linked. Close it when done.
Future<AtomicAccountClient?> omAccountClient() async {
  final saved = await omAccountSession.read();
  if (saved == null) return null;
  try {
    return AtomicAccountClient(
        AtomicAccountClient.sessionOrigin(saved).toString())
      ..restoreSession(saved);
  } catch (_) {
    return null;
  }
}

/// A LiveKit grant for a video call, through the signed-in account (the
/// portal mints it; see `MeetingCall.livekitToken`). Null when nobody is
/// signed in or the portal runs no LiveKit: the call then goes peer-to-peer.
Future<({String url, String token})?> omLivekitToken(
    String room, String name) async {
  final client = await omAccountClient();
  if (client == null) return null;
  try {
    return await client.livekitToken(room, name: name);
  } finally {
    client.close();
  }
}

/// [omAccountLabel], else the portal's host.
String get omAccountLabelOrHost =>
    omAccountLabel ?? Uri.parse(omAccountPortal).host;
