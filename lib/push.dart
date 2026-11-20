import 'dart:convert';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:unifiedpush/unifiedpush.dart';

/// Push messages while the app is closed. The member's Inbox holds a
/// `PushRegistration` with an endpoint URL per device; the server POSTs to it
/// when it writes a notification, and the message is shown here as a system
/// notification. The endpoint comes from one of two places:
///
/// - **Firebase Cloud Messaging**, when the build has a Firebase project
///   ([FcmConfig]): no extra app needed. The endpoint is the push gateway of
///   atomic-server (`/push/fcm/<token>`), which hands the POST to FCM, so the
///   server that writes the notification needs no Firebase keys.
/// - **UnifiedPush** otherwise (no Firebase in the build, or no Google Play
///   on the device): a distributor app (for example ntfy) holds one
///   connection for every app and gives OpenMeeting an endpoint URL.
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

/// The Firebase project of this build, from `--dart-define`s (the values
/// in `google-services.json`; they are not secret). Empty: no FCM.
abstract final class FcmConfig {
  static const projectId = String.fromEnvironment('OM_FCM_PROJECT_ID');
  static const senderId = String.fromEnvironment('OM_FCM_SENDER_ID');
  static const androidAppId = String.fromEnvironment('OM_FCM_ANDROID_APP_ID');
  static const iosAppId = String.fromEnvironment('OM_FCM_IOS_APP_ID');
  static const apiKey = String.fromEnvironment('OM_FCM_API_KEY');

  /// The atomic-server push gateway, ending in `/push/fcm/`.
  static const gateway = String.fromEnvironment('OM_PUSH_GATEWAY');

  static String get appId => Platform.isIOS ? iosAppId : androidAppId;

  static bool get configured =>
      projectId.isNotEmpty &&
      apiKey.isNotEmpty &&
      appId.isNotEmpty &&
      gateway.isNotEmpty;

  static FirebaseOptions get options => FirebaseOptions(
        apiKey: apiKey,
        appId: appId,
        messagingSenderId: senderId,
        projectId: projectId,
      );
}

/// FCM calls this in a background isolate when a message arrives while the
/// app is not in front.
@pragma('vm:entry-point')
Future<void> _fcmBackground(RemoteMessage m) async {
  await Firebase.initializeApp(options: FcmConfig.options);
  await Push._initLocal();
  await Push._showData(m.data);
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

  static bool get supported =>
      Platform.isAndroid || (Platform.isIOS && FcmConfig.configured);

  static bool _fcm = false;
  static bool _localReady = false;

  static Future<void> _initLocal() async {
    if (_localReady) return;
    _localReady = true;
    await _local.initialize(const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings()));
  }

  /// Tries FCM: true when it gave a token (and so an endpoint).
  static Future<bool> _startFcm() async {
    if (!FcmConfig.configured) return false;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(options: FcmConfig.options);
      }
      final fcm = FirebaseMessaging.instance;
      FirebaseMessaging.onBackgroundMessage(_fcmBackground);
      await fcm.requestPermission();
      // The registration token, which FCM's HTTP v1 send takes as `token`
      // (the gateway's). The newer Installation ID flow is not used yet.
      // ignore: deprecated_member_use
      final token = await fcm.getToken();
      if (token == null) return false;
      _fcm = true;
      distributor = 'Firebase';
      String url(String t) => '${FcmConfig.gateway}${Uri.encodeComponent(t)}';
      endpoint.value = url(token);
      state.value = PushState.on;
      // ignore: deprecated_member_use
      fcm.onTokenRefresh.listen((t) => endpoint.value = url(t));
      return true;
    } catch (e) {
      // No Google Play on this device, for example: try UnifiedPush.
      debugPrint('[push] fcm: $e');
      return false;
    }
  }

  /// Sets up the receiver. Called at every start, also when Android starts
  /// the app in the background for a message (`--unifiedpush-bg`).
  static Future<void> init() async {
    if (!supported || _initialized) return;
    _initialized = true;
    try {
      await _initLocal();
      if (!Platform.isAndroid) return;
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
      if (_fcm || await _startFcm()) return;
      if (!Platform.isAndroid) {
        state.value = PushState.failed;
        return;
      }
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
    Map<String, dynamic> j = const {};
    try {
      final d = jsonDecode(utf8.decode(content));
      if (d is Map<String, dynamic>) j = d;
    } catch (_) {}
    await _showData(j);
  }

  /// Shows a push body (see `push_body` in atomic-server's notifier). FCM
  /// data has only strings, so `"true"` counts too.
  static Future<void> _showData(Map<String, dynamic> j) async {
    // Open in front: Voor jou shows it already.
    if (_foreground) return;
    final action = j['actionRequired'] == true || j['actionRequired'] == 'true';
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
