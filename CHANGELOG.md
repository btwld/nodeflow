# Changelog

## Unreleased

### Controller and canvas API

- `FlowController.sync(nodes: ..., edges: ...)` reconciles an app snapshot by
  id, preserving selection, active drags, stacking order and measured sizes.
  `replaceEdge(edge)` updates one edge in place and keeps its selection.
- **Breaking** — `FlowController.viewport`, `structureVersion`, `mode`,
  `selection`, `marqueeRect`, `draggingNodeIds`, `edgeSelectionVersion`,
  `edgeAccentVersion`, `pendingConnection` and `activeGuides` now return
  read-only `ValueListenable` views. Reading `.value` and adding or removing
  listeners still work. Use controller methods such as `setViewport` and
  `select` for writes. The controller owns disposal. The list returned by
  `activeGuides.value` is now unmodifiable.
- **Breaking** — `NodeFlow.onConnect` now has type
  `void Function(FlowConnectionRequest)?`. Boolean-returning method references
  and arrow functions still work. In inline block handlers, remove a final
  `return true;` and change early exits such as `return false;` to `return;`.
  Callers can no longer read a result from `onConnect`. Use
  `isValidConnection` for validation and `addEdge` to accept a request.
- **Breaking** — `package:node_flow/node_flow.dart` no longer exports
  `AlignmentSnapResult`, `resolveAlignmentSnap`, `portById`, `MinimapPainter`,
  `MinimapProjection`, `computeMinimapProjection`, `minimapContentBounds`
  or `viewportForMinimapTap`. Use `FlowController.activeGuides` to observe
  snapping, `FlowNode.ports` for port lookup and `Minimap` for the overlay.
- Deprecated `FlowInteractionMode.panning`. Pan and zoom leave the mode at
  `idle`. Listen to `FlowController.viewport` for camera changes.

### Canvas behavior

- `fitViewOnLoad` waits for the first measured graph, including nodes loaded
  after mount. A pan, zoom or viewport change cancels a pending fit.
  Switching back to a controller restores its camera.
- Wire selection now follows the curve more closely. The canvas skips
  off-screen wires and keeps the existing dashed appearance.
- Small mouse movements now count as node clicks, including Shift-clicks.
  Drags that leave nodes in place no longer commit a move.
- Deleting a dragged node or cancelling a drag now restores pan and zoom
  immediately. Cancelled moves return nodes to their starting positions.
- Navigating with the minimap or pinch zoom now preserves selected nodes
  and wires. Minimap drags keep a steady scale as the viewport moves.
- Clicking a port or using a secondary or middle mouse button on the canvas
  now leaves the selection intact.
- Clicking or dragging a node now deselects previously selected wires so
  pressing Delete leaves unrelated wires intact.

**Breaking: `FlowTheme` no longer depends on Material.** The library no
longer imports `package:flutter/material.dart`. It analyzes cleanly on Flutter
3.50, where `package:flutter/material.dart` is deprecated, and themes the same
way in Material, Cupertino, and bare `WidgetsApp` apps.

- `FlowTheme` is a plain immutable value class instead of a
  `ThemeExtension<FlowTheme>`. `ThemeData(extensions: [FlowTheme...])` no
  longer compiles. `Theme.of(context).extension<FlowTheme>()` still compiles
  but now always returns `null`; read `FlowTheme.of(context)` instead.
- Added `FlowThemeScope`, an `InheritedTheme` that provides a `FlowTheme` to
  the canvases below it, and `FlowTheme.of(context)`, which reads the nearest
  scope and falls back to `FlowTheme.dark()`.
- `NodeFlow` resolves its palette as explicit `theme:` → nearest
  `FlowThemeScope` → `FlowTheme.dark()`. Canvases that pass `theme:`, or that
  rely on the dark default, need no change.
- `FlowTheme.lerp` is now static: `a.lerp(b, t)` becomes
  `FlowTheme.lerp(a, b, t)`.
- `FlowTheme` now compares by value. Rebuilding an equal theme in `build` no
  longer repaints the canvas.
- Deprecated `FlowTheme.resolve` in favor of `FlowTheme.of`; it now reads the
  nearest `FlowThemeScope` and will be removed in 0.4.0.
- The example app uses Remix `1.0.0-rc.7` on a plain `WidgetsApp` instead of
  Material, and now needs Flutter 3.44. The package itself still supports
  Flutter 3.41 and has no dependencies.

Migration, if you registered the palette on `ThemeData`:

```dart
// Before
MaterialApp(
  theme: ThemeData(extensions: [myFlowTheme]),
  home: const Scaffold(body: EditorScreen()),
);

// After
MaterialApp(
  builder: (context, child) =>
      FlowThemeScope(data: myFlowTheme, child: child!),
  home: const Scaffold(body: EditorScreen()),
);
```

To keep the palette in `ThemeData`, with a palette per brightness and animated
theme changes, see "Material apps" under Theming in the README.

## 0.2.2

- Added node tap, double-tap, and context-menu callbacks for app-owned detail
  views while retaining selection and child-widget gesture behavior.
- The Editing demo opens a Flutter details dialog from node double-click or
  right-click.

