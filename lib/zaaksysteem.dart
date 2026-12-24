import 'dart:convert';

import 'package:atomic_sync_flutter/atomic_sync_flutter.dart'
    show SecureAccountSessionStore;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'data/council.dart';
import 'data/zgw.dart';

/// The connection of a council to its case system, in the keychain of this
/// device: whoever has the secret can read and write cases, so it is never in
/// the council's data. Each clerk enters it once.
class ZaaksysteemSettings extends ChangeNotifier {
  /// The HTTP client; tests give one that answers itself.
  http.Client Function() connect = http.Client.new;

  static SecureAccountSessionStore _store(Council c) =>
      SecureAccountSessionStore(key: 'openmeeting_zgw_${c.drives.council}');

  Future<ZgwConfig?> read(Council c) async {
    final saved = await _store(c).read();
    if (saved == null) return null;
    try {
      return ZgwConfig.fromJson(jsonDecode(saved) as Map<String, Object?>);
    } catch (_) {
      return null;
    }
  }

  Future<void> save(Council c, ZgwConfig config) async {
    await _store(c).save(jsonEncode(config.toJson()));
    notifyListeners();
  }

  Future<void> clear(Council c) async {
    await _store(c).clear();
    notifyListeners();
  }

  /// A client that says who is working, for the case system's audit trail.
  ZgwClient client(Council c, ZgwConfig config) =>
      ZgwClient(config, client: connect(), userId: c.me.agent, user: c.me.name);
}

final zaaksysteem = ZaaksysteemSettings();
