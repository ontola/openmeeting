import 'package:flutter/foundation.dart';

/// What was searched for on this device, the latest first. It stays here:
/// what a member looks for is nobody else's business, so it is in no drive.
class RecentSearches extends ValueNotifier<List<String>> {
  RecentSearches({List<String> initial = const [], this.save}) : super(initial);

  /// Keeps the list for the next start; without it, it lasts until the app
  /// closes.
  final void Function(List<String> searches)? save;

  static const max = 8;

  void add(String query) {
    final q = query.trim();
    if (q.length < 3) return;
    final key = q.toLowerCase();
    _set([
      q,
      for (final old in value)
        // Typed on from it: one search.
        if (!key.startsWith(old.toLowerCase())) old,
    ].take(max).toList());
  }

  void clear() => _set(const []);

  void _set(List<String> next) {
    if (listEquals(next, value)) return;
    value = next;
    save?.call(next);
  }
}

/// The history of who is signed in.
final recentSearches = ValueNotifier(RecentSearches());
