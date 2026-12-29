import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_flow/node_flow.dart';
import 'package:node_flow/src/render/port_handle.dart';

import 'support/host.dart';

class _HostProbe extends SingleChildRenderObjectWidget {
  const _HostProbe({required super.child});

  @override
  _HostRenderBox createRenderObject(BuildContext context) => _HostRenderBox();
}

class _HostRenderBox extends RenderProxyBox {
  int layouts = 0;
  int paints = 0;

  @override
  void performLayout() {
    layouts++;
    super.performLayout();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    paints++;
    super.paint(context, offset);
  }
}

const _out = FlowPort(id: 'out', side: PortSide.right, kind: PortKind.output);
const _in = FlowPort(id: 'in', side: PortSide.left, kind: PortKind.input);

FlowController<String, String> _graph() {
  final controller = FlowController<String, String>();
  addTearDown(controller.dispose);
  void add(String id, Offset position, List<FlowPort> ports) {
    controller.addNode(
      FlowNode(
        id: id,
        type: 'card',
        data: id,
        position: GraphPosition(position),
        size: const Size(120, 60),
        ports: ports,
      ),
    );
  }

  add('a', const Offset(100, 100), const [_out]);
  // Both halves of the target key matter. The two inputs share an id,
  // and b's output must stay unchanged when its input lights up.
  add('b', const Offset(400, 100), const [_in, _out]);
  add('c', const Offset(400, 300), const [_in]);
  return controller;
}

Widget _canvas(
  FlowController<String, String> controller, {
  FlowTheme? theme,
  VoidCallback? onBuildNode,
}) => NodeFlow<String, String>(
  controller: controller,
  theme: theme,
  fitViewOnLoad: false,
  minimap: false,
  nodeBuilder: (_, _) {
    onBuildNode?.call();
    return const ColoredBox(
      color: Color(0xff333333),
      child: SizedBox(width: 120, height: 60),
    );
  },
);

void main() {
  for (final axis in Axis.values) {
    testWidgets('reports unbounded canvas constraints on $axis', (
      tester,
    ) async {
      final controller = _graph();
      await tester.pumpWidget(
        host(
          SingleChildScrollView(
            scrollDirection: axis,
            child: _canvas(controller),
          ),
        ),
      );

      expect(
        tester.takeException(),
        isA<AssertionError>().having(
          (error) => error.message,
          'message',
          contains('NodeFlow requires bounded width and height'),
        ),
      );
      expect(controller.lastKnownScreenSize, isNull);
    });
  }

  testWidgets('canvas updates stay inside the host under loose constraints', (
    tester,
  ) async {
    final controller = _graph();
    Widget app(Color background) => host(
      _HostProbe(
        child: _canvas(controller, theme: FlowTheme(background: background)),
      ),
    );

    await tester.pumpWidget(app(const Color(0xff111111)));
    await tester.pumpAndSettle();
    final probe = tester.renderObject<_HostRenderBox>(find.byType(_HostProbe));
    final before = (probe.layouts, probe.paints);
    const background = Color(0xff222222);
    await tester.pumpWidget(app(background));
    expect(
      find.byWidgetPredicate((w) => w is ColoredBox && w.color == background),
      findsOneWidget,
    );
    expect((probe.layouts, probe.paints), before);
  });

  testWidgets(
    'Shift gates the viewer and adds to selection without rebuilding nodes',
    (tester) async {
      final controller = _graph();
      var builds = 0;
      await tester.pumpWidget(
        host(_canvas(controller, onBuildNode: () => builds++)),
      );
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(160, 130));
      await tester.pumpAndSettle();
      final before = builds;

      InteractiveViewer viewer() =>
          tester.widget(find.byType(InteractiveViewer));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftRight);
      await tester.pump();
      expect(viewer().panEnabled, isFalse);
      expect(viewer().scaleEnabled, isFalse);
      await tester.tapAt(const Offset(460, 130));
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftRight);
      await tester.pump();
      expect(viewer().panEnabled, isTrue);
      expect(viewer().scaleEnabled, isTrue);
      expect(controller.selection.value, {'a', 'b'});
      expect(builds - before, 0);
    },
  );

  testWidgets(
    'connect moves rebuild only ports gaining or losing the highlight',
    (tester) async {
      final controller = _graph();
      var nodeBuilds = 0;
      await tester.pumpWidget(
        host(_canvas(controller, onBuildNode: () => nodeBuilds++)),
      );
      await tester.pumpAndSettle();
      nodeBuilds = 0;
      final previous = debugOnRebuildDirtyWidget;
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      var builds = 0;
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget is PortHandle) builds++;
      };

      final counts = <int>[];
      Future<void> checkFrame(String? target) async {
        await tester.pump();
        counts.add(builds);
        builds = 0;
        final highlighted = find.byWidgetPredicate(
          (w) => w is PortHandle && w.highlighted,
        );
        if (target == null) {
          expect(highlighted, findsNothing);
        } else {
          expect(highlighted, findsOneWidget);
          expect(
            find.ancestor(
              of: highlighted,
              matching: find.byKey(ValueKey('port-$target-in')),
            ),
            findsOneWidget,
          );
        }
      }

      // Touch avoids independent mouse hover rebuilds.
      final drag = await tester.startGesture(const Offset(220, 130));
      await drag.moveTo(const Offset(300, 130));
      await checkFrame(null);
      await drag.moveTo(const Offset(320, 130));
      await checkFrame(null);
      expect(controller.pendingConnection.value!.point.dx, 320);
      await drag.moveTo(const Offset(400, 130));
      await checkFrame('b');
      await drag.moveBy(const Offset(2, 0));
      await checkFrame('b');
      await drag.moveTo(const Offset(400, 330));
      await checkFrame('c');
      await drag.cancel();
      await checkFrame(null);
      expect(nodeBuilds, 0);
      expect(counts, [0, 0, 1, 0, 2, 1]);
    },
  );
}
