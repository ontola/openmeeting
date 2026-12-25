import 'package:atomic_sync_ui/atomic_sync_ui.dart'
    show
        AtomicAccountClient,
        AtomicCallRefusal,
        AtomicCallRefused,
        AtomicMeetingAccess,
        AtomicMeetingIngress,
        AtomicMeetingRecording,
        AtomicPortalError;
import 'package:atomic_sync_flutter/atomic_sync_flutter.dart';

import 'data/council.dart' show CoWriting;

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

/// Joins, records and broadcasts the calls of meetings through the signed-in
/// account; [writing] is the device's store. For a meeting on a Cloud Server,
/// that server confirms what this person may do.
AtomicMeetingAccess omMeetingAccess(CoWriting writing) => AtomicMeetingAccess(
    provider: omAccountPortal,
    account: omAccountClient,
    store: writing.embedCall);

/// Thrown when nobody is signed in, or the portal broadcasts nothing.
class OmNoBroadcast implements Exception {
  const OmNoBroadcast(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Runs [run], with a refusal in the clerk's words.
Future<T> _broadcast<T>(CoWriting? writing,
    Future<T?> Function(AtomicMeetingAccess access) run) async {
  if (writing == null) {
    throw const OmNoBroadcast('Uitzenden kan alleen in de app.');
  }
  try {
    final out = await run(omMeetingAccess(writing));
    if (out == null) {
      throw const OmNoBroadcast(
          'Uitzenden kan nog niet op deze server, of je sessie is verlopen.');
    }
    return out;
  } on AtomicCallRefused catch (e) {
    throw OmNoBroadcast(omRefusalText(e));
  } on AtomicPortalError catch (e) {
    throw OmNoBroadcast(_portalText(e));
  } on OmNoBroadcast {
    rethrow;
  } catch (_) {
    throw const OmNoBroadcast(_later);
  }
}

String _portalText(AtomicPortalError e) => switch (e.code) {
      'recording_server_busy' =>
        'De server neemt al een andere vergadering op. Probeer het later opnieuw.',
      null => e.message,
      _ => _later,
    };

const _later = 'Dat is niet gelukt. Probeer het later opnieuw.';

/// Why there is no broadcast.
String omRefusalText(AtomicCallRefused e) {
  final cause = e.cause;
  return switch (e.reason) {
    AtomicCallRefusal.account =>
      'Log eerst in met je account, onder Instellingen.',
    AtomicCallRefusal.refused =>
      'Je mag deze vergadering niet bewerken, en dus ook niet uitzenden.',
    AtomicCallRefusal.later =>
      cause is AtomicPortalError ? _portalText(cause) : _later,
  };
}

/// Where the hall's encoder pushes into the call of [meeting]; the same
/// every time, until [reset] gives a new key.
Future<AtomicMeetingIngress> omMeetingIngress(
        CoWriting? writing, String meeting,
        {String name = '', bool reset = false}) =>
    _broadcast(writing, (a) => a.ingress(meeting, name: name, reset: reset));

/// Starts broadcasting the call of [meeting] (the hall's stream, and anyone
/// in the call).
Future<AtomicMeetingRecording> omStartBroadcast(
        CoWriting? writing, String meeting) =>
    _broadcast(writing, (a) => a.record(meeting, live: true));

/// Ends the broadcast [egressId] of [meeting], also one a colleague started.
Future<void> omStopBroadcast(
        CoWriting? writing, String meeting, String egressId) =>
    _broadcast<bool>(writing, (a) async {
      try {
        await a.stopRecording(meeting, egressId);
      } on AtomicCallRefused catch (e) {
        // The server no longer knows it, so nothing runs any more.
        final cause = e.cause;
        if (cause is! AtomicPortalError || cause.status != 404) rethrow;
      }
      return true;
    });

/// [omAccountLabel], else the portal's host.
String get omAccountLabelOrHost =>
    omAccountLabel ?? Uri.parse(omAccountPortal).host;
