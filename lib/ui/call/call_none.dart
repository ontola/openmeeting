import 'package:flutter/widgets.dart';

import '../../data/council.dart';

/// Holds the running call over the app. In a browser there is none.
class CallScope extends StatelessWidget {
  const CallScope({super.key, required this.writing, required this.child});
  final CoWriting? writing;
  final Widget child;

  /// Whether a call can be started here.
  static bool available(BuildContext context) => false;

  /// Starts (or shows) the call of [meeting].
  static void start(BuildContext context, String meeting) {}

  @override
  Widget build(BuildContext context) => child;
}
