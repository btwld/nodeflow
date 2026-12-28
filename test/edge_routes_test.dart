import 'dart:ui';

import 'package:flutter/widgets.dart' show AlwaysStoppedAnimation;
import 'package:flutter_test/flutter_test.dart';
import 'package:node_flow/node_flow.dart';
import 'package:node_flow/src/render/edges_painter.dart';

void main() {
  test('adjacent rounded turns share the remaining run', () {
    final steps = EdgePathMath.waypointsToSegments(const [
      Offset.zero,
      Offset(20, 0),
      Offset(20, 8),
      Offset(40, 8),
    ], cornerRadius: 12);
    expect(steps.map((s) => s.end), const [
      Offset(16, 0),
      Offset(20, 4),
      Offset(20, 6),
      Offset(22, 8),
      Offset(40, 8),
    ]);
    final route = EdgeGeometry(start: Offset.zero, segments: steps);
    final contour = route.toPath().computeMetrics().single;
    expect(contour.length, inInclusiveRange(44, 48));
    expect(
      contour.getTangentForOffset(contour.length)!.position,
      steps.last.end,
    );
    // Rounded steps opt out of boxes but still move the next line's origin.
    expect(route.hitTestRects(1), const [
      Rect.fromLTRB(-1, -1, 17, 1),
      Rect.fromLTRB(19, 3, 21, 7),
      Rect.fromLTRB(21, 7, 41, 9),
    ]);
  });

  test('empty, repeated and diagonal waypoints introduce no bends', () {
    expect(EdgePathMath.waypointsToSegments([]), isEmpty);
    expect(EdgePathMath.waypointsToSegments([Offset.zero]), isEmpty);
    final steps = EdgePathMath.waypointsToSegments(const [
      Offset.zero,
      Offset.zero,
      Offset(10, 10),
      Offset(10, 30),
    ], cornerRadius: 8);
    expect(steps, everyElement(isA<StraightSegment>()));
    expect(steps.first.getHitTestRects(Offset.zero, 2), isEmpty);
  });

  test('rectangle cover includes a cubic that returns to its start', () {
    const loop = CubicSegment(
      controlPoint1: Offset(80, 0),
      controlPoint2: Offset(80, 80),
      end: Offset.zero,
    );
    final boxes = loop.getHitTestRects(Offset.zero, 3);
    expect(boxes.any((r) => r.contains(const Offset(60, 30))), isTrue);
    expect(boxes.any((r) => r.contains(const Offset(10, 55))), isFalse);
  });

  test(
    'curve picks use perpendicular distance in screen pixels after zoom and pan',
    () {
      final c = _wire();
      for (final zoom in [0.5, 1.0, 2.0]) {
        final vp = FlowViewport(x: 31, y: 55, zoom: zoom);
        final curve = resolveEdgeGeometry(
          c,
          c.edges.single,
          vp,
          FlowEdgeStyle.bezier,
        )!;
        // The tangent at t = 1/2 has slope 1 for this 200 by 100 span.
        final mid = vp.toScreen(const GraphPosition(Offset(100, 50))).offset;
        final hit = curve.hitTestRects(9).single;
        expect(hit.contains(mid + const Offset(6, -6)), isTrue);
        expect(hit.contains(mid + const Offset(7, -7)), isFalse);
      }
    },
  );

  test('non-finite endpoints and pick distances cannot select a curve', () {
    final c = _wire();
    ResolvedEdge? resolve() => resolveEdgeGeometry(
      c,
      c.edges.single,
      c.viewport.value,
      FlowEdgeStyle.bezier,
    );

    final position = c.getNode('b')!.position;
    final original = position.value;
    position.value = const GraphPosition(Offset(double.nan, 100));
    expect(resolve(), isNull);

    position.value = original;
    final curve = resolve()!;
    const mid = Offset(100, 50);
    expect(curve.hitTestRects(double.nan).single.contains(mid), isFalse);
    expect(curve.hitTestRects(9).single.contains(mid), isTrue);
  });

  test('same-side overshoot picks the returning curve up to the radius', () {
    final c = _wire(targetSide: PortSide.right);
    c.getNode('b')!.position.value = const GraphPosition(Offset(400, 0));
    final curve = resolveEdgeGeometry(
      c,
      c.edges.single,
      c.viewport.value,
      FlowEdgeStyle.bezier,
    )!;
    final region = curve.hitTestRects(9).single;
    expect(region.contains(const Offset(454.4, 9)), isTrue);
    expect(region.contains(const Offset(454.4, 9.1)), isFalse);
    expect(region.contains(const Offset(500, 0)), isFalse);
  });

  test('changing style and moving a port update the pick region', () {
    final c = _wire();
    EdgeHitRect pick(FlowEdgeStyle style) => resolveEdgeGeometry(
      c,
      c.edges.single,
      c.viewport.value,
      style,
    )!.hitTestRects(1).single;

    expect(pick(FlowEdgeStyle.straight).contains(const Offset(60, 25)), isTrue);
    expect(
      pick(FlowEdgeStyle.straight).contains(const Offset(60, 29)),
      isFalse,
    );
    final rounded = pick(FlowEdgeStyle.smoothstep);
    expect(rounded.contains(const Offset(98, 2)), isTrue);
    expect(rounded.contains(const Offset(100, 0)), isFalse);

    c.getNode('b')!.position.value = const GraphPosition(Offset(300, 100));
    expect(
      pick(FlowEdgeStyle.smoothstep).contains(const Offset(98, 2)),
      isFalse,
    );
    expect(
      pick(FlowEdgeStyle.smoothstep).contains(const Offset(148, 2)),
      isTrue,
    );
  });

  test(
    'the painter culls a hidden wire but keeps a crossing and a clipped badge',
    () {
      final c = _wire(dangling: true);
      c.getNode('b')!.position.value = const GraphPosition(Offset(200, 0));
      final painter = EdgesPainter<String, String>(
        controller: c,
        theme: const FlowTheme.dark(),
        style: FlowEdgeStyle.straight,
        dash: const AlwaysStoppedAnimation(0),
        dragging: const {},
        includeDragging: false,
        repaint: c.viewport,
      );
      void paint(Canvas canvas) => painter.paint(canvas, const Size(100, 100));
      c.setViewport(const FlowViewport(x: -50, y: -20));
      expect(paint, paintsNothing);
      c.setViewport(const FlowViewport(x: -50, y: 50));
      expect(paint, paints..path());
      c.setViewport(const FlowViewport(x: -50, y: -6));
      expect(paint, paints..rrect());
    },
  );
}

FlowController<String, String> _wire({
  bool dangling = false,
  PortSide targetSide = PortSide.left,
}) {
  final c = FlowController<String, String>();
  addTearDown(c.dispose);
  for (final source in [true, false]) {
    final id = source ? 'a' : 'b';
    c.addNode(
      FlowNode<String>(
        id: id,
        type: 'test',
        data: id,
        size: Size.zero,
        position: GraphPosition(source ? Offset.zero : const Offset(200, 100)),
        ports: [
          FlowPort(
            id: id,
            side: source ? PortSide.right : targetSide,
            kind: source ? PortKind.output : PortKind.input,
          ),
        ],
      ),
    );
  }
  c.addEdge(
    FlowEdge<String>(
      id: 'e',
      sourceNodeId: 'a',
      sourcePortId: 'a',
      targetNodeId: 'b',
      targetPortId: 'b',
      dangling: dangling,
    ),
  );
  return c;
}
