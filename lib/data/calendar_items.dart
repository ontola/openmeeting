part of 'council.dart';

/// Signing up for what is on the calendar. A member writes it on their own
/// claim, so it takes no rights on the meeting.
extension SignUp on Council {
  /// Whether members can sign up for [m] now.
  bool canSignUp(Meeting m) =>
      m.signUp &&
      m.state == MeetingState.planned &&
      !isConcept(m.subject) &&
      (m.endsAt ?? m.startsAt).isAfter(DateTime.now());

  /// Who signed up for [meeting], by name.
  List<Member> signedUp(String meeting) {
    final who = {
      for (final r in _all.values)
        if (r.getLinks(OmProp.attends).contains(meeting))
          r.isA(OmClass.claim) ? r.getLink(Props.parent) : r.subject
    };
    return [
      for (final m in members)
        if (who.contains(m.subject)) m
    ]..sort((a, b) => a.name.compareTo(b.name));
  }

  bool amSignedUp(String meeting) =>
      signedUp(meeting).any((m) => m.subject == drives.me);

  Future<void> signUp(String meeting, bool on) async {
    final at = _myClaim ?? await store.getResource(drives.me);
    final now = at.getLinks(OmProp.attends).toSet();
    on ? now.add(meeting) : now.remove(meeting);
    now.isEmpty
        ? at.remove(OmProp.attends)
        : at.set(OmProp.attends, [for (final s in now) LinkValue(s)]);
    _all[at.subject] = at;
    await _save(at);
  }
}
