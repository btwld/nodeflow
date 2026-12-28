import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../controller/flow_controller.dart';
import '../edges/edge_path.dart';
import '../edges/edge_style.dart';
import '../edges/flowing_dash.dart';
import '../edges/path_segments.dart';
import '../geometry/port_anchor.dart';
import '../models/coordinates.dart';
import '../models/flow_edge.dart';
import '../models/flow_port.dart';
import '../models/flow_viewport.dart';
import '../theme/flow_theme.dart';

/// Paints edges behind the node layer, split into a cached static layer and a
/// live active layer for edges attached to dragging nodes.
class EdgesLayer<T, E> extends StatelessWidget {
  const EdgesLayer({
    super.key,
    required this.controller,
    required this.theme,
    required this.style,
    required this.dash,
  });

  final FlowController<T, E> controller;
  final FlowTheme theme;
  final FlowEdgeStyle style;

  /// Dash-flow phase in `[0, 1)`. Use `AlwaysStoppedAnimation(0)` to disable
  /// animation (edges then render as a static dashed line).
  final Animation<double> dash;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: controller.structureVersion,
      builder: (context, _, _) {
        return ValueListenableBuilder<Set<String>>(
          valueListenable: controller.draggingNodeIds,
          builder: (context, dragging, _) {
            final allGeometry = <Listenable>[];
            final staticGeometry = <Listenable>[];
            for (final node in controller.nodes) {
              allGeometry
                ..add(node.position)
                ..add(node.measuredSize);
              if (!dragging.contains(node.id)) {
                staticGeometry
                  ..add(node.position)
                  ..add(node.measuredSize);
              }
            }
            final staticRepaint = Listenable.merge(<Listenable>[
              controller.structureVersion,
              controller.viewport,
              controller.edgeSelectionVersion,
              controller.edgeAccentVersion,
              dash,
              ...staticGeometry,
            ]);
            final activeRepaint = Listenable.merge(<Listenable>[
              controller.structureVersion,
              controller.viewport,
              controller.edgeSelectionVersion,
              controller.edgeAccentVersion,
              dash,
              ...allGeometry,
            ]);
            return Stack(
              fit: StackFit.expand,
              children: <Widget>[
                RepaintBoundary(
                  child: CustomPaint(
                    painter: EdgesPainter<T, E>(
                      controller: controller,
                      theme: theme,
                      style: style,
                      dash: dash,
                      dragging: dragging,
                      includeDragging: false,
                      repaint: staticRepaint,
                    ),
                    size: Size.infinite,
                  ),
                ),
                if (dragging.isNotEmpty)
                  CustomPaint(
                    painter: EdgesPainter<T, E>(
                      controller: controller,
                      theme: theme,
                      style: style,
                      dash: dash,
                      dragging: dragging,
                      includeDragging: true,
                      repaint: activeRepaint,
                    ),
                    size: Size.infinite,
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

/// Paints the subset of edges selected by [includeDragging] against
/// [dragging]: `false` paints edges with no dragging endpoint, `true` paints
/// only edges incident to a dragging node.
class EdgesPainter<T, E> extends CustomPainter {
  EdgesPainter({
    required this.controller,
    required this.theme,
    required this.style,
    required this.dash,
    required this.dragging,
    required this.includeDragging,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final FlowController<T, E> controller;
  final FlowTheme theme;
  final FlowEdgeStyle style;
  final Animation<double> dash;
  final Set<String> dragging;
  final bool includeDragging;

  static const double _strokeWidth = 3;
  static const double _selectedStrokeWidth = 3.5;

  @override
  void paint(Canvas canvas, Size size) {
    final vp = controller.viewport.value;
    final phase = dash.value;
    final visible = Offset.zero & size;
    for (final edge in controller.edges) {
      final incident =
          dragging.contains(edge.sourceNodeId) ||
          dragging.contains(edge.targetNodeId);
      if (incident != includeDragging) continue;
      final resolved = resolveEdgeGeometry(controller, edge, vp, style);
      if (resolved == null) continue;

      // Include the round caps, the warning badge and an antialiasing pixel.
      final margin = edge.dangling ? _badgeSize / 2 : _selectedStrokeWidth / 2;
      if (!resolved.bounds.inflate(margin + 1).overlaps(visible)) continue;
      canvas.save();
      canvas.translate(resolved.origin.dx, resolved.origin.dy);
      _paintEdge(canvas, resolved._route.path, phase, edge);
      canvas.restore();
    }
  }

  void _paintEdge(Canvas canvas, Path path, double phase, FlowEdge<E> edge) {
    final stroke = resolveEdgeStroke(edge, theme);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = stroke.color
      ..strokeWidth = stroke.width;

    paintFlowingDash(canvas, path, paint, phase: phase);

    if (edge.dangling) {
      paintDanglingBadge(canvas, path, theme.warning);
    }
  }

  @override
  bool shouldRepaint(covariant EdgesPainter<T, E> oldDelegate) =>
      !identical(oldDelegate.controller, controller) ||
      oldDelegate.theme != theme ||
      oldDelegate.style != style ||
      oldDelegate.includeDragging != includeDragging ||
      !identical(oldDelegate.dragging, dragging);
}

/// The stroke an edge is painted with, resolved from its state and [theme].
///
/// Precedence is selected > [FlowEdge.accent] > theme default. The accent only
/// swaps the color: an accented edge keeps the ordinary stroke width, so the
/// extra weight stays a selection-only cue and both can be told apart when an
/// accented edge is also selected. Exposed for painter unit tests.
({Color color, double width}) resolveEdgeStroke<E>(
  FlowEdge<E> edge,
  FlowTheme theme,
) {
  if (edge.selected.value) {
    return (
      color: theme.edgeSelected,
      width: EdgesPainter._selectedStrokeWidth,
    );
  }
  return (color: edge.accent ?? theme.edge, width: EdgesPainter._strokeWidth);
}

const _badgeSize = 16.0;

/// Paints an amber "!" badge at the midpoint of [path]. Exposed for painter
/// unit tests.
void paintDanglingBadge(Canvas canvas, Path path, Color color) {
  final center = _pathMidpoint(path);
  if (center == null) return;

  final rect = Rect.fromCenter(
    center: center,
    width: _badgeSize,
    height: _badgeSize,
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(rect, const Radius.circular(4)),
    Paint()..color = color,
  );

  // Draw a deterministic "!" (bar + dot) in a dark ink, no font dependency.
  final ink = Paint()..color = const Color(0xFF1A1A1E);
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromCenter(center: center.translate(0, -1.5), width: 2.4, height: 6),
      const Radius.circular(1.2),
    ),
    ink,
  );
  canvas.drawCircle(center.translate(0, 4), 1.4, ink);
}

// Keep one route per live edge. Panning, moving both ports together, selection
// and dash ticks leave the shape unchanged. Zoom affects the 20 px port floor.
typedef _RouteKey = ({
  Offset span,
  PortSide from,
  PortSide to,
  FlowEdgeStyle style,
  double zoom,
});
final _routes = Expando<_Route>();

final class _Route {
  _Route(this.key) {
    // Work relative to the source to retain precision far from the graph origin.
    // Smoothstep's minimum bend and waypoint thresholds are in pixels, so
    // apply zoom before routing that style to preserve short turns.
    final pixelTurns = key.style == FlowEdgeStyle.smoothstep;
    scale = pixelTurns ? 1 : key.zoom;
    geometry = key.style.geometry(
      Offset.zero,
      key.from,
      pixelTurns ? key.span * key.zoom : key.span,
      key.to,
      portExtension: kDefaultPortExtension / scale,
    );
  }

  final _RouteKey key;
  late final double scale;
  late final EdgeGeometry geometry;

  // Measure dashes and the badge after scaling so their sizes stay in pixels.
  late final Path path = scale == 1
      ? geometry.toPath()
      : geometry.toPath().transform(
          Matrix4.diagonal3Values(scale, scale, 1).storage,
        );
  late final Rect bounds = path.getBounds();
}

/// A placement of a cached route for the current camera.
final class ResolvedEdge {
  ResolvedEdge._(this.origin, this._route);

  final Offset origin;
  final _Route _route;
  Rect get bounds => _route.bounds.shift(origin);

  /// One bounding rectangle per wire suffices for the canvas loop. Its
  /// containment check also tests the distance to the stroke.
  List<EdgeHitRect> hitTestRects(double tolerance) => [
    EdgeHitRect._(this, tolerance),
  ];
}

/// Rectangle for early rejection with a distance check inside it.
final class EdgeHitRect {
  EdgeHitRect._(this._edge, this._radius);

  final ResolvedEdge _edge;
  final double _radius;

  bool contains(Offset screen) {
    final box = _edge.bounds.inflate(_radius);
    // Include points at exactly the pick radius on all four sides.
    if (screen.dx < box.left ||
        screen.dx > box.right ||
        screen.dy < box.top ||
        screen.dy > box.bottom) {
      return false;
    }
    final route = _edge._route;
    final point = (screen - _edge.origin) / route.scale;
    final radius = _radius / route.scale;
    var start = route.geometry.start;
    for (final step in route.geometry.segments) {
      final end = step.end;
      final hit = switch (step) {
        StraightSegment() => _distance(point, start, end) <= radius,
        // Degree elevation preserves the quadratic exactly.
        QuadraticSegment(controlPoint: final q) => _nearCubic(
          point,
          radius,
          start,
          (start + q * 2) / 3,
          (end + q * 2) / 3,
          end,
        ),
        CubicSegment(:final controlPoint1, :final controlPoint2) => _nearCubic(
          point,
          radius,
          start,
          controlPoint1,
          controlPoint2,
          end,
        ),
      };
      if (hit) return true;
      start = end;
    }
    return false;
  }
}

double _distance(Offset point, Offset a, Offset b) {
  final ab = b - a;
  final ap = point - a;
  if (ab.distanceSquared == 0) return ap.distance;
  final t = (ap.dx * ab.dx + ap.dy * ab.dy) / ab.distanceSquared;
  return (ap - ab * t.clamp(0.0, 1.0)).distance;
}

// The entire Bézier is within the maximum handle distance of the finite
// chord. Only subdivide when that uncertainty straddles the pick radius.
bool _nearCubic(
  Offset p,
  double radius,
  Offset a,
  Offset b,
  Offset c,
  Offset d, [
  int depth = 0,
]) {
  final error = math.max(_distance(b, a, d), _distance(c, a, d));
  final distance = _distance(p, a, d);
  // NaN would bypass both distance comparisons and branch at every level.
  if (!error.isFinite || !distance.isFinite || !radius.isFinite) return false;
  if (distance > radius + error) return false;
  if (distance + error <= radius) return true;
  // At the canvas radius of 9 px this leaves less than 0.001 px of
  // uncertainty. Cap recursion for zero tolerance or exhausted precision.
  if (depth >= 32 || error <= radius * 0.0001) return distance <= radius;

  final ab = (a + b) / 2;
  final bc = (b + c) / 2;
  final cd = (c + d) / 2;
  final left = (ab + bc) / 2;
  final right = (bc + cd) / 2;
  final mid = (left + right) / 2;
  return _nearCubic(p, radius, a, ab, left, mid, depth + 1) ||
      _nearCubic(p, radius, mid, right, cd, d, depth + 1);
}

/// Resolve the same shape for painting and pointer selection.
ResolvedEdge? resolveEdgeGeometry<T, E>(
  FlowController<T, E> controller,
  FlowEdge<E> edge,
  FlowViewport vp,
  FlowEdgeStyle style,
) {
  final src = _resolveEndpoint(
    controller,
    edge.sourceNodeId,
    edge.sourcePortId,
  );
  final tgt = _resolveEndpoint(
    controller,
    edge.targetNodeId,
    edge.targetPortId,
  );
  if (src == null || tgt == null) return null;
  if (!src.$1.isFinite || !tgt.$1.isFinite) return null;
  final key = (
    span: tgt.$1.offset - src.$1.offset,
    from: src.$2,
    to: tgt.$2,
    style: style,
    zoom: vp.zoom,
  );
  var route = _routes[edge];
  if (route == null || route.key != key) {
    route = _Route(key);
    _routes[edge] = route;
  }
  return ResolvedEdge._(vp.toScreen(src.$1).offset, route);
}

(GraphPosition, PortSide)? _resolveEndpoint<T, E>(
  FlowController<T, E> controller,
  String nodeId,
  String portId,
) {
  final node = controller.getNode(nodeId);
  if (node == null) return null;
  final port = portById(node, portId);
  if (port == null) return null;
  return (portAnchor(node, port), port.side);
}

Offset? _pathMidpoint(Path path) {
  final metrics = path.computeMetrics().toList(growable: false);
  if (metrics.isEmpty) return null;
  var total = 0.0;
  for (final m in metrics) {
    total += m.length;
  }
  final mid = total / 2;
  var acc = 0.0;
  for (final m in metrics) {
    if (acc + m.length >= mid) {
      final tangent = m.getTangentForOffset(mid - acc);
      return tangent?.position;
    }
    acc += m.length;
  }
  return metrics.last.getTangentForOffset(metrics.last.length)?.position;
}
