import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_flow/node_flow.dart';

import 'support/host.dart';

const _point = Offset(150, 130);

Future<FlowController<String, void>> _pumpCanvas(
  WidgetTester tester, {
  ValueChanged<FlowNode<String>>? onTap,
  ValueChanged<FlowNode<String>>? onDoubleTap,
  double x = 103,
}) async {
  final c = FlowController<String, void>();
  addTearDown(c.dispose);
  for (final (id, left) in [('a', x), ('b', 400.0)]) {
    c.addNode(
      FlowNode<String>(
        id: id,
        type: 'test',
        data: id,
        position: GraphPosition.fromXY(left, 100),
        size: const Size(120, 60),
      ),
    );
  }
  c.addEdge(
    FlowEdge<void>(
      id: 'edge',
      sourceNodeId: 'a',
      sourcePortId: 'out',
      targetNodeId: 'b',
      targetPortId: 'in',
    ),
  );
  await tester.pumpWidget(
    host(
      NodeFlow<String, void>(
        controller: c,
        fitViewOnLoad: false,
        animateEdges: false,
        minimap: false,
        snapGuides: false,
        onNodeTap: onTap,
        onNodeDoubleTap: onDoubleTap,
        nodeBuilder: (_, _) => const SizedBox(
          width: 120,
          height: 60,
          child: ColoredBox(color: Color(0xff123456)),
        ),
      ),
    ),
  );
  await tester.pump();
  return c;
}

Future<TestGesture> _mouseDown(WidgetTester tester) =>
    tester.startGesture(_point, kind: PointerDeviceKind.mouse);

