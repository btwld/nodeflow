import 'dart:math' as math;
import 'dart:ui';

import '../models/flow_port.dart';
import 'path_segments.dart';

/// Default curvature used by [FlowEdgeStyle.bezier].
const double kDefaultEdgeCurvature = 0.5;

/// Default minimum extension out of a port before a wire may bend.
const double kDefaultPortExtension = 20;

/// Default rounded-corner radius for smoothstep edges.
const double kDefaultCornerRadius = 8;

/// Pure geometry helpers for building connection paths, hit-test rectangles,
/// and waypoint routing. All methods are coordinate-space agnostic: pass screen
/// or graph [Offset]s and the results come back in the same space.
abstract final class EdgePathMath {
  /// Whether [side] runs along the horizontal axis (left/right).
  static bool isHorizontal(PortSide side) =>
      side == PortSide.left || side == PortSide.right;

  /// Moves [point] along the outward normal of the port by [offset].
  static Offset getExtendedPoint(
    Offset point,
    PortSide position,
    double offset,
  ) {
    final negative = position == PortSide.left || position == PortSide.top;
    final shift = negative ? -offset : offset;
    return isHorizontal(position)
        ? Offset(point.dx + shift, point.dy)
        : Offset(point.dx, point.dy + shift);
  }

  /// Each handle uses the span along its own port axis. The two handles
  /// can have different minimum lengths, even on parallel ports.
  static CubicSegment createBezierSegment({
    required Offset start,
    required Offset end,
    required PortSide sourcePosition,
    required PortSide targetPosition,
    required double curvature,
    required double portExtension,
    double? sourceExtension,
    double? targetExtension,
  }) {
    final span = end - start;

    Offset handle(Offset port, PortSide side, double? minimum) {
      final axisSpan = isHorizontal(side) ? span.dx : span.dy;
      final reach = math.max(
        minimum ?? portExtension,
        axisSpan.abs() * curvature,
      );
      return getExtendedPoint(port, side, reach);
    }

    return CubicSegment(
      end: end,
      curvature: curvature,
      controlPoint1: handle(start, sourcePosition, sourceExtension),
      controlPoint2: handle(end, targetPosition, targetExtension),
    );
  }

  /// Builds the segments for a forward bezier connection (single cubic).
  static List<PathSegment> bezierSegments({
    required Offset start,
    required Offset end,
    required PortSide sourceSide,
    required PortSide targetSide,
    double curvature = kDefaultEdgeCurvature,
    double portExtension = kDefaultPortExtension,
    double? sourceExtension,
    double? targetExtension,
  }) {
    return [
      createBezierSegment(
        start: start,
        end: end,
        sourcePosition: sourceSide,
        targetPosition: targetSide,
        curvature: curvature,
        portExtension: portExtension,
        sourceExtension: sourceExtension,
        targetExtension: targetExtension,
      ),
    ];
  }

  // ===========================================================================
  // Straight
  // ===========================================================================

  /// Builds the three straight segments for a forward straight connection:
  /// port -> extension, extension -> extension, extension -> port.
  static List<PathSegment> straightSegments({
    required Offset start,
    required Offset end,
    required PortSide sourceSide,
    required PortSide targetSide,
    double portExtension = kDefaultPortExtension,
    double? sourceExtension,
    double? targetExtension,
  }) {
    final startExtension = getExtendedPoint(
      start,
      sourceSide,
      sourceExtension ?? portExtension,
    );
    final endExtension = getExtendedPoint(
      end,
      targetSide,
      targetExtension ?? portExtension,
    );

    return [
      StraightSegment(end: startExtension),
      StraightSegment(end: endExtension),
      StraightSegment(end: end),
    ];
  }

  // ===========================================================================
  // Smoothstep (rounded-orthogonal)
  // ===========================================================================

  /// Builds rounded-orthogonal segments between two ports.
  static List<PathSegment> smoothstepSegments({
    required Offset start,
    required Offset end,
    required PortSide sourceSide,
    required PortSide targetSide,
    double portExtension = kDefaultPortExtension,
    double cornerRadius = kDefaultCornerRadius,
  }) {
    final waypoints = smoothstepWaypoints(
      start: start,
      end: end,
      sourceSide: sourceSide,
      targetSide: targetSide,
      portExtension: portExtension,
    );
    return waypointsToSegments(waypoints, cornerRadius: cornerRadius);
  }

