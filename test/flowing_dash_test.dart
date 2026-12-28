import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_flow/src/edges/flowing_dash.dart';

void main() {
  final path = Path()
    ..moveTo(0, 0)
    ..lineTo(28, 0)
    ..moveTo(0, 10)
    ..lineTo(4, 10);

  List<Rect> dashes(double phase, {int speed = 1}) {
    final canvas = TestRecordingCanvas();
    paintFlowingDash(
      canvas,
      path,
      Paint()..style = PaintingStyle.stroke,
      phase: phase,
      speed: speed,
    );
    return [
      for (final call in canvas.invocations)
        if (call.invocation.memberName == #drawPath)
          (call.invocation.positionalArguments.first as Path).getBounds(),
    ];
  }

  test(
    'stationary edges repeat eight on, four off and restart per contour',
    () {
      expect(dashes(0), const [
        Rect.fromLTRB(0, 0, 8, 0),
        Rect.fromLTRB(12, 0, 20, 0),
        Rect.fromLTRB(24, 0, 28, 0),
        Rect.fromLTRB(0, 10, 4, 10),
      ]);
    },
  );

  test('non-finite phases fall back to the stationary pattern', () {
    final stationary = dashes(0);
    for (final phase in [
      double.nan,
      double.infinity,
      double.negativeInfinity,
    ]) {
      expect(dashes(phase), stationary);
    }
    expect(dashes(double.maxFinite, speed: 2), stationary);
  });

  test('forward motion clips both ends and wraps at whole periods', () {
    expect(dashes(0.5), const [
      Rect.fromLTRB(0, 0, 2, 0),
      Rect.fromLTRB(6, 0, 14, 0),
      Rect.fromLTRB(18, 0, 26, 0),
      Rect.fromLTRB(0, 10, 2, 10),
    ]);
    expect(dashes(0.25, speed: 2), dashes(0.5));
    expect(dashes(1, speed: 3), dashes(0));
  });

  test('preview spacing can leave a whole short contour in a gap', () {
    void preview(Canvas canvas) => paintFlowingDash(
      canvas,
      path,
      Paint(),
      phase: 0.5,
      dashLength: 5,
      gapLength: 5,
    );
    expect(preview, paintsExactlyCountTimes(#drawPath, 3));
  });
}
