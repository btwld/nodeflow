import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_flow/node_flow.dart';

void main() {
  test('controller views keep their identity and hide their notifiers', () {
    final controller = FlowController<void, void>();
    addTearDown(controller.dispose);

    List<ValueListenable<Object?>> views() => [
      controller.viewport,
      controller.structureVersion,
      controller.mode,
      controller.selection,
      controller.marqueeRect,
      controller.draggingNodeIds,
      controller.edgeSelectionVersion,
      controller.edgeAccentVersion,
      controller.pendingConnection,
      controller.activeGuides,
    ];

    final initial = views();
    expect(initial, everyElement(isNot(isA<ValueNotifier<Object?>>())));

    final updates = <FlowViewport>[];
    void record() => updates.add(controller.viewport.value);
    controller.viewport.addListener(record);
    const moved = FlowViewport(x: 42);
    controller.setViewport(moved);
    controller.setViewport(moved);
    controller.viewport.removeListener(record);
    controller.setViewport(const FlowViewport());
    expect(updates, [moved]);
    expect(views(), orderedEquals(initial.map(same)));
  });

  test('selection, drag membership and alignment guides are read-only', () {
    final controller = FlowController<void, void>()..snapGuidesEnabled = true;
    addTearDown(controller.dispose);
    for (final id in ['anchor', 'moving']) {
      controller.addNode(
        FlowNode<void>(
          id: id,
          type: 'test',
          data: null,
          position: GraphPosition.fromXY(0, id == 'anchor' ? 0 : 300),
        ),
      );
    }

    controller.beginNodeDrag('moving');
    controller.moveNodeBy('moving', GraphOffset.fromXY(1, 0));
    expect(controller.selection.value, {'moving'});
    expect(controller.draggingNodeIds.value, {'moving'});
    expect(controller.activeGuides.value, isNotEmpty);
    expect(controller.selection.value.clear, throwsUnsupportedError);
    expect(controller.draggingNodeIds.value.clear, throwsUnsupportedError);
    expect(controller.activeGuides.value.clear, throwsUnsupportedError);
    controller.endNodeDrag();
    expect(controller.activeGuides.value, isEmpty);
  });
}
