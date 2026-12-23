part of 'council.dart';

/// Searching on the server of the council, for what this device does not hold
/// (yet): a new device that is still syncing, or a council too large for it.
extension ServerSearch on Council {
  /// Whether [query] can be asked to a server. A word to leave out or a filter
  /// alone is not something it can look for.
  bool canAskServer(String query) =>
      store.serverSearch != null && _serverQueries(query).isNotEmpty;

  static List<String> _serverQueries(String query) => [
        for (final words in SearchQuery.parse(query).anyOf)
          if (words.join(' ') case final q when q.length > 2) q,
      ];

  /// Asks the server for [query] and takes in what is new here, so that
  /// [Council.search] finds it, with every filter and the clerk's concepts
  /// left out as always. The server only gives what I may read. Without a
  /// connection there is nothing to add.
  Future<void> searchServer(String query) async {
    final server = store.serverSearch;
    if (server == null) return;
    var added = false;
    for (final q in _serverQueries(query)) {
      final List<SearchResult> hits;
      try {
        hits = await server.searchServer(q, limit: 50);
      } on StoreException catch (e) {
        debugPrint('[council] server search: $e');
        return;
      }
      for (final hit in hits) {
        if (await _takeIn(hit.subject)) added = true;
      }
    }
    if (added && !_disposed) _notify();
  }

  /// Holds [subject] and what it is in, when that is in one of my drives.
  Future<bool> _takeIn(String subject) async {
    final chain = <Resource>[];
    String? at = subject;
    while (at != null && !_all.containsKey(at) && !_isMyDrive(at)) {
      final r = await store.getResourceOrNull(at);
      if (r == null || chain.length > 8) return false;
      chain.add(r);
      at = r.getLink(Props.parent);
    }
    if (at == null || chain.isEmpty) return false;
    if (!_isMyDrive(at) && !_inScope(_all[at]!)) return false;
    for (final r in chain) {
      _all[r.subject] = r;
    }
    return true;
  }
}
