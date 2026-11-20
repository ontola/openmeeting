import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:unifiedpush/unifiedpush.dart';

/// Push messages while the app is closed, on Android through UnifiedPush: a
/// distributor app on the device (for example ntfy) holds one connection
/// for every app and gives OpenMeeting an endpoint URL. That URL goes into
/// the member's Inbox as a `PushRegistration`; the server POSTs to it when
/// it writes a notification, and the message is shown here as a system
/// notification. No Google account or Firebase is involved.
///
/// The server sends no titles by default (the distributor's server would see
/// them), only what kind of notification it is; the app then says "Nieuwe
/// melding" and the details are in Voor jou.
enum PushState {
  /// Not on this platform.
  unsupported,

  /// Not started yet.
  off,

  /// No distributor app on the device.
  noDistributor,

  /// Waiting for the distributor's endpoint.
  registering,

  /// The endpoint is known.
  on,

  failed,
}

abstract final class Push {
  static final _local = FlutterLocalNotificationsPlugin();

  /// The current endpoint, once the distributor gave one.
  static final endpoint = ValueNotifier<String?>(null);
  static final state = ValueNotifier<PushState>(
      Platform.isAndroid ? PushState.off : PushState.unsupported);

  /// The name of the distributor in use, for the settings screen.
  static String? distributor;

  static bool _foreground = false;
  static AppLifecycleListener? _lifecycle;
  static bool _initialized = false;

  static bool get supported => Platform.isAndroid;

  /// Sets up the receiver. Called at every start, also when Android starts
  /// the app in the background for a message (`--unifiedpush-bg`).
  static Future<void> init() async {
    if (!supported || _initialized) return;
    _initialized = true;
    try {
      await _local.initialize(const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher')));
      await UnifiedPush.initialize(
        onNewEndpoint: (e, _) {
          endpoint.value = e.url;
          state.value = PushState.on;
        },
        onRegistrationFailed: (reason, _) {
          debugPrint('[push] registration failed: $reason');
          state.value = PushState.failed;
        },
        onUnregistered: (_) {
          endpoint.value = null;
          state.value = PushState.off;
        },
        onMessage: (m, _) => _show(m.content),
      );
    } catch (e) {
      debugPrint('[push] $e');
      state.value = PushState.failed;
    }
  }

  /// In the app (not the background start): asks for permission to show
  /// notifications and registers with the distributor.
  static Future<void> start() async {
    if (!supported) return;
    await init();
    _foreground = true;
    _lifecycle ??= AppLifecycleListener(
        onStateChange: (s) => _foreground = s == AppLifecycleState.resumed);
    try {
      await _local
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      if (!await UnifiedPush.tryUseCurrentOrDefaultDistributor()) {
        final all = await UnifiedPush.getDistributors();
        if (all.isEmpty) {
          state.value = PushState.noDistributor;
          return;
        }
        await UnifiedPush.saveDistributor(all.first);
      }
      distributor = await UnifiedPush.getDistributor();
      if (state.value != PushState.on) state.value = PushState.registering;
      await UnifiedPush.register();
    } catch (e) {
      debugPrint('[push] $e');
      state.value = PushState.failed;
    }
  }

  static int _id = 0;

  static Future<void> _show(Uint8List content) async {
    // Open in front: Voor jou shows it already.
    if (_foreground) return;
    Map<String, dynamic> j = const {};
    try {
      final d = jsonDecode(utf8.decode(content));
      if (d is Map<String, dynamic>) j = d;
    } catch (_) {}
    final action = j['actionRequired'] == true;
    final title = (j['title'] as String?)?.trim();
    final heading = title != null && title.isNotEmpty
        ? title
        : switch (j['kind']) {
            'announcement' when action => 'Actie nodig',
            'announcement' => 'Attendering van de griffie',
            'created' => 'Nieuw in OpenMeeting',
            'changed' => 'Gewijzigd in OpenMeeting',
            'digest' => 'Meldingen in OpenMeeting',
            _ => 'Nieuwe melding',
          };
    final body = (j['body'] as String?)?.trim();
    await _local.show(
      _id++,
      heading,
      body != null && body.isNotEmpty ? body : 'Bekijk het onder Voor jou.',
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'meldingen',
          'Meldingen',
          channelDescription:
              'Nieuwe en gewijzigde vergaderingen en stukken, attenderingen',
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
    );
  }
}
