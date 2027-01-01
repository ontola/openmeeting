import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// Where errors and feedback go: the project `openmeeting` on our own GlitchTip
/// server (`monitor.ontola.io`), which speaks the Sentry protocol. Given at
/// build time with `--dart-define=SENTRY_DSN=...`; without it the app reports
/// nothing (local builds, tests).
const sentryDsn = String.fromEnvironment('SENTRY_DSN');

/// `production`, `testflight`, `play-internal` or `development`
/// (`--dart-define=SENTRY_ENVIRONMENT=...`); a debug build is always
/// `development`.
const _environment = String.fromEnvironment('SENTRY_ENVIRONMENT');

String get sentryEnvironment => kDebugMode || _environment.isEmpty
    ? 'development'
    : _environment;

/// Whether this build sends errors and feedback.
bool get reportingOn => parseDsn(sentryDsn) != null;

/// Runs [app] with Sentry catching uncaught errors, when [reportingOn].
///
/// Only the error, its stack trace, the release, the device and OS, and
/// app lifecycle changes go along: no request URLs, no taps, no log lines,
/// no screenshots, no user. Raadsinformatie can be confidential, so nothing the
/// app shows leaves the device through a report.
Future<void> runReporting(Future<void> Function() app) async {
  if (!reportingOn) return app();
  await SentryFlutter.init(
    (o) {
      o.dsn = sentryDsn;
      o.environment = sentryEnvironment;
      o.sendDefaultPii = false;
      o.attachScreenshot = false;
      o.enableAutoPerformanceTracing = false;
      o.maxBreadcrumbs = 30;
      o.beforeBreadcrumb = keepBreadcrumb;
    },
    appRunner: app,
  );
}

/// Keeps only app lifecycle breadcrumbs (to the background, back); drops
/// HTTP calls (their URLs carry ids), taps (labels can be content) and log
/// lines.
Breadcrumb? keepBreadcrumb(Breadcrumb? crumb, Hint hint) =>
    crumb?.category == 'app.lifecycle' ? crumb : null;

/// The context sent with a feedback message, shown to the sender first.
class FeedbackContext {
  const FeedbackContext(
      {required this.screen,
      required this.version,
      required this.platform,
      this.package = 'io.ontola.openmeeting'});
  final String screen;
  final String version;
  final String platform;

  /// The app id; with [version] the release, named as the Sentry SDK names
  /// it for errors, so feedback and errors of one build line up.
  final String package;
  String get release => '$package@$version';

  static Future<FeedbackContext> current(String screen) async {
    var version = 'onbekend';
    var package = 'io.ontola.openmeeting';
    try {
      final info = await PackageInfo.fromPlatform();
      version = '${info.version}+${info.buildNumber}';
      if (info.packageName.isNotEmpty) package = info.packageName;
    } catch (_) {}
    return FeedbackContext(
        screen: screen,
        version: version,
        platform: platformName(),
        package: package);
  }

  /// As the sender reads it under the message.
  List<(String, String)> get lines => [
        ('Scherm', screen),
        ('Appversie', version),
        ('Platform', platform),
      ];
}

String platformName() => kIsWeb
    ? 'web'
    : switch (defaultTargetPlatform) {
        TargetPlatform.android => 'android',
        TargetPlatform.iOS => 'ios',
        TargetPlatform.macOS => 'macos',
        TargetPlatform.windows => 'windows',
        TargetPlatform.linux => 'linux',
        TargetPlatform.fuchsia => 'fuchsia',
      };

/// The pieces of a Sentry DSN (`https://<key>@<host>/<project>`).
typedef Dsn = ({String key, String host, String project, String dsn});

/// Reads [dsn]; null when it is empty or not a DSN.
Dsn? parseDsn(String dsn) {
  final uri = Uri.tryParse(dsn.trim());
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
  final key = uri.userInfo.split(':').first;
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (key.isEmpty || segments.isEmpty) return null;
  final prefix = segments.take(segments.length - 1).map((s) => '/$s').join();
  final host =
      '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}$prefix';
  return (key: key, host: host, project: segments.last, dsn: dsn.trim());
}

/// The envelope for one feedback message: envelope header, item header and the
/// event. It is an ordinary message, tagged `soort: feedback`: GlitchTip stores
/// Sentry's own feedback type but never shows it or mails about it. It holds
/// the message, the optional reply address and [context], nothing else (no
/// device, no breadcrumbs). Its own fingerprint keeps two messages with the
/// same first line apart.
String feedbackEnvelope({
  required Dsn dsn,
  required String message,
  String? email,
  required FeedbackContext context,
  required String environment,
  required String eventId,
  required DateTime now,
}) {
  final utc = now.toUtc();
  return [
    jsonEncode({
      'event_id': eventId,
      'sent_at': utc.toIso8601String(),
      'dsn': dsn.dsn,
    }),
    jsonEncode({'type': 'event'}),
    jsonEncode({
      'event_id': eventId,
      'timestamp': utc.millisecondsSinceEpoch / 1000,
      'platform': 'other',
      'level': 'info',
      'release': context.release,
      'environment': environment,
      'message': {'formatted': 'Feedback: ${_firstLine(message)}'},
      'fingerprint': ['feedback', eventId],
      'tags': {
        'soort': 'feedback',
        'screen': context.screen,
        'version': context.version,
        'platform': context.platform,
      },
      'extra': {'feedback': message},
      if (email != null && email.isNotEmpty) 'user': {'email': email},
    }),
  ].join('\n');
}

/// The first line of [message], short enough for a title.
String _firstLine(String message) {
  final line = message.trim().split(RegExp(r'[\r\n]')).first.trim();
  final runes = line.runes;
  return runes.length <= 100
      ? line
      : '${String.fromCharCodes(runes.take(99))}…';
}

/// Sends one feedback message to the OpenMeeting project on GlitchTip. Throws
/// when reporting is off or the server refuses it.
Future<void> sendFeedback({
  required String message,
  String? email,
  required FeedbackContext context,
  http.Client? client,
  String dsn = sentryDsn,
}) async {
  final parsed = parseDsn(dsn);
  if (parsed == null) throw StateError('Geen Sentry-DSN in deze build');
  final c = client ?? http.Client();
  try {
    final res = await c.post(
      Uri.parse('${parsed.host}/api/${parsed.project}/envelope/'),
      headers: {
        'X-Sentry-Auth': 'Sentry sentry_version=7, sentry_key=${parsed.key}, '
            'sentry_client=openmeeting/1.0',
      },
      body: feedbackEnvelope(
        dsn: parsed,
        message: message,
        email: email,
        context: context,
        environment: sentryEnvironment,
        eventId: _eventId(),
        now: DateTime.now(),
      ),
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw StateError('GlitchTip antwoordde ${res.statusCode}');
    }
  } finally {
    if (client == null) c.close();
  }
}

String _eventId() {
  final r = Random.secure();
  return List.generate(32, (_) => r.nextInt(16).toRadixString(16)).join();
}
