import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'boot_demo.dart' if (dart.library.io) 'boot_node.dart';

import 'mobile_sentry_stub.dart'
    if (dart.library.io) 'mobile_sentry_io.dart';

/// Starts OpenMeeting. On a phone, tablet or desktop it runs on a local
/// Atomic node (`boot_node.dart`): a database on the device, an agent that
/// signs every write, and sync with a server when `OM_SERVER` is set:
///
///     flutter run --dart-define=OM_SERVER=https://example.com
///
/// On the web it runs the demo municipality in memory (`boot_demo.dart`).
///
/// Android may start it in the background for a push message
/// (`--unifiedpush-bg`): then it only shows that message (`push.dart`).
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!args.contains('--unifiedpush-bg')) installMobileSentry();
  await initializeDateFormatting('nl');
  await boot(args);
}
