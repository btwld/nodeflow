import 'package:flutter_test/flutter_test.dart';
import 'package:node_flow_example/demo_shell.dart';

/// Finds a title-bar button by its tooltip.
Finder demoAction(String tooltip) => find.byWidgetPredicate(
  (widget) => widget is DemoIconAction && widget.tooltip == tooltip,
);
