import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_flow/node_flow.dart';

import 'support/host.dart';

FlowNode<String> _node(
  String id, {
  double x = 100,
  String? data,
  String port = 'out',
}) => FlowNode(
  id: id,
  type: 'card',
  data: data ?? id,
  position: GraphPosition.fromXY(x, 100),
  ports: [
    FlowPort(id: port, side: PortSide.right, kind: PortKind.output),
    const FlowPort(id: 'in', side: PortSide.left, kind: PortKind.input),
  ],
);

FlowEdge<String> _edge(String id, {String to = 'b', String? label}) => FlowEdge(
  id: id,
  sourceNodeId: 'a',
  sourcePortId: 'out',
  targetNodeId: to,
  targetPortId: 'in',
  label: label,
);

void main() {
  late FlowController<String, String> c;
  setUp(() {
    c = FlowController<String, String>(snapGrid: 0)
      ..addNode(_node('a'))
      ..addNode(_node('b', x: 400))
      ..addEdge(_edge('first'))
      ..addEdge(_edge('last'));
    addTearDown(c.dispose);
  });

  test(
    'replaceEdge keeps selection and order, and disposes only the old edge',
    () {
      c.selectEdge('first');
      final original = c.getEdge('first')!;
      final version = c.structureVersion.value;
      final selection = c.edgeSelectionVersion.value;
      final missing = _edge('missing');
      expect(c.replaceEdge(missing), isFalse);
      missing.dispose();
      expect(c.replaceEdge(original), isTrue);
      expect(c.structureVersion.value, version);

      final replacement = _edge('first', to: 'c', label: 'new')
        ..accent = const Color(0xff123456);
      expect(c.replaceEdge(replacement), isTrue);
      expect(c.edges.first, same(replacement));
      expect(replacement.selected.value, isTrue);
      expect(replacement.accent, const Color(0xff123456));
      expect(c.edgesForNode('c'), [replacement]);
      expect(c.structureVersion.value, version + 1);
      expect(c.edgeSelectionVersion.value, selection);
      expect(() => original.selected.addListener(() {}), throwsFlutterError);
    },
  );

  test(
    'sync publishes one complete graph and preserves retained visual state',
    () {
      final old = c.getNode('a')!;
      old.measuredSize.value = const Size(333, 77);
      old.zIndex.value = 7;
      c
        ..selectAll()
        ..selectEdge('first');
      c.onDeleted = (_) => fail('app sync is not a deletion gesture');
      c.onEdgesDeleted = (_) => fail('app sync is not a deletion gesture');
      final updates = <List<String>>[];
      c.addListener(() => updates.add([for (final e in c.edges) e.id]));

      c.sync(
        nodes: [
          _node('a', x: 32, data: 'new'),
          _node('c'),
        ],
        edges: [
          _edge('first', to: 'c'),
          _edge('new', to: 'c'),
        ],
      );

      expect(updates, [
        ['first', 'new'],
      ]);
      expect(c.selection.value, {'a'});
      expect(c.nodes.map((n) => n.id), ['c', 'a']);
      final a = c.getNode('a')!;
      expect(a.selected.value, isTrue);
      expect(a.measuredSize.value, const Size(333, 77));
      expect(a.zIndex.value, 7);
      expect(a.data, 'new');
      expect(a.position.value.dx, 32);
      expect(c.getEdge('first')!.selected.value, isTrue);
      expect(c.getEdge('first')!.targetNodeId, 'c');
      expect(() => old.position.addListener(() {}), throwsFlutterError);
    },
  );

  test('equivalent projections and position-only updates keep listeners', () {
    final a = c.getNode('a')!;
    final edge = c.getEdge('first');
    final version = c.structureVersion.value;
    final moves = <double>[];
    a.position.addListener(() => moves.add(a.position.value.dx));
    for (final x in [100.0, 200.0]) {
      c.sync(
        nodes: [
          _node('a', x: x),
          _node('b', x: 400),
        ],
        edges: ['first', 'last'].map(_edge),
      );
    }
    expect(c.structureVersion.value, version);
    expect(c.getNode('a'), same(a));
    expect(c.getEdge('first'), same(edge));
    expect(moves, [200]);
  });

  test('duplicate ids fail before either collection changes', () {
    final before = c.nodes;
    expect(
      () => c.sync(nodes: [_node('a'), _node('a')], edges: []),
      throwsArgumentError,
    );
    expect(
      () => c.sync(nodes: [], edges: [_edge('x'), _edge('x')]),
      throwsArgumentError,
    );
    expect(c.nodes, before);
    expect(c.edges, hasLength(2));
  });

  test(
    'a stale snapshot cannot move a dragged node or change its rollback point',
    () {
      c
        ..beginNodeDrag('a')
        ..moveNodeBy('a', GraphOffset.fromXY(13, 5));
      c.sync(
        nodes: [
          _node('a', x: 0, data: 'changed'),
          _node('b', x: 450),
        ],
        edges: c.edges,
      );
      final a = c.getNode('a')!;
      expect(a.position.value, GraphPosition.fromXY(113, 105));
      expect(c.getNode('b')!.position.value.dx, 450);
      c.moveNodeBy('a', GraphOffset.fromXY(7, 0));
      expect(a.position.value.dx, 120);
      c.cancelNodeDrag();
      expect(a.position.value, GraphPosition.fromXY(100, 100));
      expect(a.data, 'changed');
    },
  );

  test('sync in onMoveCommitted applies the document position immediately', () {
    c.onMoveCommitted = (moves) {
      expect(moves['a'], GraphPosition.fromXY(113.4, 100));
      c.sync(nodes: [_node('a', x: 113), _node('b', x: 400)], edges: c.edges);
    };
    c
      ..beginNodeDrag('a')
      ..moveNodeBy('a', GraphOffset.fromXY(13.4, 0))
      ..endNodeDrag();
    expect(c.getNode('a')!.position.value, GraphPosition.fromXY(113, 100));
    expect(c.draggingNodeIds.value, isEmpty);
    expect(c.mode.value, FlowInteractionMode.idle);
  });

  test('removing the drag source ends the gesture without committing', () {
    c.onMoveCommitted = (_) => fail('a removed drag source cannot commit');
    c
      ..selectAll()
      ..beginNodeDrag('a')
      ..moveNodeBy('a', GraphOffset.fromXY(13, 5))
      ..sync(nodes: [_node('b', x: 410)], edges: []);
    expect(c.mode.value, FlowInteractionMode.idle);
    expect(c.draggingNodeIds.value, isEmpty);
    expect(c.selection.value, {'b'});
    expect(c.getNode('b')!.position.value.dx, 410);
    c.commitMove();
  });

  testWidgets('a pointer keeps dragging after a selected peer disappears', (
    tester,
  ) async {
    c.selectAll();
    Map<String, GraphPosition>? committed;
    c.onMoveCommitted = (positions) => committed = positions;
    await tester.pumpWidget(
      host(
        NodeFlow(
          controller: c,
          fitViewOnLoad: false,
          minimap: false,
          snapGuides: false,
          nodeBuilder: (_, _) => const ColoredBox(
            color: Color(0xff123456),
            child: SizedBox(width: 120, height: 60),
          ),
        ),
      ),
    );
    final drag = await tester.startGesture(
      const Offset(140, 130),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveBy(const Offset(40, 0));
    await drag.moveBy(const Offset(20, 0));
    await tester.pump();
    final x = c.getNode('a')!.position.value.dx;
    expect(x, greaterThan(100));
    c.sync(
      nodes: [_node('a', data: 'updated')],
      edges: [],
    );
    await tester.pump();
    expect(c.draggingNodeIds.value, {'a'});
    await drag.moveBy(const Offset(10, 0));
    await drag.up();
    expect(committed, {'a': GraphPosition.fromXY(x + 10, 100)});
    expect(c.mode.value, FlowInteractionMode.idle);
  });

  test('sync clears vanished connection targets and ends a missing source', () {
    c
      ..beginConnection('a', c.getNode('a')!.outputs.single, GraphPosition.zero)
      ..updateConnection(
        GraphPosition.zero,
        targetNodeId: 'b',
        targetPort: c.getNode('b')!.inputs.single,
      );
    c.sync(nodes: [_node('a')], edges: []);
    expect(c.pendingConnection.value!.hasTarget, isFalse);
    c.sync(
      nodes: [_node('a', port: 'different')],
      edges: [],
    );
    expect(c.pendingConnection.value, isNull);
    expect(c.mode.value, FlowInteractionMode.idle);
  });
}
