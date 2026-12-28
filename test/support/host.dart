import 'package:flutter/widgets.dart';

/// Hosts [child] for a widget test without any app shell.
///
/// The canvas needs only two things from its ancestors: a text direction
/// (for `Stack` and `Text`) and a `MediaQuery`, which the view installed by
/// `WidgetTester.pumpWidget` already provides. [Align] hands [child] loose
/// constraints pinned to the top-left of the 800x600 test surface, so a
/// sized child keeps its size and an unsized canvas fills the surface.
Widget host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(alignment: Alignment.topLeft, child: child),
);
