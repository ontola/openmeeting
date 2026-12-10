import 'dart:convert';

import 'package:atomic_store/atomic_store.dart';
import 'package:atomic_store/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/boot_node.dart';

/// The agent's own drive, where OpenMeeting keeps which council to open so
/// a second device with the same secret opens the same one.
void main() {
  test('reads the initialDrive of a secret, with or without padding', () async {
    final store = Store(backend: InMemoryBackend());
    final secret = base64.encode(utf8.encode(jsonEncode({
      'privateKey': 'x',
      'subject': 'did:ad:agent:abc',
      'initialDrive': 'did:ad:home',
    })));
    expect(await homeDriveOf(store, secret, null), 'did:ad:home');
    expect(await homeDriveOf(store, secret.replaceAll('=', ''), null),
        'did:ad:home');
    expect(await homeDriveOf(store, 'not a secret', null), isNull);
    // As atomic_lib writes it.
    final rust = base64.encode(utf8.encode(jsonEncode({
      'privateKey': 'x',
      'subject': 'did:ad:agent:abc',
      'initial_drive': 'did:ad:home2',
    })));
    expect(await homeDriveOf(store, rust, null), 'did:ad:home2');
  });
}
