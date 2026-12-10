import 'package:flutter/widgets.dart';

/// Whom the app is shown for: a council member, or the clerk (griffie) who
/// also manages meetings, agendas, documents, openbaarheid and votes.
///
/// A setting to explore the app in either role ("Bekijk als griffie" in the
/// municipality menu), until real roles come from the drives' rights.
final viewAsClerk = ValueNotifier<bool>(false);

/// Gives the screens below it [viewAsClerk] and rebuilds them when it changes.
class RoleScope extends InheritedNotifier<ValueNotifier<bool>> {
  RoleScope({super.key, required super.child}) : super(notifier: viewAsClerk);

  static bool clerkOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<RoleScope>()
          ?.notifier
          ?.value ??
      false;
}

extension RoleContext on BuildContext {
  /// The clerk's tools are shown.
  bool get clerk => RoleScope.clerkOf(this);
}