void main() {
  testWidgets(
    'mouse jitter clicks without dragging or snapping an off-grid node',
    (tester) async {
      final taps = <String>[];
      final c = await _pumpCanvas(tester, onTap: (node) => taps.add(node.id));
      c.selectEdge('edge');
      final modes = <FlowInteractionMode>[];
      c.mode.addListener(() => modes.add(c.mode.value));
      var commits = 0;
      c.onMoveCommitted = (_) => commits++;
      final mouse = await _mouseDown(tester);
      await mouse.moveBy(const Offset(3, 0));
      await tester.pump();
      await mouse.moveBy(const Offset(-2, 0));
      await mouse.up();
      await tester.pump();

      expect(taps, ['a']);
      expect(modes, isEmpty);
      expect(c.selection.value, {'a'});
      expect(c.getEdge('edge')!.selected.value, isFalse);
      expect(c.getNode('a')!.position.value.dx, 103);
      expect(c.viewport.value, const FlowViewport());
      expect(commits, 0);
    },
  );

  testWidgets('jitter preserves Shift at down and additive edge selection', (
    tester,
  ) async {
    var taps = 0;
    final c = await _pumpCanvas(
      tester,
      onTap: (_) => taps++,
      onDoubleTap: (_) {},
    );
    c.select(['b']);
    c.selectEdge('edge');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final mouse = await _mouseDown(tester);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump(kPressTimeout);
    await mouse.moveBy(const Offset(3, 0));
    await mouse.up();

    expect(c.selection.value, {'a', 'b'});
    expect(c.getEdge('edge')!.selected.value, isTrue);
    expect(taps, 0);
    await tester.pump(kDoubleTapTimeout);
    expect(taps, 1);
    expect(c.selection.value, {'a', 'b'});
  });

  testWidgets(
    'first tap selects immediately and double tap selects only once',
    (tester) async {
      var doubles = 0;
      final c = await _pumpCanvas(tester, onDoubleTap: (_) => doubles++);
      c.selectEdge('edge');
      var changes = 0;
      c.selection.addListener(() => changes++);
      await tester.tapAt(_point);
      expect(c.selection.value, {'a'});
      expect(c.getEdge('edge')!.selected.value, isFalse);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(_point);
      await tester.pump(kDoubleTapTimeout);
      expect(changes, 1);
      expect(doubles, 1);
    },
  );

  testWidgets('crossing mouse slop moves the selection and commits once', (
    tester,
  ) async {
    final c = await _pumpCanvas(tester, onTap: (_) => fail('Drag tapped'));
    c.selectAll();
    c.selectEdge('edge');
    final commits = <Map<String, GraphPosition>>[];
    c.onMoveCommitted = commits.add;
    final mouse = await _mouseDown(tester);
    await mouse.moveBy(const Offset(3, 0));
    expect(c.mode.value, FlowInteractionMode.idle);
    await mouse.moveBy(const Offset(2, 0));
    expect(c.mode.value, FlowInteractionMode.draggingNode);
    expect(c.draggingNodeIds.value, {'a', 'b'});
    expect(c.getEdge('edge')!.selected.value, isFalse);
    await mouse.moveBy(const Offset(15, 0));
    await mouse.up();

    expect(c.mode.value, FlowInteractionMode.idle);
    expect(commits.single, {
      'a': GraphPosition.fromXY(120, 100),
      'b': GraphPosition.fromXY(420, 100),
    });
  });

  testWidgets('dragging back to an off-grid origin skips snap and commit', (
    tester,
  ) async {
    final c = await _pumpCanvas(tester);
    var commits = 0;
    c.onMoveCommitted = (_) => commits++;
    final mouse = await _mouseDown(tester);
    await mouse.moveBy(const Offset(30, 0));
    await mouse.moveBy(const Offset(10, 0));
    expect(c.getNode('a')!.position.value.dx, greaterThan(103));
    await mouse.moveTo(_point);
    await mouse.up();
    c.commitMove();

    expect(c.getNode('a')!.position.value.dx, 103);
    expect(commits, 0);
    expect(c.mode.value, FlowInteractionMode.idle);
    expect(c.draggingNodeIds.value, isEmpty);
  });

  testWidgets('returning to the origin avoids a nearby alignment snap', (
    tester,
  ) async {
    final c = await _pumpCanvas(tester);
    c.getNode('b')!.position.value = GraphPosition.fromXY(400, 105);
    c.snapGuidesEnabled = true;
    var commits = 0;
    c.onMoveCommitted = (_) => commits++;
    final mouse = await _mouseDown(tester);
    await mouse.moveBy(const Offset(30, 30));
    await mouse.moveTo(_point);
    await mouse.up();

    expect(c.getNode('a')!.position.value, GraphPosition.fromXY(103, 100));
    expect(c.activeGuides.value, isEmpty);
    expect(commits, 0);
  });

  testWidgets('snapping back to the same grid point does not commit', (
    tester,
  ) async {
    final c = await _pumpCanvas(tester, x: 100);
    var commits = 0;
    c.onMoveCommitted = (_) => commits++;
    final mouse = await _mouseDown(tester);
    await mouse.moveBy(const Offset(5, 0));
    await mouse.moveBy(const Offset(2, 0));
    await mouse.up();

    expect(c.getNode('a')!.position.value.dx, 100);
    expect(commits, 0);
  });

  testWidgets('cancelling mouse jitter does not tap or drag', (tester) async {
    final c = await _pumpCanvas(tester, onTap: (_) => fail('Cancel tapped'));
    c.select(['b']);
    final mouse = await _mouseDown(tester);
    await mouse.moveBy(const Offset(3, 0));
    await mouse.cancel();
    expect(c.selection.value, {'b'});
    expect(c.mode.value, FlowInteractionMode.idle);
  });

  testWidgets('touch movement inside touch slop is still a tap', (
    tester,
  ) async {
    var taps = 0;
    final c = await _pumpCanvas(tester, onTap: (_) => taps++);
    final finger = await tester.startGesture(_point);
    await finger.moveBy(const Offset(12, 0));
    await finger.up();
    expect(taps, 1);
    expect(c.getNode('a')!.position.value.dx, 103);
    expect(c.mode.value, FlowInteractionMode.idle);
  });
}
