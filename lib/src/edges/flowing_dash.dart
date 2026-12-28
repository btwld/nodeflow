import 'dart:math' as math;
import 'dart:ui';

/// Place a repeating stroke along each contour. One animation cycle advances
/// the pattern by [speed] whole periods, so a stationary phase also works.
void paintFlowingDash(
  Canvas canvas,
  Path path,
  Paint basePaint, {
  required double phase,
  double dashLength = 8,
  double gapLength = 4,
  int speed = 1,
}) {
  assert(dashLength > 0 && gapLength > 0 && speed > 0);

  final period = dashLength + gapLength;
  final cycles = phase * speed;
  final shift = cycles.isFinite ? (cycles % 1) * period : 0.0;
  for (final contour in path.computeMetrics()) {
    // A dash from the preceding repeat may still overlap the origin.
    final tail = shift - gapLength;
    if (tail > 0) {
      canvas.drawPath(
        contour.extractPath(0, math.min(tail, contour.length)),
        basePaint,
      );
    }

    final repeats = ((contour.length - shift) / period).ceil();
    for (var i = 0; i < repeats; i++) {
      final begin = shift + i * period;
      final limit = math.min(begin + dashLength, contour.length);
      canvas.drawPath(contour.extractPath(begin, limit), basePaint);
    }
  }
}
