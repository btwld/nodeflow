import 'dart:math' as math;
import 'dart:ui';

/// One instruction in an edge route. Its origin is the preceding endpoint,
/// or the source anchor for the first instruction.
sealed class PathSegment {
  final Offset end;

  /// Controls the rectangle cover only. The stroke always includes this step.
  final bool generateHitTestRects;

  const PathSegment({required this.end, this.generateHitTestRects = true});

  @override
  String toString() => switch (this) {
    StraightSegment() => 'StraightSegment(end: $end)',
    QuadraticSegment(:final controlPoint) =>
      'QuadraticSegment(controlPoint: $controlPoint, end: $end)',
    CubicSegment(
      :final controlPoint1,
      :final controlPoint2,
      :final curvature,
    ) =>
      'CubicSegment(cp1: $controlPoint1, cp2: $controlPoint2, '
          'end: $end, curvature: $curvature)',
  };

  static const double hitTestSizeMultiplier = 3;

  static double maxHitTestSize(double tolerance) =>
      hitTestSizeMultiplier * tolerance;

  /// A coarse spatial index for callers that work with rectangles.
  List<Rect> getHitTestRects(Offset start, double tolerance) {
    if (!generateHitTestRects) return [];

    final span = Rect.fromPoints(start, end);
    switch (this) {
      case StraightSegment():
        if ((end - start).distance < 0.1) return [];
        if (span.shortestSide < 0.5) return [span.inflate(tolerance)];
        return _lineCover(start, end, tolerance);
      case QuadraticSegment(:final controlPoint):
        final hull = span.expandToInclude(Rect.fromPoints(start, controlPoint));
        return [hull.inflate(tolerance)];
      case CubicSegment(
        :final controlPoint1,
        :final controlPoint2,
        :final curvature,
      ):
        final path = Path()
          ..moveTo(start.dx, start.dy)
          ..cubicTo(
            controlPoint1.dx,
            controlPoint1.dy,
            controlPoint2.dx,
            controlPoint2.dy,
            end.dx,
            end.dy,
          );
        final step = maxHitTestSize(tolerance);
        final bounds = path.getBounds();
        if (step <= 0 || bounds.longestSide < step) {
          return [bounds.inflate(tolerance)];
        }

        // Cut by arc length so folds and returns are covered even if the
        // endpoints coincide. Each piece fits inside its control bounds.
        final result = <Rect>[];
        for (final contour in path.computeMetrics()) {
          final count = math.max(
            (curvature * 3).ceil(),
            (contour.length / step).ceil(),
          );
          final stride = contour.length / count;
          for (var i = 0; i < count; i++) {
            final part = contour.extractPath(i * stride, (i + 1) * stride);
            result.add(part.getBounds().inflate(tolerance));
          }
        }
        return result.isEmpty ? [bounds.inflate(tolerance)] : result;
    }
  }

  static List<Rect> _lineCover(Offset a, Offset b, double radius) {
    final delta = b - a;
    final extent = Rect.fromPoints(a, b).shortestSide;
    final count = radius > 0
        ? ((extent + 2 * radius) / maxHitTestSize(radius)).ceil()
        : 1;
    // Project the stroke normal onto each axis for a butt-ended strip.
    final scale = radius / delta.distance;
    final padding = Offset(delta.dy.abs(), delta.dx.abs()) * scale;
    final boxes = <Rect>[];
    var from = a;
    for (var i = 1; i <= count; i++) {
      final to = a + delta * (i / count);
      final span = Rect.fromPoints(from, to);
      boxes.add(
        Rect.fromPoints(span.topLeft - padding, span.bottomRight + padding),
      );
      from = to;
    }
    return boxes;
  }
}

/// Continue directly to [end].
class StraightSegment extends PathSegment {
  const StraightSegment({required super.end, super.generateHitTestRects});
}

/// Bend toward [controlPoint] on the way to [end].
class QuadraticSegment extends PathSegment {
  final Offset controlPoint;

  const QuadraticSegment({
    required super.end,
    required this.controlPoint,
    super.generateHitTestRects,
  });
}

/// A Bézier whose two handles specify the departure and arrival tangents.
class CubicSegment extends PathSegment {
  final Offset controlPoint1;
  final Offset controlPoint2;

  /// Routing hint retained for the resolution of the rectangle cover.
  final double curvature;

  const CubicSegment({
    required super.end,
    required this.controlPoint1,
    required this.controlPoint2,
    this.curvature = 0.5,
    super.generateHitTestRects,
  });
}
