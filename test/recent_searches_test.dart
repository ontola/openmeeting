import 'package:flutter_test/flutter_test.dart';
import 'package:openmeeting/data/recent_searches.dart';

void main() {
  test('keeps the latest searches first, each once, and saves them', () {
    final saved = <List<String>>[];
    final r = RecentSearches(initial: ['wmo'], save: saved.add);
    r.add('  ');
    r.add('jo');
    expect(saved, isEmpty);
    r.add('jeugd');
    r.add('jeugdzorg');
    r.add('WMO ');
    expect(r.value, ['WMO', 'jeugdzorg']);
    expect(saved.last, r.value);
    for (var i = 0; i < 20; i++) {
      r.add('zoek $i.');
    }
    expect(r.value, hasLength(RecentSearches.max));
    expect(r.value.first, 'zoek 19.');
    r.clear();
    expect(saved.last, isEmpty);
  });
}
