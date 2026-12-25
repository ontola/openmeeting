import 'package:atomic_embed/atomic_embed.dart';
import 'package:flutter/material.dart';

import '../../account.dart';
import '../../data/council.dart';

/// Holds the running call over the app: a small tile that stays while the
/// person moves through the agenda, or the whole screen. The call is the
/// shared Atomic one (the web app's `ConferenceRoom`), keyed on the meeting's
/// subject, so atomic.place and this app join the same call.
class CallScope extends StatefulWidget {
  const CallScope({super.key, required this.writing, required this.child});
  final CoWriting? writing;
  final Widget child;

  /// Whether a call can be started here: only with the device's store.
  static bool available(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_CallHolder>()?.call != null;

  /// Starts (or shows) the call of [meeting].
  static void start(BuildContext context, String meeting) {
    final call = context.getInheritedWidgetOfExactType<_CallHolder>()?.call;
    call?.start(meeting,
        scheme:
            Theme.of(context).brightness == Brightness.dark ? 'dark' : 'light');
  }

  @override
  State<CallScope> createState() => _CallScopeState();
}

class _CallScopeState extends State<CallScope> {
  MeetingCall? _call;

  @override
  void initState() {
    super.initState();
    final w = widget.writing;
    // Through atomic.place's LiveKit when someone is signed in. Else
    // peer-to-peer, but not for a meeting on a Cloud Server; the call page
    // says which, or why there is no call.
    if (w != null) {
      _call = MeetingCall(call: w.embedCall, livekitToken: omMeetingAccess(w).join);
    }
  }

  late final _entry = OverlayEntry(
      builder: (_) => Stack(children: [MeetingCallOverlay(call: _call!)]));

  @override
  void dispose() {
    _call?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final call = _call;
    return _CallHolder(
      call: call,
      child: call == null
          ? widget.child
          : Stack(children: [
              Positioned.fill(child: widget.child),
              // Above the app's navigator, so the call's own overlay (its
              // tooltips) comes with it.
              Positioned.fill(child: Overlay(initialEntries: [_entry])),
            ]),
    );
  }
}

class _CallHolder extends InheritedWidget {
  const _CallHolder({required this.call, required super.child});
  final MeetingCall? call;

  @override
  bool updateShouldNotify(_CallHolder old) => old.call != call;
}
