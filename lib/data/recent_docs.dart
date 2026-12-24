import 'package:flutter/foundation.dart';

/// The documents opened on this device, the latest first. Like the searches
/// it stays here: what a member reads is in no drive. Only the links, so
/// what someone may no longer read just drops out of the list.
class RecentDocs extends ValueNotifier<List<String>> {
  RecentDocs({List<String> initial = const [], this.save}) : super(initial);

  /// Keeps the list for the next start; without it, it lasts until the app
  /// closes.
  final void Function(List<String> docs)? save;

  /// More than are shown, for those that drop out.
  static const max = 20;

  void add(String doc) {
    if (value.firstOrNull == doc) return;
    value = [doc, ...value.where((d) => d != doc)].take(max).toList();
    save?.call(value);
  }
}

/// The history of who is signed in.
final recentDocs = ValueNotifier(RecentDocs());
