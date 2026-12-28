import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_flow/node_flow.dart';

import 'support/host.dart';

FlowNode<void> _node(String id, double x) => FlowNode<void>(
  id: id,
  type: 'test',
  data: null,
  position: GraphPosition.fromXY(x, 100),
  size: const Size(120, 60),
);

FlowController<void, void> _controller() {
  final controller = FlowController<void, void>()
    ..addNode(_node('a', 100))
    ..addNode(_node('b', 400))
    ..onMoveCommitted = (_) => fail('Cancelled drag committed a move');
  addTearDown(controller.dispose);
  return controller;
}

void _expectIdle(FlowController<void, void> controller) {
  expect(controller.mode.value, FlowInteractionMode.idle);
  expect(controller.draggingNodeIds.value, isEmpty);
  expect(controller.activeGuides.value, isEmpty);
  controller.commitMove(); // No cancelled moves should still be pending.
}

Widget _canvas(FlowController<void, void> controller) => NodeFlow<void, void>(
  controller: controller,
  fitViewOnLoad: false,
  animateEdges: false,
  minimap: false,
  nodeBuilder: (_, _) => const SizedBox(
    width: 120,
    height: 60,
    child: ColoredBox(color: Color(0xff123456)),
  ),
);

Future<TestGesture> _drag(
  WidgetTester tester,
  FlowController<void, void> c,
) async {
  final drag = await tester.startGesture(
    const Offset(160, 130),
    kind: PointerDeviceKind.mouse,
  );
  await drag.moveBy(const Offset(40, 0));
  await drag.moveBy(const Offset(33, 0));
  await tester.pump();
  expect(c.mode.value, FlowInteractionMode.draggingNode);
  expect(c.getNode('a')!.position.value.dx, greaterThan(100));
  expect(c.activeGuides.value, isNotEmpty);
  return drag;
}

void main() {
  test('removing one dragged node rolls back the surviving selection', () {
    final c = _controller()..selectAll();
    final b = c.getNode('b')!;
    final start = b.position.value;
    c.beginNodeDrag('a');
    c.moveNodeBy('a', GraphOffset.fromXY(33, 17));
    expect(b.position.value, isNot(start));

    c.removeNode('a');

    _expectIdle(c);
    expect(b.position.value, start);
    expect(c.selection.value, {'b'});
  });

  test('cancelNodeDrag restores even a node locked partway through a drag', () {
    final c = _controller()..selectAll();
    final b = c.getNode('b')!;
    final start = b.position.value;
    c.beginNodeDrag('a');
    c.moveNodeBy('a', GraphOffset.fromXY(33, 17));
    b.locked = true;
    c.moveNodeBy('a', GraphOffset.fromXY(10, 0));

    c.cancelNodeDrag();

    _expectIdle(c);
    expect(b.position.value, start);
    expect(b.locked, isTrue);
  });

  testWidgets('deleting mid-drag immediately restores pan and wheel zoom', (
    tester,
  ) async {
    final c = _controller();
    await tester.pumpWidget(host(_canvas(c)));
    final drag = await _drag(tester, c);

    c.deleteSelection();
    _expectIdle(c);
    await tester.pump();
    await drag.up();

    const empty = Offset(50, 300);
    await tester.dragFrom(
      empty,
      const Offset(100, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(c.viewport.value.x, greaterThan(0));

    final mouse = TestPointer(10, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(mouse.hover(empty));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, -100)));
    await tester.pump();
    expect(c.viewport.value.zoom, greaterThan(1));
  });

  testWidgets('cancelNodeDrag ignores subsequent moves and release', (
    tester,
  ) async {
    final c = _controller();
    final a = c.getNode('a')!;
    final start = a.position.value;
    await tester.pumpWidget(host(_canvas(c)));
    final drag = await _drag(tester, c);

    c.cancelNodeDrag();
    await drag.moveBy(const Offset(30, 10));
    await drag.up();
    await tester.pump();

    expect(a.position.value, start);
    _expectIdle(c);
  });

  testWidgets('PointerCancelEvent rolls back an accepted drag', (tester) async {
    final c = _controller();
    final a = c.getNode('a')!;
    final start = a.position.value;
    await tester.pumpWidget(host(_canvas(c)));
    final drag = await _drag(tester, c);

    await drag.cancel();
    await tester.pump();

    expect(a.position.value, start);
    _expectIdle(c);
  });

  testWidgets('unmount defers rollback until listeners can rebuild', (
    tester,
  ) async {
    final c = _controller();
    final a = c.getNode('a')!;
    final start = a.position.value;
    Widget page({required bool showCanvas}) => host(
      ValueListenableBuilder(
        valueListenable: c.mode,
        builder: (_, mode, child) => Stack(children: [?child, Text(mode.name)]),
        child: showCanvas ? _canvas(c) : null,
      ),
    );
    await tester.pumpWidget(page(showCanvas: true));
    final drag = await _drag(tester, c);

    await tester.pumpWidget(page(showCanvas: false));
    await tester.pump();
    await drag.up();

    expect(tester.takeException(), isNull);
    expect(find.text('idle'), findsOneWidget);
    expect(a.position.value, start);
    _expectIdle(c);
  });

  testWidgets('deferred rollback leaves a newer drag of the same node alone', (
    tester,
  ) async {
    final c = _controller();
    await tester.pumpWidget(host(_canvas(c)));
    final drag = await _drag(tester, c);

    // Run before the callback queued by dispose in this frame.
    tester.binding.addPostFrameCallback((_) {
      c.cancelNodeDrag();
      c.beginNodeDrag('a');
    });
    await tester.pumpWidget(const SizedBox.shrink());
    await drag.up();

    expect(c.mode.value, FlowInteractionMode.draggingNode);
    expect(c.draggingNodeIds.value, {'a'});
  });

  testWidgets('deferred rollback tolerates disposal of the controller', (
    tester,
  ) async {
    final c = FlowController<void, void>()
      ..addNode(_node('a', 100))
      ..addNode(_node('b', 400));
    await tester.pumpWidget(host(_canvas(c)));
    final drag = await _drag(tester, c);

    tester.binding.addPostFrameCallback((_) => c.dispose());
    await tester.pumpWidget(const SizedBox.shrink());
    await drag.up();

    expect(tester.takeException(), isNull);
  });
}
