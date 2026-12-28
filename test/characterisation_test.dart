import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_flow/node_flow.dart';

import 'support/host.dart';

const _out = FlowPort(id: 'out', side: PortSide.right, kind: PortKind.output);
const _in = FlowPort(id: 'in', side: PortSide.left, kind: PortKind.input);

const _magenta = Color(0xFFFF00FF);
const _green = Color(0xFF00FF00);
const _yellow = Color(0xFFFFFF00);
const _red = Color(0xFFFF0000);
const _blue = Color(0xFF0000FF);
const _cyan = Color(0xFF00FFFF);

// Give each painted feature a distinct colour against a dark canvas.
const _theme = FlowTheme(
  background: Color(0xFF000000),
  gridDot: Color(0x00000000),
  edge: _magenta,
  edgeSelected: _magenta,
  connectionPreview: _green,
  selectionStroke: _yellow,
  selectionFill: Color(0x00000000),
  nodeHandleFill: Color(0xFF000000),
  nodeHandleBorder: Color(0xFF000000),
  minimapBackground: Color(0xFF000000),
  minimapBorder: Color(0xFF000000),
  minimapNode: _red,
  minimapViewport: _blue,
  snapGuide: _cyan,
);

FlowNode<String> _node(
  String id,
  double x,
  double y, {
  List<FlowPort> ports = const <FlowPort>[],
}) => FlowNode<String>(
  id: id,
  type: 'test',
  data: id,
  position: GraphPosition(Offset(x, y)),
  size: const Size(120, 60),
  ports: ports,
);

const _boundaryKey = ValueKey<String>('canvas-boundary');

FlowController<String, String> _controller() {
  final controller = FlowController<String, String>();
  addTearDown(controller.dispose);
  return controller;
}

/// Fills the 800x600 test surface so graph and screen coordinates coincide.
Future<void> _pumpCanvas(
  WidgetTester tester,
  FlowController<String, String> controller, {
  bool minimap = false,
  bool snapGuides = true,
  bool Function(FlowConnectionRequest)? onConnect,
  void Function(FlowPortAnchor?)? onPortHover,
}) async {
  await tester.pumpWidget(
    host(
      RepaintBoundary(
        key: _boundaryKey,
        child: NodeFlow<String, String>(
          controller: controller,
          theme: _theme,
          fitViewOnLoad: false,
          animateEdges: false,
          minimap: minimap,
          snapGuides: snapGuides,
          onConnect: onConnect,
          onPortHover: onPortHover,
          nodeBuilder: (context, n) => SizedBox(
            key: ValueKey<String>('card-${n.id}'),
            width: 120,
            height: 60,
            child: const ColoredBox(color: Color(0xFF202020)),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

/// The boundary captures one pixel per logical pixel at the default ratio.
Future<int> _countPixels(
  WidgetTester tester,
  Color color, {
  Rect? within,
}) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_boundaryKey),
  );
  final bounds = Offset.zero & boundary.size;
  final area = within?.intersect(bounds) ?? bounds;

  // Allow partial coverage of a lit channel on antialiased one-pixel strokes.
  bool matches(double target, int actual) =>
      target > 0.5 ? actual >= 70 : actual <= 60;

  final count = await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final pixels = data!;
      var hits = 0;
      for (var y = area.top.floor(); y < area.bottom.ceil(); y++) {
        for (var x = area.left.floor(); x < area.right.ceil(); x++) {
          final i = (y * image.width + x) * 4;
          if (matches(color.r, pixels.getUint8(i)) &&
              matches(color.g, pixels.getUint8(i + 1)) &&
              matches(color.b, pixels.getUint8(i + 2))) {
            hits++;
          }
        }
      }
      return hits;
    } finally {
      image.dispose();
    }
  });
  return count!;
}

