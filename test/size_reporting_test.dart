import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_flow/node_flow.dart';

import 'support/host.dart';

FlowNode<String> _node({
  GraphPosition position = const GraphPosition(Offset(30, 40)),
}) => FlowNode<String>(
  id: 'a',
  type: 'card',
  data: 'a',
  position: position,
  ports: const [
    FlowPort(id: 'out', side: PortSide.right, kind: PortKind.output),
  ],
);

FlowController<String, String> _controller() {
  final controller = FlowController<String, String>()..addNode(_node());
  addTearDown(controller.dispose);
  return controller;
}

Future<void> _pumpCanvas(
  WidgetTester tester,
  FlowController<String, String> controller,
) async {
  await tester.pumpWidget(
    host(
      NodeFlow<String, String>(
        controller: controller,
        fitViewOnLoad: false,
        minimap: false,
        nodeBuilder: (_, _) => const SizedBox(width: 140, height: 64),
      ),
    ),
  );
  await tester.pumpAndSettle();
  _expectGeometry(tester, controller);
}

void _expectGeometry(WidgetTester tester, FlowController<String, String> c) {
  final node = c.getNode('a')!;
  expect(node.measuredSize.value, const Size(140, 64));
  const rightCenter = Offset(170, 72);
  expect(portAnchor(node, node.ports.single).offset, rightCenter);
  expect(
    tester.getCenter(find.byKey(const ValueKey('port-a-out'))),
    rightCenter,
  );
}

void main() {
  testWidgets('reports size again after reloading the same node id', (
    tester,
  ) async {
    final c = _controller();
    await _pumpCanvas(tester, c);

    c
      ..removeNode('a')
      ..addNode(_node());
    await tester.pumpAndSettle();
    _expectGeometry(tester, c);
  });

  testWidgets(
    'restores measured geometry when undoing a move from a snapshot',
    (tester) async {
      final c = _controller();
      await _pumpCanvas(tester, c);
      // App snapshots store graph positions, without transient layout sizes.
      final savedPosition = c.getNode('a')!.position.value;
      c.moveNodeBy('a', GraphOffset.fromXY(80, 20));
      await tester.pumpAndSettle();
      expect(c.getNode('a')!.position.value.offset, const Offset(110, 60));

      c
        ..removeNode('a')
        ..addNode(_node(position: savedPosition));
      await tester.pumpAndSettle();
      _expectGeometry(tester, c);
    },
  );

  testWidgets('reports size to a new controller with the same node id', (
    tester,
  ) async {
    final first = _controller();
    final second = _controller();
    await _pumpCanvas(tester, first);
    await _pumpCanvas(tester, second);
  });

  testWidgets('measuredSize reflects an intrinsic-height child after layout', (
    tester,
  ) async {
    final c = FlowController<String, String>();
    addTearDown(c.dispose);
    // Seed with a deliberately wrong size; the child should override it.
    c.addNode(
      FlowNode<String>(
        id: 'a',
        type: 'card',
        data: 'a',
        position: const GraphPosition(Offset(0, 0)),
        size: const Size(1, 1),
      ),
    );

    await tester.pumpWidget(
      host(
        SizedBox(
          width: 800,
          height: 600,
          child: NodeFlow<String, String>(
            controller: c,
            fitViewOnLoad: false,
            minimap: false,
            // Fixed width, height determined by intrinsic content.
            nodeBuilder: (context, node) => SizedBox(
              width: 256,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: const <Widget>[
                  SizedBox(height: 40),
                  SizedBox(height: 24),
                  SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Width is fixed at 256; height is the sum of the column children (80).
    expect(c.getNode('a')!.measuredSize.value, const Size(256, 80));
  });
}