- Added optional `NodeFlow.isValidConnection` for normalized application
  rules during connection hover and drop; rejected ports are not highlighted.
- The Connect demo uses that predicate to reject occupied inputs before drop.

- The editing demo now demonstrates focusing a node and updating an
  application-owned status; API and example docs describe current behavior.

- Added `FlowController.updateNodeData` for typed application-data updates
  while preserving node geometry, selection, ports, lock state, and connections.
- `centerOnNode` now accepts an omitted canvas size, using the last size
  reported by a mounted canvas. Existing explicit-size calls are unchanged.

- Hardened `NodeFlow` controller replacement: listener ownership now follows
  the active controller, transform state re-syncs on replacement, and borrowed
  controllers remain usable after the canvas is disposed.
- Interaction teardown is resilient to pointer cancellation and application
  callback errors, so marquee, connection, and node-drag state return to idle.
- Controller invariants now normalize initial selection, make same-instance
  node replacement safe, and validate/clamp viewport zoom state.
- Static edges and the minimap now repaint from the node geometry they consume,
  including programmatic position and measured-size changes.
- Bezier hit testing now covers same-side curves that overshoot an endpoint
  along the endpoint chord.
- Initial `fitViewOnLoad` waits for the first node measurement pass instead of
  fitting against placeholder sizes.
- Documentation now distinguishes rendered edge features from application-owned
  metadata and clarifies the 0.2.x `onConnect` return-value compatibility.
- CI now analyzes and tests the runnable example package as well as the library.

## 0.2.1

- Fixed alignment snapping pinning dragged nodes: the snap correction was fed
  back into the node position, so escaping a guide required a single fast
  pointer event larger than the threshold — slow, precise drags could never
  break free, and the swallowed travel left the node drifting away from the
  cursor. Node drags now track the raw pointer offset from drag start and
  compute snapping as a pure function of it: a guide holds while the raw
  position is within the threshold and releases exactly when it travels past,
  with the node always landing back under the cursor.
- The guide capture radius is now a constant *screen* distance: the new
  `FlowController.snapGuideThreshold` (default 8 logical pixels, mutable at
  runtime) is divided by the current zoom, so the magnet feels the same at
  every zoom level. Previously it was 6 graph units, which grew stronger the
  further you zoomed in. Note the graph-unit radius now grows when zoomed
  out (8 px at zoom 0.5 is 16 graph units), so drags can align — and commit
  off-grid — across slightly larger distances than before.
- `FlowController.cancelNodeDrag()` aborts an in-flight drag and restores the
  dragged nodes to their drag-start positions; the node gesture wires it to
  the recognizer's cancel callback, so a system takeover mid-drag no longer
  strands the drag session or the interaction mode.
- Mid-drag edge cases hardened: `replaceNode` and a mid-drag `commitMove`
  re-anchor the live drag (their positions stick instead of being reverted by
  the next pointer event), a node locked and unlocked mid-drag stays where it
  stopped instead of teleporting, releasing a drag on a node locked mid-drag
  commits instead of leaving the canvas stuck, and stale guides are cleared
  when snapping is disabled mid-drag.
- `FlowNode.boundsAt(origin)` returns the node's bounds at a hypothetical
  position; `resolveAlignmentSnap`'s default threshold is now 8.0 to match
  the controller's default.

## 0.2.0

- Per-edge accent colors: `FlowEdge.accent` (also settable in the constructor)
  paints one edge in its own color instead of `FlowTheme.edge`, so an app can
  highlight a traversed path, a failing branch, or a data type without
  borrowing selection for it.
- `FlowController.setEdgeAccent(id, color)` and
  `FlowController.clearEdgeAccents()` apply accents and repaint the edge layers
  through the new `FlowController.edgeAccentVersion` notifier, leaving the edge
  selection — and `edgeSelectionVersion` — untouched.
- Painting precedence is selected > accent > theme default: a selected edge
  still paints selected (and heavier) whatever its accent, and accents compose
  with the animated flowing dash unchanged.

## 0.1.1

- No functional changes. Infrastructure release: CI and automated publishing
  from GitHub Actions.

## 0.1.0

Initial release.

- `NodeFlow<T, E>` canvas widget: infinite pan/zoom viewport, dotted background
  grid, app-defined node visuals via `nodeBuilder`.
- `FlowController<T, E>`: nodes, edges, selection, marquee, viewport operations
  (`fitView`, `zoomTo`, `centerOnNode`), and callback seams for app-owned
  undo/persistence (`onMoveCommitted`, `onDeleted`, `onEdgesDeleted`).
- Node dragging with multi-selection, locked nodes, grid snap on commit, and
  Figma-style alignment snap guides.
- Ports and drag-to-connect with compatible-port detection, connection preview,
  and normalized `onConnect` requests.
- Edge styles: bezier, smoothstep, and straight, with optional animated
  flowing-dash rendering, hit-testing, and selection.
- Pannable minimap overlay with viewport indicator.
- Zero-dependency theming: explicit `FlowTheme`, `ThemeData` extension lookup,
  or built-in dark defaults.
