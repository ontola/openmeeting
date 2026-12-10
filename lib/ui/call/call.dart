/// A meeting's audio and video call over the app: the shared Atomic call
/// (`MeetingCall` of atomic_embed) on a device, nothing in a browser.
library;

export 'call_none.dart' if (dart.library.io) 'call_io.dart';
