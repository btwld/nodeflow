import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_flow/node_flow.dart';
import 'package:node_flow/src/render/minimap.dart' show MinimapPainter;

import 'support/host.dart';

final _minimap = find.byType(Minimap<String, String>);
final _paint = find.descendant(
  of: _minimap,
  matching: find.byType(CustomPaint),
);

MinimapPainter<String, String> _painter(WidgetTester tester) =>
    tester.widget<CustomPaint>(_paint).painter!
        as MinimapPainter<String, String>;

Future<FlowController<String, String>> _pumpCanvas(WidgetTester tester) async {
  final c = FlowController<String, String>();
  addTearDown(c.dispose);
  void addNode(String id, double x, FlowPort port) {
    c.addNode(
      FlowNode<String>(
        id: id,
        type: 'test',
        data: id,
        position: GraphPosition(Offset(x, 100)),
        size: const Size(120, 60),
        ports: [port],
      ),
    );
  }

  addNode(
    'a',
    100,
    const FlowPort(id: 'out', side: PortSide.right, kind: PortKind.output),
  );
  addNode(
    'b',
    400,
    const FlowPort(id: 'in', side: PortSide.left, kind: PortKind.input),
  );
  c.addEdge(
    FlowEdge<String>(
      id: 'e',
      sourceNodeId: 'a',
      sourcePortId: 'out',
      targetNodeId: 'b',
      targetPortId: 'in',
    ),
  );
  await tester.pumpWidget(
    host(
      NodeFlow<String, String>(
        controller: c,
        fitViewOnLoad: false,
        animateEdges: false,
        nodeBuilder: (_, _) => const SizedBox(
          width: 120,
          height: 60,
          child: ColoredBox(color: Color(0xff123456)),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return c;
}

Future<void> _trackpadPan(WidgetTester tester, Offset start) async {
  final trackpad = await tester.createGesture(kind: PointerDeviceKind.trackpad);
  await trackpad.panZoomStart(start);
  await trackpad.panZoomUpdate(start, pan: const Offset(0, -40));
  await tester.pump();
  await trackpad.panZoomUpdate(start, pan: const Offset(0, -80));
  await tester.pump();
  await trackpad.panZoomEnd();
  await tester.pump();
}

void main() {
  for (final (target, point, mode) in [
    ('node', const Offset(160, 130), FlowInteractionMode.draggingNode),
    ('port', const Offset(223, 130), FlowInteractionMode.draggingConnection),
  ]) {
    testWidgets('trackpad scroll over a $target zooms the canvas', (
      tester,
    ) async {
      final c = await _pumpCanvas(tester);
      final modes = <FlowInteractionMode>[];
      c.mode.addListener(() => modes.add(c.mode.value));
      await _trackpadPan(tester, point);

      expect(c.viewport.value.zoom, greaterThan(1));
      expect(
        c.viewport.value.toGraph(ScreenPosition(point)).offset,
        offsetMoreOrLessEquals(point),
      );
      expect(modes, isNot(contains(mode)));
      expect(c.getNode('a')!.position.value.offset, const Offset(100, 100));
      expect(c.pendingConnection.value, isNull);
    });

    testWidgets('mouse drags the $target through a trackpad pan', (
      tester,
    ) async {
      final c = await _pumpCanvas(tester);
      final mouse = await tester.startGesture(
        point,
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveBy(const Offset(40, 0));
      await tester.pump();
      expect(c.mode.value, mode);

      // The node moved with the mouse. The port stays at its original anchor.
      await _trackpadPan(
        tester,
        mode == FlowInteractionMode.draggingNode
            ? point + const Offset(40, 0)
            : point,
      );
      expect(c.mode.value, mode);
      expect(c.viewport.value, const FlowViewport());
      await mouse.moveBy(const Offset(20, 0));
      await tester.pump();
      if (mode == FlowInteractionMode.draggingNode) {
        expect(c.getNode('a')!.position.value.dx, 160);
      } else {
        expect(c.pendingConnection.value!.point.dx, point.dx + 60);
      }
      await mouse.up();
      expect(c.mode.value, FlowInteractionMode.idle);
    });
  }

  testWidgets('minimap click pans without clearing node selection', (
    tester,
  ) async {
    final c = await _pumpCanvas(tester);
    c.select(['a']);
    await tester.tapAt(tester.getCenter(_minimap) + const Offset(50, 0));
    await tester.pump();

    expect(c.viewport.value.x, lessThan(0));
    expect(c.selection.value, {'a'});
  });

  testWidgets('short minimap mouse drag preserves edge selection', (
    tester,
  ) async {
    final c = await _pumpCanvas(tester);
    c.selectEdge('e');
    final drag = await tester.startGesture(
      tester.getCenter(_minimap),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveBy(const Offset(10, 0));
    await tester.pump();
    await drag.up();

    expect(c.viewport.value.x, lessThan(0));
    expect(c.getEdge('e')!.selected.value, isTrue);
  });

  testWidgets('the outboard half of a port owns clicks over its edge', (
    tester,
  ) async {
    final c = await _pumpCanvas(tester);
    c.select(['b']);
    // The output is centered on the right edge of node a at (220, 130).
    await tester.tapAt(const Offset(223, 130));
    await tester.pump();

    expect(c.selection.value, {'b'});
    expect(c.getEdge('e')!.selected.value, isFalse);
  });

  testWidgets('non-primary clicks on background and edges preserve selection', (
    tester,
  ) async {
    final c = await _pumpCanvas(tester);
    c.select(['a']);
    await tester.tapAt(
      const Offset(50, 50),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    expect(c.selection.value, {'a'});
    await tester.tapAt(
      const Offset(300, 130),
      kind: PointerDeviceKind.mouse,
      buttons: kMiddleMouseButton,
    );
    expect(c.selection.value, {'a'});
    expect(c.getEdge('e')!.selected.value, isFalse);
  });

  testWidgets('Shift only starts a marquee on primary canvas down', (
    tester,
  ) async {
    final c = await _pumpCanvas(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    addTearDown(() => tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft));
    await tester.pump();
    for (final (point, buttons) in [
      (const Offset(223, 130), kPrimaryButton),
      (const Offset(50, 50), kSecondaryButton),
      (tester.getCenter(_minimap), kPrimaryButton),
    ]) {
      final gesture = await tester.startGesture(
        point,
        kind: PointerDeviceKind.mouse,
        buttons: buttons,
      );
      final mode = c.mode.value;
      await gesture.up();
      await tester.pump();
      expect(mode, FlowInteractionMode.idle, reason: 'down at $point');
    }
  });

  testWidgets('pinching with a stationary first finger preserves selection', (
    tester,
  ) async {
    final c = await _pumpCanvas(tester);
    c.select(['a']);
    final still = await tester.startGesture(const Offset(200, 300));
    final moving = await tester.startGesture(const Offset(400, 300));
    await moving.moveBy(const Offset(80, 0));
    await tester.pump();
    await moving.moveBy(const Offset(80, 0));
    await tester.pump();
    await moving.up();
    await still.up();

    expect(c.viewport.value.zoom, greaterThan(1));
    expect(c.selection.value, {'a'});
  });

  testWidgets('a canvas tap is ignored while a node or minimap is held', (
    tester,
  ) async {
    final c = await _pumpCanvas(tester);
    c.selectEdge('e');
    const empty = Offset(50, 50);
    for (final point in [const Offset(160, 130), tester.getCenter(_minimap)]) {
      final held = await tester.startGesture(point);
      await tester.tapAt(empty);
      await held.cancel();
      expect(c.getEdge('e')!.selected.value, isTrue, reason: 'held at $point');
    }

    // Cancelling the held pointer must allow the next single tap.
    await tester.tapAt(empty);
    expect(c.getEdge('e')!.selected.value, isFalse);
  });

  testWidgets('a second pointer on the minimap cannot move or end a marquee', (
    tester,
  ) async {
    final c = await _pumpCanvas(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    addTearDown(() => tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft));
    await tester.pump();
    final canvas = await tester.startGesture(const Offset(50, 50));
    await canvas.moveTo(const Offset(160, 150));
    await tester.pump();
    final rect = c.marqueeRect.value;
    expect(rect, isNotNull);

    final map = await tester.startGesture(tester.getCenter(_minimap));
    await map.moveBy(const Offset(40, 0));
    await tester.pump();
    await map.up();
    expect(c.marqueeRect.value, rect);
    await canvas.up();
    expect(c.marqueeRect.value, isNull);
  });

  testWidgets('cancelling a held minimap press restores live projection', (
    tester,
  ) async {
    final c = await _pumpCanvas(tester);
    final initial = _painter(tester).projection;
    final press = await tester.startGesture(
      tester.getCenter(_minimap) + const Offset(60, 0),
    );
    await tester.pump(const Duration(milliseconds: 150));
    expect(c.viewport.value.x, lessThan(0));
    expect(_painter(tester).projection, initial);

    await press.cancel();
    await tester.pump();
    expect(_painter(tester).projection, isNot(initial));
  });

  testWidgets('a new controller drops the previous minimap projection', (
    tester,
  ) async {
    await _pumpCanvas(tester);
    final initial = _painter(tester).projection;
    final press = await tester.startGesture(tester.getCenter(_minimap));
    final replacement = await _pumpCanvas(tester);
    replacement.setViewport(const FlowViewport(x: -1600));
    await tester.pump();
    expect(_painter(tester).projection, isNot(initial));
    await press.cancel();
  });

  testWidgets('minimap drag uses one projection across viewport rebuilds', (
    tester,
  ) async {
    final c = await _pumpCanvas(tester);
    final initial = _painter(tester).projection;
    final origin = tester.getTopLeft(_paint);
    final drag = await tester.startGesture(
      origin + const Offset(140, 70),
      kind: PointerDeviceKind.mouse,
    );
    // Let tap-down recenter the viewport before the pan wins.
    await tester.pump(const Duration(milliseconds: 150));
    for (final x in [160.0, 165.0, 170.0, 165.0]) {
      final local = Offset(x, 70);
      await drag.moveTo(origin + local);
      await tester.pump();
      final visible = c.viewport.value.getVisibleArea(c.lastKnownScreenSize!);
      expect(
        visible.rect.center,
        offsetMoreOrLessEquals(initial.mapToGraph(local)),
      );
      expect(_painter(tester).projection, initial);
      expect(_painter(tester).visibleArea, visible);
    }
    await drag.up();
    await tester.pump();
    expect(_painter(tester).projection, isNot(initial));
  });
}
