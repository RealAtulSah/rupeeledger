import 'package:flutter/material.dart';

/// Inherited scope exposing the shell [ScaffoldState] key so any main tab
/// screen can open or close the top-right More [endDrawer].
class RupeeShellScope extends InheritedWidget {
  const RupeeShellScope({
    super.key,
    required this.scaffoldKey,
    required super.child,
  });

  final GlobalKey<ScaffoldState> scaffoldKey;

  static RupeeShellScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<RupeeShellScope>();
  }

  static RupeeShellScope of(BuildContext context) {
    final scope = maybeOf(context);
    assert(scope != null, 'No RupeeShellScope found in context');
    return scope!;
  }

  void openMoreDrawer() {
    scaffoldKey.currentState?.openEndDrawer();
  }

  void closeMoreDrawer() {
    scaffoldKey.currentState?.closeEndDrawer();
  }

  @override
  bool updateShouldNotify(RupeeShellScope oldWidget) {
    return scaffoldKey != oldWidget.scaffoldKey;
  }
}
