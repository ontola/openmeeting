import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// A clear ring around whatever has keyboard focus (WCAG 2.4.7), drawn over
/// the whole app. Material only tints a focused control lightly, which is
/// hard to see on the paper background. The ring shows only when the
/// keyboard is used, not after a tap or a click.
class FocusRing extends StatefulWidget {
  const FocusRing({super.key, required this.color, required this.child});
  final Color color;
  final Widget child;

  /// The ring itself, for tests.
  static const ring = ValueKey('focus ring');

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _stack = GlobalKey();
  Rect? _rect;
  Duration _still = Duration.zero;
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_changed);
    FocusManager.instance.addHighlightModeListener(_mode);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_changed);
    FocusManager.instance.removeHighlightModeListener(_mode);
    _ticker.dispose();
    super.dispose();
  }

  void _mode(FocusHighlightMode _) => _changed();

  bool get _keyboard =>
      FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

  void _changed() {
    // Follow the focused control while it scrolls or animates, until it
    // has stood still for half a second; nothing runs when the ring is not
    // shown.
    if (_keyboard && FocusManager.instance.primaryFocus != null) {
      _still = Duration.zero;
      if (!_ticker.isActive) {
        _last = Duration.zero;
        _ticker.start();
      }
    } else {
      if (_ticker.isActive) _ticker.stop();
      if (_rect != null && mounted) setState(() => _rect = null);
    }
  }

  void _tick(Duration elapsed) {
    final before = _rect;
    _measure();
    _still = _rect == before ? _still + (elapsed - _last) : Duration.zero;
    _last = elapsed;
    if (_still > const Duration(milliseconds: 500)) _ticker.stop();
  }

  void _measure() {
    final focus = FocusManager.instance.primaryFocus;
    final box = focus?.context?.findRenderObject();
    final stack = _stack.currentContext?.findRenderObject();
    Rect? rect;
    if (box is RenderBox &&
        box.attached &&
        box.hasSize &&
        stack is RenderBox &&
        // A whole page or the app itself holding focus is no control, also
        // beside the side bar. A row in a list on a phone is, though it is as
        // wide as the screen.
        focus is! FocusScopeNode &&
        (box.size.width < stack.size.width * 0.9 ||
            box.size.height < stack.size.height * 0.5) &&
        !_ownBorder(focus!.context!)) {
      final topLeft = box.localToGlobal(Offset.zero, ancestor: stack);
      // Inside the window, also around something against its edge.
      rect = (topLeft & box.size)
          .inflate(3)
          .intersect((Offset.zero & stack.size).deflate(1));
      if (rect.width <= 0 || rect.height <= 0) rect = null;
    }
    if (rect != _rect && mounted) setState(() => _rect = rect);
  }

  /// A text field draws its own focused border; a second ring inside it
  /// only looks doubled. Only the text itself: a button inside the field,
  /// such as Wissen, still gets the ring.
  static bool _ownBorder(BuildContext focused) {
    if (focused.findAncestorWidgetOfExactType<EditableText>() == null) {
      return false;
    }
    final field = focused.findAncestorWidgetOfExactType<InputDecorator>();
    return field != null && field.decoration.border != InputBorder.none;
  }

  @override
  Widget build(BuildContext context) {
    final rect = _rect;
    return Stack(key: _stack, children: [
      NotificationListener<ScrollNotification>(
        onNotification: (_) {
          _changed();
          return false;
        },
        child: widget.child,
      ),
      if (rect != null)
        Positioned.fromRect(
          key: FocusRing.ring,
          rect: rect,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: widget.color, width: 2.5),
              ),
            ),
          ),
        ),
    ]);
  }
}
