import 'dart:convert';

import 'package:atomic_sync_ui/atomic_sync_ui.dart'
    show AtomicAccountClient, AtomicMeetingIngress, AtomicMeetingRecording;
import 'package:crypto/crypto.dart';
import 'package:atomic_sync_flutter/atomic_sync_flutter.dart';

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

/// The call's room for [meeting]: the sha256 of its subject, as the shared
/// call (web app and app) derives it. A broadcast and the hall's stream go
/// into the same room.
String omRoomOf(String meeting) =>
    sha256.convert(utf8.encode(meeting)).toString();

/// Thrown when nobody is signed in, or the portal broadcasts nothing.
class OmNoBroadcast implements Exception {
  const OmNoBroadcast(this.message);
  final String message;
  @override
  String toString() => message;
}

Future<T> _withAccount<T>(
    Future<T?> Function(AtomicAccountClient client) run) async {
  final client = await omAccountClient();
  if (client == null) {
    throw const OmNoBroadcast(
        'Log eerst in met je account, onder Instellingen.');
  }
  try {
    final out = await run(client);
    if (out == null) {
      throw const OmNoBroadcast(
          'Uitzenden kan nog niet op deze server, of je sessie is verlopen.');
    }
    return out;
  } finally {
    client.close();
  }
}

/// Where the hall's encoder pushes into the call of [meeting]; the same
/// every time, until [reset] gives a new key.
Future<AtomicMeetingIngress> omMeetingIngress(String meeting,
        {String name = '', bool reset = false}) =>
    _withAccount(
        (c) => c.meetingIngress(omRoomOf(meeting), name: name, reset: reset));

/// Starts broadcasting the call of [meeting] (the hall's stream, and anyone
/// in the call).
Future<AtomicMeetingRecording> omStartBroadcast(String meeting) =>
    _withAccount((c) => c.startMeetingRecording(omRoomOf(meeting), live: true));

/// Ends the broadcast [egressId].
Future<void> omStopBroadcast(String egressId) async {
  await _withAccount<bool>((c) async {
    await c.stopMeetingRecording(egressId);
    return true;
  });
}

/// [omAccountLabel], else the portal's host.
String get omAccountLabelOrHost =>
    omAccountLabel ?? Uri.parse(omAccountPortal).host;
