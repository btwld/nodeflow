import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:node_flow/node_flow.dart';

void main() {
  test('graph positions interpolate and extrapolate along the same line', () {
    const a = GraphPosition(Offset(-4, 2));
    final b = GraphPosition.fromXY(2, -6);
    expect(a.distanceTo(b), 10);
    expect(GraphPosition.lerp(a, b, .5), (a + b) * .5);
    expect(GraphPosition.lerp(a, b, 1.5).offset, const Offset(5, -10));
    expect((b - a).offset, const Offset(6, -8));
    expect(a.isFinite, isTrue);
    expect(GraphPosition.fromXY(0, double.nan).isFinite, isFalse);
  });

  test('position translations compose with movement in each space', () {
    final step = GraphOffset.fromXY(-3, 4);
    final back = GraphOffset.zero - step;
    expect(step.distance, 5);
    expect((step + back).offset, Offset.zero);
    expect(GraphPosition.zero.translate(step * 2).offset, const Offset(-6, 8));

    const origin = ScreenPosition(Offset(15, 20));
    final pan = ScreenOffset.fromXY(6, -8);
    expect(pan.distance, 10);
    final moved = origin.translate(pan + pan);
    expect(moved, ScreenPosition.fromXY(27, 4));
    expect(moved.isFinite, isTrue);
    expect(ScreenPosition.fromXY(double.infinity, 2).isFinite, isFalse);
    expect(moved.translate(ScreenOffset.zero - pan), origin.translate(pan));
    expect((moved - origin) + origin, moved);
  });

  test('graph bounds include the top left and exclude the bottom right', () {
    final bounds = GraphRect.fromCenter(
      center: GraphPosition.zero,
      width: 8,
      height: 6,
    );
    expect(bounds.size, const Size(8, 6));
    expect(bounds.center, GraphPosition.zero);
    expect(bounds.contains(GraphPosition.fromXY(-4, -3)), isTrue);
    expect(bounds.contains(GraphPosition.fromXY(4, 0)), isFalse);
    expect(bounds.contains(GraphPosition.fromXY(0, 3)), isFalse);
    expect(GraphRect.fromPoints(bounds.bottomRight, bounds.topLeft), bounds);
    expect(GraphRect.zero.isEmpty, isTrue);

    final neighbor = bounds.translate(GraphOffset.fromXY(8, 0));
    expect(bounds.overlaps(neighbor), isFalse);
    expect(bounds.inflate(1).overlaps(neighbor), isTrue);
    expect(
      bounds.expandToInclude(neighbor).rect,
      const Rect.fromLTRB(-4, -3, 12, 3),
    );
  });

  test(
    'screen bounds normalize reversed corners and exclude touching edges',
    () {
      final bounds = ScreenRect.fromPoints(
        ScreenPosition.fromXY(8, -3),
        ScreenPosition.fromXY(-2, 5),
      );
      expect(bounds, ScreenRect.fromLTWH(-2, -3, 10, 8));
      expect(bounds.center.offset, const Offset(3, 1));
      expect(bounds.contains(bounds.topLeft), isTrue);
      expect(bounds.contains(ScreenPosition.fromXY(8, 1)), isFalse);
      expect(bounds.overlaps(ScreenRect.fromLTWH(8, 0, 1, 2)), isFalse);
      expect(bounds.overlaps(ScreenRect.fromLTWH(7, 0, 2, 2)), isTrue);
      expect(ScreenRect.zero.size, Size.zero);
    },
  );
}