  /// Computes the orthogonal waypoints for a smoothstep route. Forward routing
  /// only (no obstacle avoidance): source extension, an L- or Z-bend, target
  /// extension.
  static List<Offset> smoothstepWaypoints({
    required Offset start,
    required Offset end,
    required PortSide sourceSide,
    required PortSide targetSide,
    double portExtension = kDefaultPortExtension,
  }) {
    final s = getExtendedPoint(start, sourceSide, portExtension);
    final e = getExtendedPoint(end, targetSide, portExtension);
    final srcH = isHorizontal(sourceSide);
    final tgtH = isHorizontal(targetSide);

    final points = <Offset>[start, s];
    if (srcH && tgtH) {
      final midX = (s.dx + e.dx) / 2;
      points
        ..add(Offset(midX, s.dy))
        ..add(Offset(midX, e.dy));
    } else if (!srcH && !tgtH) {
      final midY = (s.dy + e.dy) / 2;
      points
        ..add(Offset(s.dx, midY))
        ..add(Offset(e.dx, midY));
    } else if (srcH && !tgtH) {
      points.add(Offset(e.dx, s.dy));
    } else {
      points.add(Offset(s.dx, e.dy));
    }
    points
      ..add(e)
      ..add(end);

    return _dedupe(points);
  }

  static List<Offset> _dedupe(List<Offset> points) {
    final out = <Offset>[];
    for (final p in points) {
      if (out.isEmpty || (out.last - p).distance > 0.01) out.add(p);
    }
    return out;
  }

  /// Traces a single open contour through the route.
  static Path generatePathFromSegments({
    required Offset start,
    required List<PathSegment> segments,
  }) {
    final stroke = Path()..moveTo(start.dx, start.dy);
    for (final step in segments) {
      final Offset(dx: x, dy: y) = step.end;
      switch (step) {
        case CubicSegment(controlPoint1: final a, controlPoint2: final b):
          stroke.cubicTo(a.dx, a.dy, b.dx, b.dy, x, y);
        case QuadraticSegment(controlPoint: final handle):
          stroke.quadraticBezierTo(handle.dx, handle.dy, x, y);
        case StraightSegment():
          stroke.lineTo(x, y);
      }
    }
    return stroke;
  }

  /// The origin of each step follows the route even when a step opts out
  /// of the rectangle cover.
  static List<Rect> generateHitTestFromSegments({
    required Offset start,
    required List<PathSegment> segments,
    required double tolerance,
  }) => [
    for (final (i, step) in segments.indexed)
      ...step.getHitTestRects(i == 0 ? start : segments[i - 1].end, tolerance),
  ];

  /// Trim the legs meeting at each square turn and join them with a curve.
  static List<PathSegment> waypointsToSegments(
    List<Offset> waypoints, {
    double cornerRadius = 0,
  }) {
    final route = <PathSegment>[];
    for (var i = 1; i < waypoints.length; i++) {
      final vertex = waypoints[i];
      final bend = cornerRadius >= 1 && i + 1 < waypoints.length
          ? _roundTurn(
              route.isEmpty ? waypoints.first : route.last.end,
              vertex,
              waypoints[i + 1],
              cornerRadius,
            )
          : null;
      route.add(StraightSegment(end: bend?.entry ?? vertex));
      if (bend != null) route.add(bend.arc);
    }
    return route;
  }

  static ({Offset entry, QuadraticSegment arc})? _roundTurn(
    Offset from,
    Offset vertex,
    Offset to,
    double radius,
  ) {
    final back = from - vertex;
    final ahead = to - vertex;
    // Reserve half of the remaining space for the next turn.
    final trim = math.min(radius, math.min(back.distance, ahead.distance) / 2);
    if (trim < 1) return null;

    bool horizontal(Offset v) => v.dy.abs() < 0.01;
    bool vertical(Offset v) => v.dx.abs() < 0.01;
    final turns =
        horizontal(back) && vertical(ahead) ||
        vertical(back) && horizontal(ahead);
    if (!turns) return null;

    Offset tangent(Offset leg) => vertex + leg * (trim / leg.distance);
    return (
      entry: tangent(back),
      arc: QuadraticSegment(
        end: tangent(ahead),
        controlPoint: vertex,
        generateHitTestRects: false,
      ),
    );
  }
}