void main() {
  testWidgets('mouse drag on empty canvas pans the viewport', (tester) async {
    final c = _controller();
    c.addNode(_node('a', 500, 400));
    await _pumpCanvas(tester, c);

    final gesture = await tester.startGesture(
      const Offset(100, 100),
      kind: ui.PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(10, 5));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();

    expect(c.viewport.value.x, closeTo(100, 15));
    expect(c.viewport.value.y, closeTo(50, 15));
    expect(c.viewport.value.zoom, 1.0);
  });

  testWidgets('wheel zoom stops at maxZoom for both viewport and nodes', (
    tester,
  ) async {
    final c = _controller();
    c.addNode(_node('a', 500, 400));
    await _pumpCanvas(tester, c);

    final pointer = TestPointer(1, ui.PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(const Offset(300, 300)));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -200)));
    await tester.pump();
    expect(c.viewport.value.zoom, greaterThan(1.0));

    for (var i = 0; i < 200; i++) {
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -400)));
    }
    await tester.pump();
    expect(c.viewport.value.zoom, closeTo(c.maxZoom, 1e-6));
    // Compare the rendered width with the node's untransformed layout width.
    final card = find.byKey(const ValueKey('card-a'));
    final scale = tester.getRect(card).width / tester.getSize(card).width;
    expect(scale, closeTo(c.maxZoom, 1e-3));
  });

  testWidgets('Shift-drag across frames selects without panning', (
    tester,
  ) async {
    final c = _controller();
    c.addNode(_node('a', 300, 300));
    await _pumpCanvas(tester, c);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    final gesture = await tester.startGesture(
      const Offset(100, 100),
      kind: ui.PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(40, 40));
      await tester.pump();
    }
    expect(c.mode.value, FlowInteractionMode.marquee);
    await gesture.up();
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();

    expect(c.viewport.value, const FlowViewport());
    expect(c.selection.value, <String>{'a'});
    expect(c.mode.value, FlowInteractionMode.idle);
    expect(c.marqueeRect.value, isNull);
  });

  testWidgets('Shift-drag within one frame selects without panning', (
    tester,
  ) async {
    final c = _controller();
    c.addNode(_node('a', 300, 300));
    await _pumpCanvas(tester, c);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    final gesture = await tester.startGesture(
      const Offset(100, 100),
      kind: ui.PointerDeviceKind.mouse,
    );
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(40, 40));
    }
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();

    expect(c.viewport.value, const FlowViewport());
    expect(c.selection.value, <String>{'a'});
  });

  testWidgets('holding Shift suppresses wheel zoom', (tester) async {
    final c = _controller();
    c.addNode(_node('a', 300, 300));
    await _pumpCanvas(tester, c);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    final pointer = TestPointer(1, ui.PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(const Offset(300, 300)));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -200)));
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(c.viewport.value, const FlowViewport());
  });

  testWidgets('dropping on the source node input skips onConnect', (
    tester,
  ) async {
    final c = _controller();
    c.addNode(_node('a', 100, 100, ports: const <FlowPort>[_in, _out]));
    c.addNode(_node('b', 500, 400, ports: const <FlowPort>[_in]));
    final requests = <FlowConnectionRequest>[];
    await _pumpCanvas(
      tester,
      c,
      onConnect: (r) {
        requests.add(r);
        return true;
      },
    );

    // The output and input anchors are at (220, 130) and (100, 130).
    final gesture = await tester.startGesture(
      const Offset(220, 130),
      kind: ui.PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(const Offset(240, 160));
    await tester.pump();
    expect(c.mode.value, FlowInteractionMode.draggingConnection);
    await gesture.moveTo(const Offset(100, 131));
    await tester.pump();
    expect(c.pendingConnection.value!.hasTarget, isFalse);
    await gesture.up();
    await tester.pump();

    expect(requests, isEmpty);
    expect(c.mode.value, FlowInteractionMode.idle);
  });

  for (final enabled in <bool>[true, false]) {
    testWidgets('node drag respects snapGuides set to $enabled', (
      tester,
    ) async {
      final c = _controller();
      c.addNode(_node('anchor', 0, 0));
      c.addNode(_node('a', 40, 300));
      await _pumpCanvas(tester, c, snapGuides: enabled);

      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('card-a'))),
        kind: ui.PointerDeviceKind.mouse,
      );
      await tester.pump();
      // Approach the anchor at x=0 in one-pixel steps to enter snap range.
      var sawGuide = false;
      for (var i = 0; i < 39; i++) {
        await gesture.moveBy(const Offset(-1, 0));
        await tester.pump();
        sawGuide = sawGuide || c.activeGuides.value.isNotEmpty;
      }
      final x = c.getNode('a')!.position.value.dx;
      await gesture.up();
      await tester.pump();

      if (enabled) {
        expect(sawGuide, isTrue, reason: 'guide should be published');
        expect(x, 0, reason: 'node should be soft-snapped onto x=0');
      } else {
        expect(sawGuide, isFalse);
        expect(x, isNot(0));
        expect(x, closeTo(3, 2.1));
      }
    });
  }

  for (final key in <LogicalKeyboardKey>[
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.metaLeft,
  ]) {
    testWidgets('${key.debugName}-click adds to the selection', (tester) async {
      final c = _controller();
      c.addNode(_node('a', 40, 40));
      c.addNode(_node('b', 300, 40));
      await _pumpCanvas(tester, c);

      await tester.tap(find.byKey(const ValueKey('card-a')));
      await tester.pump();
      await tester.sendKeyDownEvent(key);
      await tester.tap(find.byKey(const ValueKey('card-b')));
      await tester.pump();
      await tester.sendKeyUpEvent(key);

      expect(c.selection.value, <String>{'a', 'b'});
    });
  }

  testWidgets('connection drag highlights the nearby target port', (
    tester,
  ) async {
    final c = _controller();
    c.addNode(_node('a', 100, 100, ports: const <FlowPort>[_out]));
    c.addNode(_node('b', 400, 100, ports: const <FlowPort>[_in]));
    await _pumpCanvas(tester, c, onConnect: (_) => true);

    // The 12px input handle at (400, 130) gets a yellow accent ring.
    const portArea = Rect.fromLTRB(393, 123, 407, 137);
    expect(await _countPixels(tester, _yellow, within: portArea), 0);

    final gesture = await tester.startGesture(
      const Offset(220, 130),
      kind: ui.PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(const Offset(300, 200));
    await tester.pump();
    expect(await _countPixels(tester, _yellow, within: portArea), 0);
    // Stay outside the handle so only the connection drag can highlight it.
    await gesture.moveTo(const Offset(400, 145));
    await tester.pump();
    expect(c.pendingConnection.value!.hasTarget, isTrue);
    expect(
      await _countPixels(tester, _yellow, within: portArea),
      greaterThan(8),
    );
    await gesture.up();
    await tester.pump();
  });

  testWidgets('edges stay visible while a connected node moves', (
    tester,
  ) async {
    final c = _controller();
    c.addNode(_node('a', 100, 100, ports: const <FlowPort>[_out]));
    c.addNode(_node('b', 400, 100, ports: const <FlowPort>[_in]));
    c.addEdge(
      FlowEdge<String>(
        id: 'e',
        sourceNodeId: 'a',
        sourcePortId: 'out',
        targetNodeId: 'b',
        targetPortId: 'in',
      ),
    );
    await _pumpCanvas(tester, c);
    final before = await _countPixels(tester, _magenta);
    expect(before, greaterThan(100));

    final gesture = await tester.startGesture(
      const Offset(160, 130),
      kind: ui.PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveBy(const Offset(5, 5));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 100));
    await tester.pump();
    expect(c.mode.value, FlowInteractionMode.draggingNode);
    final during = await _countPixels(tester, _magenta);
    await gesture.up();
    await tester.pump();
    final after = await _countPixels(tester, _magenta);

    expect(during, greaterThan(100), reason: 'edge vanished during the drag');
    expect(after, greaterThan(100));
  });

  testWidgets('minimap paints nodes and the viewport', (tester) async {
    final c = _controller();
    c.addNode(_node('a', 100, 100));
    c.addNode(_node('b', 400, 300));
    await _pumpCanvas(tester, c, minimap: true);

    // The default 200x140 minimap sits 12px from the bottom-right corner.
    const map = Rect.fromLTRB(588, 448, 788, 588);
    expect(await _countPixels(tester, _red, within: map), greaterThan(20));
    // Viewport indicator (blue stroke) is drawn too.
    expect(await _countPixels(tester, _blue, within: map), greaterThan(20));
  });

  testWidgets('connection preview is visible only during the drag', (
    tester,
  ) async {
    final c = _controller();
    c.addNode(_node('a', 100, 100, ports: const <FlowPort>[_out]));
    await _pumpCanvas(tester, c, onConnect: (_) => true);
    expect(await _countPixels(tester, _green), 0);

    final gesture = await tester.startGesture(
      const Offset(220, 130),
      kind: ui.PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(const Offset(300, 200));
    await tester.pump();
    await gesture.moveTo(const Offset(500, 400));
    await tester.pump();
    expect(await _countPixels(tester, _green), greaterThan(40));
    await gesture.up();
    await tester.pump();
    expect(await _countPixels(tester, _green), 0);
  });

  testWidgets('Shift-drag paints a marquee until release', (tester) async {
    final c = _controller();
    c.addNode(_node('a', 600, 450));
    await _pumpCanvas(tester, c);
    expect(await _countPixels(tester, _yellow), 0);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    final gesture = await tester.startGesture(
      const Offset(100, 100),
      kind: ui.PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(const Offset(300, 250));
    await tester.pump();
    // A 200x150 outline has a perimeter of 700px.
    expect(await _countPixels(tester, _yellow), greaterThan(300));
    await gesture.up();
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(await _countPixels(tester, _yellow), 0);
    expect(c.mode.value, FlowInteractionMode.idle);
  });

  testWidgets('onPortHover reports the port and then null', (tester) async {
    final c = _controller();
    c.addNode(_node('a', 100, 100, ports: const <FlowPort>[_out]));
    final seen = <FlowPortAnchor?>[];
    await _pumpCanvas(tester, c, onPortHover: seen.add);

    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(10, 10));
    addTearDown(mouse.removePointer);
    await tester.pump();
    await mouse.moveTo(const Offset(220, 130));
    await tester.pump();
    await mouse.moveTo(const Offset(10, 10));
    await tester.pump();

    expect(seen.length, 2);
    expect(seen[0]!.nodeId, 'a');
    expect(seen[0]!.port.id, 'out');
    expect(
      seen[0]!.anchorScreenRect.rect,
      const Rect.fromLTWH(214, 124, 12, 12),
    );
    expect(seen[1], isNull);
  });

  testWidgets('releasing a canvas pan preserves node selection', (
    tester,
  ) async {
    final c = _controller();
    c.addNode(_node('a', 300, 300));
    await _pumpCanvas(tester, c);
    await tester.tap(find.byKey(const ValueKey('card-a')));
    await tester.pump();
    expect(c.selection.value, <String>{'a'});

    final gesture = await tester.startGesture(
      const Offset(60, 60),
      kind: ui.PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(10, 10));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();
    expect(c.selection.value, <String>{'a'});
  });

  testWidgets('dragging a node raises it above its siblings', (tester) async {
    final c = _controller();
    c.addNode(_node('a', 100, 100));
    c.addNode(_node('b', 400, 100));
    await _pumpCanvas(tester, c);
    expect(c.nodes.last.id, 'b');

    await tester.drag(
      find.byKey(const ValueKey('card-a')),
      const Offset(30, 30),
      kind: ui.PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(c.nodes.last.id, 'a');
  });

  testWidgets('snap guide follows the viewport and clears on release', (
    tester,
  ) async {
    final c = _controller();
    c.addNode(_node('anchor', 200, 50));
    c.addNode(_node('a', 240, 300));
    await _pumpCanvas(tester, c);
    expect(await _countPixels(tester, _cyan), 0);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('card-a'))),
      kind: ui.PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var i = 0; i < 39; i++) {
      await gesture.moveBy(const Offset(-1, 0));
      await tester.pump();
    }
    expect(c.activeGuides.value, isNotEmpty);
    expect(c.getNode('a')!.position.value.dx, 200);
    // Vertical guide at x=200 spanning both nodes (+16px overhang).
    const strip = Rect.fromLTRB(197, 20, 203, 390);
    final lit = await _countPixels(tester, _cyan, within: strip);
    expect(lit, greaterThan(100));
    expect(
      await _countPixels(tester, _cyan),
      lit,
      reason: 'only the guide is cyan',
    );

    // A programmatic camera move must carry the guide with it.
    c.setViewport(const FlowViewport(x: 100));
    await tester.pump();
    expect(await _countPixels(tester, _cyan, within: strip), 0);
    expect(
      await _countPixels(
        tester,
        _cyan,
        within: strip.shift(const Offset(100, 0)),
      ),
      greaterThan(100),
    );
    c.setViewport(const FlowViewport());
    await tester.pump();

    await gesture.up();
    await tester.pump();
    expect(await _countPixels(tester, _cyan), 0);
  });

  testWidgets('marquee follows a viewport change', (tester) async {
    final c = _controller();
    c.addNode(_node('a', 600, 450));
    await _pumpCanvas(tester, c);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    final gesture = await tester.startGesture(
      const Offset(100, 100),
      kind: ui.PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(const Offset(200, 200));
    await tester.pump();
    const left = Rect.fromLTRB(90, 90, 210, 210);
    final before = await _countPixels(tester, _yellow, within: left);
    expect(before, greaterThan(150));

    c.setViewport(const FlowViewport(x: 300));
    await tester.pump();
    expect(await _countPixels(tester, _yellow, within: left), 0);
    expect(
      await _countPixels(
        tester,
        _yellow,
        within: left.shift(const Offset(300, 0)),
      ),
      before,
    );
    await gesture.up();
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
  });

  testWidgets('swapping controllers repaints the active marquee', (
    tester,
  ) async {
    final a = _controller();
    final b = _controller();
    a.addNode(_node('a', 600, 450));
    b.addNode(_node('b', 600, 450));
    // b carries an in-flight marquee before it is mounted.
    b.beginMarquee(GraphPosition.fromXY(100, 100));
    b.updateMarquee(GraphPosition.fromXY(250, 220));

    await _pumpCanvas(tester, a);
    expect(await _countPixels(tester, _yellow), 0);

    await _pumpCanvas(tester, b);
    expect(await _countPixels(tester, _yellow), greaterThan(300));

    await _pumpCanvas(tester, a);
    expect(await _countPixels(tester, _yellow), 0);
    b.endMarquee();
  });
}
