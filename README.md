# NodeFlow

[![pub package](https://img.shields.io/pub/v/node_flow.svg)](https://pub.dev/packages/node_flow)
[![license: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A [React Flow](https://reactflow.dev)-style node editor canvas for Flutter.
Build workflow editors, pipelines, mind maps, and node-based tools with
app-defined node widgets on an infinite pan/zoom canvas — with zero
dependencies beyond the Flutter SDK.

## Features

- Pan and zoom an infinite graph, fit it to the viewport or center on a node.
- Build nodes from typed app data. The canvas reports their sizes after layout.
- Drag one or more nodes, lock them, select with Shift-drag and snap to a grid
  or alignment guides. Guides engage within 8 logical pixels by default at
  any zoom level.
- Drag between input and output ports on any side. Validate proposed
  connections while hovering and on drop.
- Route dashed edges as Bézier curves, rounded orthogonal paths (smoothstep)
  or straight lines. Highlight edges independently of selection.
- Pan from the minimap and customize the canvas with a `FlowTheme`.

Your app owns persistence and undo. Record edits with `onMoveCommitted`,
`onDeleted` and `onEdgesDeleted`, then apply saved graphs with `sync`.

## Getting started

The package requires Flutter 3.41 or later. The [Remix example](example/)
requires Flutter 3.44. For upgrades from 0.2.x, see the
[0.3.0 migration notes](CHANGELOG.md#030).

```yaml
dependencies:
  node_flow: ^0.3.0
```

## Usage

Give `NodeFlow` bounded width and height. Use `Expanded` in a bounded
`Row` or `Column`, or a `SizedBox` with finite dimensions inside a scroll
view. Mount one canvas per controller and dispose the controller when done.

This screen starts with an edge from Hello to World. Drag from Hello's
output to Flutter's input to add another edge.

```dart
import 'package:flutter/widgets.dart';
import 'package:node_flow/node_flow.dart';

class EditorScreen extends StatefulWidget {
  const EditorScreen({super.key});

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  final controller = FlowController<String, void>();

  @override
  void initState() {
    super.initState();
    controller.sync(
      nodes: [
        FlowNode(
          id: 'a',
          type: 'card',
          data: 'Hello',
          position: GraphPosition.fromXY(80, 120),
          ports: const [
            FlowPort(id: 'out', side: PortSide.right, kind: PortKind.output),
          ],
        ),
        for (final (id, title, y) in [
          ('b', 'World', 60.0),
          ('c', 'Flutter', 180.0),
        ])
          FlowNode(
            id: id,
            type: 'card',
            data: title,
            position: GraphPosition.fromXY(420, y),
            ports: const [
              FlowPort(id: 'in', side: PortSide.left, kind: PortKind.input),
            ],
          ),
      ],
      edges: [
        FlowEdge(
          id: 'a:out-b:in',
          sourceNodeId: 'a',
          sourcePortId: 'out',
          targetNodeId: 'b',
          targetPortId: 'in',
        ),
      ],
    );
  }

  void _connect(FlowConnectionRequest request) {
    controller.addEdge(
      FlowEdge(
        id: '${request.sourceNodeId}:${request.sourcePortId}-'
            '${request.targetNodeId}:${request.targetPortId}',
        sourceNodeId: request.sourceNodeId,
        sourcePortId: request.sourcePortId,
        targetNodeId: request.targetNodeId,
        targetPortId: request.targetPortId,
      ),
    );
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return NodeFlow<String, void>(
      controller: controller,
      onConnect: _connect,
      nodeBuilder: (context, node) => Container(
        width: 200,
        padding: const EdgeInsets.all(16),
        color: const Color(0xFF1C1C21),
        child: Text(
          node.data,
          style: const TextStyle(
            inherit: false,
            fontSize: 16,
            color: Color(0xFFFFFFFF),
          ),
        ),
      ),
    );
  }
}
```

## Keeping an app graph in sync

Pass a **complete snapshot** to `controller.sync(nodes: ..., edges: ...)`
when loading a document, undoing an edit or receiving updated app state.
It removes omitted IDs. Duplicate IDs within either collection throw
`ArgumentError` before changes are applied. A sync fires no edit callbacks
and at most one structural notification.

Retained IDs keep selection, stacking order and measured sizes. App positions
apply immediately except on actively dragged nodes, which keep their live
positions and rollback points. Removing the drag source cancels the drag.
You can sync corrected positions in `onMoveCommitted` after the drag ends.

The controller reuses objects with unchanged content, comparing payloads
with `==`. It disposes removed or replaced objects it owns. Read the current
objects through `getNode` and `getEdge` after syncing. Your app remains
responsible for resources held by the payloads.

For a single change, `updateNodeData` preserves the node's geometry, ports,
lock state, selection and connections. Return a new payload from the updater.
Use `replaceNode` to change ports or other node fields. Use `replaceEdge`
to update an edge by ID while preserving its selection and drawing order.
All other edge fields, including the accent, come from the replacement.
These methods return `false` for unknown IDs.

```dart
controller.updateNodeData('a', (title) => title.toUpperCase());
controller.replaceEdge(
  FlowEdge<void>(
    id: 'a:out-b:in',
    sourceNodeId: 'a',
    sourcePortId: 'out',
    targetNodeId: 'b',
    targetPortId: 'in',
    label: 'Needs review',
    dangling: true,
  ),
);
```

`FlowEdge.label` is app metadata. The canvas paints a warning badge for
`dangling: true` when both endpoints resolve. It skips edges with missing
nodes or ports and leaves label rendering to your app.

## Observing controller state

The controller exposes read-only `ValueListenable` views for `viewport`,
`structureVersion`, `mode`, `selection`, `marqueeRect`, `draggingNodeIds`,
`edgeSelectionVersion`, `edgeAccentVersion`, `pendingConnection` and
`activeGuides`. Read `.value`, use a `ValueListenableBuilder` or pair
`addListener` with `removeListener`. The controller owns their disposal.
Selection, drag membership and active guide collections are unmodifiable.

```dart
controller.select({'a', 'b'});
final selectedIds = controller.selection.value;
if (selectedIds.contains('a')) {
  controller.setViewport(controller.viewport.value.copyWith(zoom: 1.5));
}
```

Individual nodes still expose `ValueNotifier`s such as `node.position`.
Use controller methods to change selection so the node and edge flags
stay in sync. Plain node selection and dragging clear edge selection. To extend
a selection while keeping selected edges, use `select(ids, additive: true)`.
Listen to `viewport` for camera changes. Pan and zoom leave `mode` at `idle`.

## Fitting and navigation

By default, `fitViewOnLoad` fits the first non-empty graph once per
controller on a mounted canvas. It waits for post-frame size reports from
all nodes, including nodes added after mount and zero-sized placeholders
that later grow. Panning, zooming or changing the viewport while waiting
cancels the fit. Switching back to the same controller restores its camera.

Use `fitViewOnLoad: false` to keep a saved initial viewport. A manual
`fitView()` uses the bounds available immediately, so wait for measurement
if you need the rendered sizes. Once the canvas has reported its size,
these operations use the public `controller.lastKnownScreenSize`.

```dart
controller.fitView(padding: 0.1, maxZoom: 1.5);
controller.zoomTo(1.25);
controller.centerOnNode('a'); // Keeps the current zoom.
```

Headless callers can supply the size explicitly with
`controller.fitView(screenSize: const Size(800, 600))` or
`controller.centerOnNode('a', const Size(800, 600))`. Fitting and centering
do nothing without a usable canvas size.

## Connection validation

The canvas normalizes each request from output to input and rejects
self-connections, incompatible directions and duplicate port pairs. It calls
`isValidConnection` during hover and again on drop. Rejected ports receive
no highlight. To allow only one connection per input, use this version of
the canvas inside `_EditorScreenState.build`.

```dart
return NodeFlow<String, void>(
  controller: controller,
  nodeBuilder: (context, node) => Text(node.data),
  isValidConnection: (request) => !controller.edges.any(
    (edge) =>
        edge.targetNodeId == request.targetNodeId &&
        edge.targetPortId == request.targetPortId,
  ),
  onConnect: _connect,
);
```

Keep the predicate synchronous and free of side effects. `onConnect` returns
`void`. Accept the request by adding the edge, as in `_connect`, or return
early to decline. Programmatic `addEdge` calls bypass the predicate.
See the [Connect demo](example/lib/pages/connect_page.dart).

## Edge accents

Edges use animated dashes by default. Set `animateEdges: false` for static
dashes. A selected edge uses `FlowTheme.edgeSelected`. Other edges use
their own `accent` if set, then `FlowTheme.edge`.

```dart
controller.setEdgeAccent('a:out-b:in', const Color(0xFF17A398));
controller.clearEdgeAccents(); // Clears accents across the graph.
```

## Node actions

A primary tap updates selection immediately. If you provide
`onNodeDoubleTap`, only the `onNodeTap` callback waits for the double-tap
interval. A double tap applies selection once and calls only
`onNodeDoubleTap`. Secondary clicks and touch long presses call
`onNodeContextMenu` with global logical coordinates and leave selection
unchanged. Interactive child widgets retain their gestures.

The [Editing demo](example/lib/pages/editing_page.dart) opens a details
dialog on double-click or right-click and shows how to focus a node and
update its status.

## Theming

`FlowTheme` is an immutable value that works in Material, Cupertino and
bare `WidgetsApp` apps. An explicit `theme` wins over the nearest
`FlowThemeScope`. Without either, the canvas uses `const FlowTheme.dark()`.

```dart
// 1. Explicit, for one canvas. This always wins.
NodeFlow<String, void>(
  controller: controller,
  nodeBuilder: (context, node) => Text(node.data),
  theme: const FlowTheme.dark().copyWith(gridGap: 24),
);

// 2. A scope, for every canvas below it.
FlowThemeScope(
  data: const FlowTheme.dark().copyWith(
    background: const Color(0xFF0B1020),
    edge: const Color(0xFF64FFDA),
  ),
  child: const EditorScreen(),
);

// 3. Nothing: the built-in dark palette, `FlowTheme.dark()`.
```

To cover every route, put the scope above the navigator in the app's
`builder`. The nearest scope supplies the whole palette. Read it with
`FlowTheme.of(context)`. Themes compare by value, so rebuilding an equal
theme leaves the canvas paint unchanged.

### Material apps: keeping the palette in `ThemeData`

To animate the palette along with Material's `theme` and `darkTheme`, put
an app-owned extension in `ThemeData` and feed a `FlowThemeScope` from it.
Use your app's Material import alongside `package:node_flow/node_flow.dart`.
On Flutter 3.41 the Material import is `package:flutter/material.dart`.
Apps using the standalone Material package can use
`package:material_ui/material_ui.dart`.

```dart
/// Carries a [FlowTheme] on Material's `ThemeData`.
class FlowThemeExtension extends ThemeExtension<FlowThemeExtension> {
  const FlowThemeExtension(this.data);

  final FlowTheme data;

  @override
  FlowThemeExtension copyWith({FlowTheme? data}) =>
      FlowThemeExtension(data ?? this.data);

  @override
  FlowThemeExtension lerp(FlowThemeExtension? other, double t) => other == null
      ? this
      : FlowThemeExtension(FlowTheme.lerp(data, other.data, t));
}

/// Pass as `MaterialApp(builder: flowThemeFromMaterial)`.
Widget flowThemeFromMaterial(BuildContext context, Widget? child) =>
    FlowThemeScope(
      data:
          Theme.of(context).extension<FlowThemeExtension>()?.data ??
          const FlowTheme.dark(),
      child: child!,
    );
```

```dart
MaterialApp(
  theme: ThemeData(
    extensions: [
      FlowThemeExtension(
        const FlowTheme.dark().copyWith(
          background: const Color(0xFFF4F4F6),
          gridDot: const Color(0x24000000),
          edge: const Color(0xFF17808E),
        ),
      ),
    ],
  ),
  darkTheme: ThemeData.dark().copyWith(
    extensions: [const FlowThemeExtension(FlowTheme.dark())],
  ),
  builder: flowThemeFromMaterial,
  home: const Scaffold(body: EditorScreen()),
);
```

## License

[MIT](LICENSE)
