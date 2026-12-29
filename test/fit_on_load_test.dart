import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_flow/node_flow.dart';

import 'support/host.dart';

FlowNode<String> _node(String id, {double x = 0, String? data}) => FlowNode(
  id: id,
  data: data ?? id,
  type: 'card',
  position: GraphPosition.fromXY(x, 0),
  size: const Size(10, 10),
);

FlowController<String, void> _controller() {
  final c = FlowController<String, void>();
  addTearDown(c.dispose);
  return c;
}

Widget _canvas(
  FlowController<String, void> c, {
  bool fit = true,
  Widget? child,
}) => host(
  NodeFlow(
    controller: c,
    fitViewOnLoad: fit,
    minimap: false,
    animateEdges: false,
    nodeBuilder: (_, node) =>
        child ?? SizedBox(width: node.data == 'wide' ? 800 : 200, height: 100),
  ),
);

void main() {
  testWidgets('returning to a controller restores its pan and zoom', (
    tester,
  ) async {
    final a = _controller()..addNode(_node('a'));
    final b = _controller()..addNode(_node('wide'));
    await tester.pumpWidget(_canvas(a));
    await tester.pumpAndSettle();
    expect(a.viewport.value, const FlowViewport(x: 300, y: 250));
    const moved = FlowViewport(x: 42, y: -16, zoom: 2);
    a.setViewport(moved);
    await tester.pump();

    await tester.pumpWidget(_canvas(b));
    await tester.pumpAndSettle();
    expect(b.viewport.value.zoom, closeTo(.6, 1e-9));
    await tester.pumpWidget(_canvas(a));
    await tester.pumpAndSettle();
    expect(a.viewport.value, moved);
  });

  testWidgets('panning an empty canvas cancels the delayed fit', (
    tester,
  ) async {
    final c = _controller();
    await tester.pumpWidget(_canvas(c));
    await tester.dragFrom(const Offset(300, 300), const Offset(100, 0));
    await tester.pumpAndSettle();
    final moved = c.viewport.value;
    expect(moved.x, greaterThan(0));
    c.addNode(_node('wide'));
    await tester.pumpAndSettle();
    expect(c.viewport.value, moved);
  });

  testWidgets('restoring a camera after sync takes precedence over fitting', (
    tester,
  ) async {
    final c = _controller();
    await tester.pumpWidget(_canvas(c));
    const saved = FlowViewport(x: -50, y: 75, zoom: 1.75);
    c
      ..sync(nodes: [_node('wide')], edges: [])
      ..setViewport(saved);
    await tester.pumpAndSettle();
    expect(c.viewport.value, saved);
  });

  testWidgets('zooming while a placeholder is empty cancels the pending fit', (
    tester,
  ) async {
    final c = _controller()..addNode(_node('a'));
    final width = ValueNotifier<double>(0);
    addTearDown(width.dispose);
    await tester.pumpWidget(
      _canvas(
        c,
        child: ValueListenableBuilder(
          valueListenable: width,
          builder: (_, w, _) => SizedBox(width: w, height: 100),
        ),
      ),
    );
    await tester.pumpAndSettle();
    c.zoomTo(2);
    final zoomed = c.viewport.value;
    width.value = 1000;
    await tester.pumpAndSettle();
    expect(c.viewport.value, zoomed);
  });

  testWidgets(
    'fits all late nodes after their first size reports, exactly once',
    (tester) async {
      final c = _controller();
      final cameras = <FlowViewport>[];
      c.viewport.addListener(() => cameras.add(c.viewport.value));
      await tester.pumpWidget(_canvas(c));
      await tester.pumpAndSettle();
      expect(cameras, isEmpty);

      c.sync(nodes: [_node('a'), _node('wide', x: 200)], edges: []);
      await tester.pump();
      // 1000 logical units wide in the middle 60% of an 800x600 canvas.
      expect(cameras, [const FlowViewport(x: 160, y: 276, zoom: .48)]);
      const manual = FlowViewport(x: 50, y: 60, zoom: 2);
      c.setViewport(manual);
      c.sync(nodes: [_node('wide'), _node('extra', x: 4000)], edges: []);
      await tester.pumpAndSettle();
      c.sync(nodes: [], edges: []);
      await tester.pump();
      c.addNode(_node('new'));
      await tester.pumpAndSettle();
      expect(cameras, hasLength(2));
      expect(c.viewport.value, manual);
    },
  );

  testWidgets('an empty placeholder can grow without a structure change', (
    tester,
  ) async {
    final c = _controller()..addNode(_node('a'));
    final width = ValueNotifier<double>(0);
    addTearDown(width.dispose);
    await tester.pumpWidget(
      _canvas(
        c,
        child: ValueListenableBuilder(
          valueListenable: width,
          builder: (_, w, _) => SizedBox(width: w, height: 100),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(c.viewport.value, const FlowViewport());
    width.value = 1000;
    await tester.pumpAndSettle();
    expect(c.viewport.value.zoom, closeTo(.48, 1e-9));
    width.value = 200;
    await tester.pumpAndSettle();
    expect(c.viewport.value.zoom, closeTo(.48, 1e-9));
  });

  testWidgets(
    'skips obsolete size reports when a snapshot changes after layout',
    (tester) async {
      final c = _controller()..addNode(_node('a'));
      tester.binding.addPostFrameCallback((_) {
        c.sync(
          nodes: [_node('a', data: 'wide')],
          edges: [],
        );
      });
      await tester.pumpWidget(_canvas(c));
      expect(c.viewport.value, const FlowViewport());
      await tester.pumpAndSettle();
      expect(c.viewport.value.zoom, closeTo(.6, 1e-9));
    },
  );

  testWidgets(
    'disabled fit leaves late data alone, a new controller gets its own fit',
    (tester) async {
      final a = _controller();
      await tester.pumpWidget(_canvas(a, fit: false));
      a.addNode(_node('wide'));
      await tester.pumpAndSettle();
      expect(a.viewport.value, const FlowViewport());

      final b = _controller()..addNode(_node('wide'));
      await tester.pumpWidget(_canvas(b));
      await tester.pumpAndSettle();
      expect(b.viewport.value.zoom, closeTo(.6, 1e-9));
      final c = _controller()..addNode(_node('a'));
      await tester.pumpWidget(_canvas(c));
      await tester.pumpAndSettle();
      expect(c.viewport.value, const FlowViewport(x: 300, y: 250));
    },
  );
}
