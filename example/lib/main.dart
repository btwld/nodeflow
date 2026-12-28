import 'package:flutter/widgets.dart';
import 'package:node_flow/node_flow.dart';

import 'demo_shell.dart';
import 'pages/connect_page.dart';
import 'pages/edges_page.dart';
import 'pages/editing_page.dart';
import 'pages/static_page.dart';

void main() => runApp(const NodeFlowExampleApp());

class NodeFlowExampleApp extends StatelessWidget {
  const NodeFlowExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Every canvas below reads its palette from this scope.
    return FlowThemeScope(
      data: const FlowTheme.dark(),
      child: WidgetsApp(
        title: 'node_flow examples',
        color: DemoColors.background,
        debugShowCheckedModeBanner: false,
        textStyle: demoTextStyle,
        pageRouteBuilder: demoPageRoute,
        home: const _HomePage(),
      ),
    );
  }
}

class _HomePage extends StatelessWidget {
  const _HomePage();

  @override
  Widget build(BuildContext context) {
    return DemoPage(
      title: 'node_flow',
      body: ListView(
        children: <Widget>[
          DemoListItem(
            key: const ValueKey<String>('route-static'),
            icon: DemoIcons.camera,
            title: '01 · Static camera',
            subtitle: 'Three nodes · pan / zoom / fit',
            onTap: () => pushDemoPage(context, const StaticPage()),
          ),
          DemoListItem(
            key: const ValueKey<String>('route-editing'),
            icon: DemoIcons.edit,
            title: '02 · Editing',
            subtitle: 'Drag · select · marquee · delete',
            onTap: () => pushDemoPage(context, const EditingPage()),
          ),
          DemoListItem(
            key: const ValueKey<String>('route-edges'),
            icon: DemoIcons.edges,
            title: '03 · Edges',
            subtitle: 'Animated bezier · branches · dangling badge',
            onTap: () => pushDemoPage(context, const EdgesPage()),
          ),
          DemoListItem(
            key: const ValueKey<String>('route-connect'),
            icon: DemoIcons.connect,
            title: '04 · Connect',
            subtitle: 'Drag-to-connect · validation · dedupe',
            onTap: () => pushDemoPage(context, const ConnectPage()),
          ),
        ],
      ),
    );
  }
}
