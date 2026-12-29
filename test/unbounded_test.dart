import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_flow/src/render/unbounded.dart';

import 'support/host.dart';

void main() {
  testWidgets('overflow hits follow paint order and use child coordinates', (
    tester,
  ) async {
    final hits = <(int, Offset)>[];
    await tester.pumpWidget(
      host(
        Center(
          child: UnboundedSizedBox(
            width: 100,
            height: 80,
            child: UnboundedStack(
              clipBehavior: Clip.none,
              children: [
                for (final x in [-40, -30, 150])
                  Positioned(
                    left: x.toDouble(),
                    top: 10,
                    width: 30,
                    height: 30,
                    child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (e) => hits.add((x, e.localPosition)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    final stack = find.byType(UnboundedStack);
    expect(tester.getSize(stack), const Size(100, 80));
    final origin = tester.getTopLeft(stack);
    await tester.tapAt(origin + const Offset(-20, 25));
    await tester.tapAt(origin + const Offset(155, 20));
    await tester.tapAt(origin + const Offset(120, 20));
    expect(hits, [(-30, const Offset(10, 15)), (150, const Offset(5, 10))]);
  });

  testWidgets('new constraints resize the stack and reposition its children', (
    tester,
  ) async {
    Widget scene(double width) => host(
      UnboundedSizedBox(
        width: width,
        height: 50,
        child: const UnboundedStack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              right: -5,
              top: 0,
              child: SizedBox.square(dimension: 10),
            ),
          ],
        ),
      ),
    );

    await tester.pumpWidget(scene(80));
    expect(tester.getCenter(find.byType(SizedBox)), const Offset(80, 5));
    await tester.pumpWidget(scene(140));
    expect(tester.getSize(find.byType(UnboundedStack)), const Size(140, 50));
    expect(tester.getCenter(find.byType(SizedBox)), const Offset(140, 5));
  });
}
