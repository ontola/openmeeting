import 'dart:convert';

import 'package:atomic_sync/atomic_sync.dart';

import 'council.dart';
import 'obv.dart';

/// Where an agent's council is: its drives and where the data came from.
class CouncilChoice {
  const CouncilChoice(this.drives, this.source, {this.server});

  /// As [toJson] wrote it; null for anything else.
  static CouncilChoice? fromJson(Object? json) {
    if (json is! Map) return null;
    final council = json['council'], caucus = json['caucus'], me = json['me'];
    if (council is! String || caucus is! String || me is! String) return null;
    return CouncilChoice(
        CouncilDrives(council: council, caucus: caucus, me: me),
        json['source'] == null
            ? null
            : ObvSource(
                key: json['source'] as String,
                label: json['label'] as String? ?? '',
                type: json['type'] as String? ?? 'gemeente'),
        server: json['server'] as String?);
  }

  final CouncilDrives drives;

  /// Where the agenda is loaded from: `null` for the demo Eemdal and for a
  /// council joined with a link.
  final ObvSource? source;

  /// The Atomic server the council lives on: joined with a link from the
  /// clerk, or put there by the clerk; `null` for a council on this device
  /// only.
  final String? server;

  Map<String, Object?> toJson(String agent) => {
        'agent': agent,
        'council': drives.council,
        'caucus': drives.caucus,
        'me': drives.me,
        if (server case final s?) 'server': s,
        if (source case final s?) ...{
          'source': s.key,
          'label': s.label,
          'type': s.type
        },
      };

  /// On the agent's own drive: which council OpenMeeting opens, as JSON
  /// `{council, caucus, me, source?, label?, type?, server?}`. It syncs with
  /// the drive, so a device signed in with the same secret opens the same
  /// council instead of asking again (and seeding a second one).
  static const property =
      'https://openmeeting.nl/ns/properties/openmeetingChoice';

  static CouncilChoice? of(Resource home) => fromJson(home.getJson(property));

  /// Keeps this on [home], unless it is there already.
  Future<void> keepOn(Resource home, String agent) async {
    final json = toJson(agent);
    final had = home.getJson(property);
    if (had is Map && jsonEncode(had) == jsonEncode(json)) return;
    home.setJson(property, json);
    await home.save();
  }
}
