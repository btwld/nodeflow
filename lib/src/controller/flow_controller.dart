import 'dart:math' as math;
import 'dart:ui' show Color, Size;

import 'package:flutter/foundation.dart';

import '../geometry/port_anchor.dart' show portById;
import '../models/connection.dart';
import '../models/coordinates.dart';
import '../models/flow_edge.dart';
import '../models/flow_node.dart';
import '../models/flow_port.dart';
import '../models/flow_viewport.dart';
import 'alignment_snap.dart';
import 'interaction_state.dart';

/// The state and behavior hub for a [NodeFlow] canvas.
///
/// Holds the node/edge graph, the camera ([viewport]), selection, and
/// interaction mode. Widgets subscribe to the fine-grained [ValueListenable]s
/// (per-node position/selection, [viewport], [structureVersion], [selection],
/// [marqueeRect], [mode]) so that only the smallest affected subtree rebuilds.
///
/// Type parameters:
/// - [T]: application payload carried by each [FlowNode].
/// - [E]: application payload carried by each [FlowEdge].
class FlowController<T, E> extends ChangeNotifier {
  FlowController({
    this.minZoom = 0.2,
    this.maxZoom = 4.0,
    this.snapGrid = 20.0,
    this.snapGuideThreshold = 8.0,
    FlowViewport initialViewport = const FlowViewport(),
  }) : _viewport = _ControllerNotifier(
         _normalizeViewport(initialViewport, minZoom, maxZoom),
       );

  static FlowViewport _normalizeViewport(
    FlowViewport value,
    double minZoom,
    double maxZoom,
  ) {
    if (!minZoom.isFinite || minZoom <= 0) {
      throw ArgumentError.value(minZoom, 'minZoom', 'must be finite and > 0');
    }
    if (!maxZoom.isFinite || maxZoom < minZoom) {
      throw ArgumentError.value(
        maxZoom,
        'maxZoom',
        'must be finite and >= minZoom',
      );
    }
    if (!value.x.isFinite || !value.y.isFinite) {
      throw ArgumentError.value(
        value,
        'viewport',
        'pan coordinates must be finite',
      );
    }
    if (!value.zoom.isFinite) {
      throw ArgumentError.value(value, 'viewport', 'zoom must be finite');
    }

    return value.copyWith(zoom: value.zoom.clamp(minZoom, maxZoom).toDouble());
  }

  /// Minimum zoom factor.
  final double minZoom;

  /// Maximum zoom factor.
  final double maxZoom;

  /// Grid quantum (graph units) that positions snap to on drag commit.
  final double snapGrid;

  /// Alignment-guide capture radius in *screen* pixels. Divided by the current
  /// zoom before matching, so the magnet's felt strength on screen stays the
  /// same at every zoom level. Mutable (like [snapGuidesEnabled]) so an app
  /// can expose a "snap strength" setting without rebuilding the controller.
  double snapGuideThreshold;

  // Ordered so that insertion order is a stable tie-breaker for z-sorting.
  final Map<String, FlowNode<T>> _nodes = <String, FlowNode<T>>{};
  final Map<String, FlowEdge<E>> _edges = <String, FlowEdge<E>>{};

  /// The camera: screen-pixel pan (x, y) plus a zoom factor.
  ValueListenable<FlowViewport> get viewport => _viewport.view;
  final _ControllerNotifier<FlowViewport> _viewport;

  /// Bumped whenever the node/edge set changes; drives the render node layer.
  ValueListenable<int> get structureVersion => _structureVersion.view;
  final _structureVersion = _ControllerNotifier<int>(0);

  /// The current pointer-interaction mode.
  ValueListenable<FlowInteractionMode> get mode => _mode.view;
  final _mode = _ControllerNotifier<FlowInteractionMode>(
    FlowInteractionMode.idle,
  );

  /// The set of currently selected node ids (unmodifiable).
  ValueListenable<Set<String>> get selection => _selection.view;
  final _selection = _ControllerNotifier<Set<String>>(const <String>{});

  /// The active marquee rectangle in graph coordinates, or `null`.
  ValueListenable<GraphRect?> get marqueeRect => _marqueeRect.view;
  final _marqueeRect = _ControllerNotifier<GraphRect?>(null);

  /// The ids of the nodes currently being dragged. Edges incident to these are
  /// painted on the "active" edge layer so a drag repaints only those edges.
  ValueListenable<Set<String>> get draggingNodeIds => _draggingNodeIds.view;
  final _draggingNodeIds = _ControllerNotifier<Set<String>>(const <String>{});

  /// Bumped whenever an edge's selection flag changes; drives the edge layers'
  /// repaint without touching [structureVersion] (which rebuilds nodes).
  ValueListenable<int> get edgeSelectionVersion => _edgeSelectionVersion.view;
  final _edgeSelectionVersion = _ControllerNotifier<int>(0);

  /// Bumped whenever an edge's [FlowEdge.accent] changes; drives the edge
  /// layers' repaint. Separate from [edgeSelectionVersion] so an app painting
  /// accents does not look like the user selecting edges.
  ValueListenable<int> get edgeAccentVersion => _edgeAccentVersion.view;
  final _edgeAccentVersion = _ControllerNotifier<int>(0);

  /// The in-flight drag-to-connect gesture, or `null`. The preview painter
  /// subscribes to this.
  ValueListenable<PendingConnection?> get pendingConnection =>
      _pendingConnection.view;
  final _pendingConnection = _ControllerNotifier<PendingConnection?>(null);

  /// The alignment guides active for the in-flight node drag (empty when not
  /// dragging or nothing aligns). The guides painter subscribes to this.
  ValueListenable<List<FlowAlignmentGuide>> get activeGuides =>
      _activeGuides.view;
  final _activeGuides = _ControllerNotifier<List<FlowAlignmentGuide>>(const []);

  /// Whether node drags detect alignment against other nodes (soft snap +
  /// painted guides). Off by default at the controller level so headless
  /// controller usage keeps exact deltas; [NodeFlow] turns it on via its
  /// `snapGuides` parameter.
  bool snapGuidesEnabled = false;

  /// Last layout size reported by the canvas, used by viewport ops that are
  /// invoked without an explicit screen size.
  Size? lastKnownScreenSize;

  /// Invoked after a drag commit with the snapped positions of the nodes that
  /// moved. Wire this to the app's undo stack.
  void Function(Map<String, GraphPosition> committed)? onMoveCommitted;

  /// Invoked after [deleteSelection] with the removed node ids.
  void Function(Set<String> nodeIds)? onDeleted;

  /// Invoked after [deleteSelection] with the ids of the removed edges (the
  /// selected edges plus any edge removed because an endpoint node was
  /// deleted). Empty when no edge was removed; not called in that case.
  void Function(List<String> edgeIds)? onEdgesDeleted;

  // Nodes touched by the in-flight drag; snapped together on [commitMove].
  final Set<String> _activeMove = <String>{};

  _NodeDrag? _nodeDrag;

  // The in-flight drag session: each dragged node's position at
  // [beginNodeDrag] plus the raw pointer offset accumulated since. Positions
  // are recomputed from these every event, so an alignment correction never
  // feeds back into the next event's input — escaping a guide takes
  // cumulative pointer travel past the threshold, not one fast event.
  final Map<String, GraphPosition> _dragStartPositions =
      <String, GraphPosition>{};
  // Re-anchoring a locked or replaced node must not change its rollback point.
  final Map<String, GraphPosition> _dragAnchors = {};
  GraphOffset _dragRawOffset = GraphOffset.zero;

  // Anchor of the in-flight marquee, in graph coordinates.
  GraphPosition? _marqueeAnchor;

  /// Reconciles a complete app snapshot by id, with at most one structural
  /// notification. Both iterables are read before applying changes. Duplicate
  /// node or edge ids throw [ArgumentError]. As with [addEdge], the app may
  /// include edges whose endpoints cannot yet be resolved.
  ///
  /// Retained ids keep selection, insertion order, z-order and measured sizes.
  /// Positions come from the app except during a node drag, which keeps its
  /// live positions and rollback points. Removing the gesture's source cancels
  /// the drag. No edit callbacks fire.
  ///
  /// Equal content (including payloads compared with `==`) reuses the existing
  /// objects. The controller owns the objects it adopts and disposes removed
  /// or replaced ones, never their payloads. Use [getNode] and [getEdge] to
  /// access the current objects after syncing.
  void sync({
    required Iterable<FlowNode<T>> nodes,
    required Iterable<FlowEdge<E>> edges,
  }) {
    final nextNodes = _indexById(nodes, (node) => node.id, 'nodes');
    final nextEdges = _indexById(edges, (edge) => edge.id, 'edges');
    var changed = false;
    final selected = {..._selection.value};
    var edgeSelectionChanged = false;

    _nodes.removeWhere((id, node) {
      if (nextNodes.containsKey(id)) return false;
      changed = true;
      selected.remove(id);
      _activeMove.remove(id);
      node.dispose();
      return true;
    });
    _edges.removeWhere((id, edge) {
      if (nextEdges.containsKey(id)) return false;
      changed = true;
      if (edge.selected.value) edgeSelectionChanged = true;
      edge.dispose();
      return true;
    });

    _syncDrag();
    for (final node in nextNodes.values) {
      final current = _nodes[node.id];
      if (identical(current, node)) continue;
      if (current == null) {
        _nodes[node.id] = node;
        if (node.selected.value) selected.add(node.id);
      } else {
        final dragging = _dragStartPositions.containsKey(node.id);
        if (_sameNodeContent(current, node)) {
          if (!dragging) current.position.value = node.position.value;
          continue;
        }
        // Preserve the raw drag anchors too. A snapped display position
        // must not feed back into the next pointer delta.
        if (dragging) node.position.value = current.position.value;
        _installNode(current, node);
      }
      changed = true;
    }
    for (final edge in nextEdges.values) {
      final current = _edges[edge.id];
      if (current == null) {
        _edges[edge.id] = edge;
        if (edge.selected.value) edgeSelectionChanged = true;
      } else {
        if (identical(current, edge) || _sameEdgeContent(current, edge)) {
          continue;
        }
        _installEdge(current, edge);
      }
      changed = true;
    }

    if (!changed) return;
    _syncConnection();
    if (!setEquals(selected, _selection.value)) {
      _selection.value = Set.unmodifiable(selected);
    }
    if (edgeSelectionChanged) _bumpEdgeSelection();
    _bumpStructure();
  }

  void _syncDrag() {
    final drag = _nodeDrag;
    if (drag == null) return;
    if (!_nodes.containsKey(drag.sourceId)) {
      cancelNodeDrag();
      return;
    }
    _dragStartPositions.removeWhere((id, _) => !_nodes.containsKey(id));
    _dragAnchors.removeWhere((id, _) => !_nodes.containsKey(id));
    if (_dragStartPositions.length != _draggingNodeIds.value.length) {
      _draggingNodeIds.value = Set.unmodifiable(_dragStartPositions.keys);
    }
  }

  void _syncConnection() {
    final pending = _pendingConnection.value;
    if (pending == null) return;
    final source = _nodes[pending.sourceNodeId];
    final port = source == null
        ? null
        : portById(source, pending.sourcePort.id);
    if (port == null || port.kind != pending.sourcePort.kind) {
      endConnection();
      return;
    }
    final target = _nodes[pending.targetNodeId];
    final targetPort = target == null || !pending.hasTarget
        ? null
        : portById(target, pending.targetPort!.id);
    final compatible = targetPort != null && targetPort.kind != port.kind;
    _pendingConnection.value = PendingConnection(
      sourceNodeId: pending.sourceNodeId,
      sourcePort: port,
      point: pending.point,
      targetNodeId: compatible ? pending.targetNodeId : null,
      targetPort: compatible ? targetPort : null,
    );
  }

  // ---------------------------------------------------------------------------
  // Nodes
  // ---------------------------------------------------------------------------

  /// Adds [node]. Ignored if a node with the same id already exists.
  void addNode(FlowNode<T> node) {
    if (_nodes.containsKey(node.id)) return;
    _nodes[node.id] = node;
    if (node.selected.value) {
      _applySelection(<String>{..._selection.value, node.id});
    }
    _bumpStructure();
  }

  /// Replaces the immutable content of an existing node without disturbing
  /// controller-owned interaction state. Selection, z-order, measured size,
  /// an active move, drag membership, and incident edges all survive.
  ///
  /// Returns `false` when [node.id] is not present. The caller remains
  /// responsible for disposing any resources held by the old node's generic
  /// [FlowNode.data] value; this controller only owns [FlowNode.dispose].
  bool replaceNode(FlowNode<T> node) {
    final existing = _nodes[node.id];
    if (existing == null) return false;
    if (identical(existing, node)) return true;
    _installNode(existing, node);
    if (_dragStartPositions.containsKey(node.id)) {
      // Re-anchor an in-flight drag so the caller-supplied position wins and
      // the drag continues from it instead of reverting on the next event.
      _dragAnchors[node.id] = node.position.value.translate(
        _dragRawOffset * -1,
      );
    }
    _bumpStructure();
    return true;
  }

  void _installNode(FlowNode<T> existing, FlowNode<T> node) {
    node.selected.value = existing.selected.value;
    node.measuredSize.value = existing.measuredSize.value;
    node.zIndex.value = existing.zIndex.value;
    _nodes[node.id] = node;
    existing.dispose();
  }

  /// Updates application data while preserving the node's geometry, ports,
  /// selection, stacking order, lock state, and incident edges.
  ///
  /// Returns `false` without calling [update] if [id] does not exist. The
  /// synchronous updater must return a new data value without mutating the
  /// controller or the previous payload. Errors propagate before replacement.
  ///
  /// Uses [replaceNode], so the old node's notifiers are disposed. Resources
  /// held by the old application data remain the caller's responsibility.
  bool updateNodeData(String id, T Function(T current) update) {
    final node = _nodes[id];
    if (node == null) return false;
    final data = update(node.data);
    return replaceNode(
      FlowNode<T>(
        id: node.id,
        type: node.type,
        data: data,
        position: node.position.value,
        ports: node.ports,
        locked: node.locked,
      ),
    );
  }

  /// Removes the node with [id] and every edge incident to it. Removing a
  /// dragged node cancels the drag for the rest of the group too.
  void removeNode(String id) {
    final node = _nodes.remove(id);
    if (node == null) return;

    _edges.removeWhere((_, edge) {
      final incident = edge.sourceNodeId == id || edge.targetNodeId == id;
      if (incident) edge.dispose();
      return incident;
    });

    _activeMove.remove(id);
    if (_dragStartPositions.containsKey(id)) cancelNodeDrag();
    if (_selection.value.contains(id)) {
      final next = <String>{..._selection.value}..remove(id);
      _selection.value = Set<String>.unmodifiable(next);
    }
    node.dispose();
    _bumpStructure();
  }

  /// Returns the node with [id], or `null`.
  FlowNode<T>? getNode(String id) => _nodes[id];

  /// All nodes in ascending z-order (render order), insertion order as the
  /// stable tie-breaker.
  List<FlowNode<T>> get nodes {
    final entries = _nodes.values.toList(growable: false);
    final indexed = <(int, FlowNode<T>)>[
      for (var i = 0; i < entries.length; i++) (i, entries[i]),
    ];
    indexed.sort((a, b) {
      final byZ = a.$2.zIndex.value.compareTo(b.$2.zIndex.value);
      return byZ != 0 ? byZ : a.$1.compareTo(b.$1);
    });
    return <FlowNode<T>>[for (final e in indexed) e.$2];
  }

  /// Moves the node with [id] by [delta]. If the node is part of the current
  /// selection, the whole selection moves together. Live drag is free-form
  /// except for alignment snapping (when [snapGuidesEnabled]); grid snapping
  /// is applied only on [commitMove]. Locked nodes are skipped.
  ///
  /// During a drag session (between [beginNodeDrag] and
  /// [endNodeDrag]/[cancelNodeDrag]) the deltas accumulate into a raw,
  /// unsnapped offset and each position is recomputed from its drag-start
  /// snapshot, so alignment snapping is a pure function of where the pointer
  /// actually is: a guide releases as soon as the raw position travels past
  /// [snapGuideThreshold], and the node never drifts away from the cursor.
  /// Session caveats: the moving set is the one captured at [beginNodeDrag]
  /// (later selection changes don't join or leave mid-drag), [id] only routes
  /// the call (every dragged node moves by [delta] — don't loop over a
  /// selection), and direct writes to [FlowNode.position] on a dragged node
  /// are overwritten by the next event ([replaceNode] and [commitMove]
  /// re-anchor the session and therefore do compose).
  void moveNodeBy(String id, GraphOffset delta) {
    if (_dragStartPositions.containsKey(id)) {
      _moveDragSession(delta);
      return;
    }

    final node = _nodes[id];
    if (node == null) return;

    final ids = _selection.value.contains(id) ? _selection.value : <String>{id};
    final moving = <FlowNode<T>>[
      for (final nid in ids)
        if (_nodes[nid] case final FlowNode<T> n when !n.locked) n,
    ];
    if (moving.isEmpty) return;

    var applied = delta;
    // Alignment detection is skipped for large selections — the guides are a
    // precision affordance, not a bulk-layout tool — and against locked-in
    // O(moving × others) cost.
    if (snapGuidesEnabled && moving.length <= 10) {
      var union = moving.first.bounds.translate(delta);
      for (final n in moving.skip(1)) {
        union = union.expandToInclude(n.bounds.translate(delta));
      }
      final movingIds = {for (final n in moving) n.id};
      final result = resolveAlignmentSnap(
        movingBounds: union,
        delta: delta,
        others: [
          for (final n in _nodes.values)
            if (!movingIds.contains(n.id)) n.bounds,
        ],
        threshold: _effectiveSnapThreshold,
      );
      applied = result.delta;
      if (!_sameGuides(_activeGuides.value, result.guides)) {
        _activeGuides.value = List.unmodifiable(result.guides);
      }
    } else {
      _clearGuides();
    }

    for (final n in moving) {
      n.position.value = n.position.value.translate(applied);
      _activeMove.add(n.id);
    }
  }

  // The drag-session path of [moveNodeBy]: positions come from
  // start + rawOffset (+ alignment adjustment), never from the previous —
  // possibly snapped — position, so a step the snap cancels is retried from
  // the pointer's true location on the next event instead of compounding into
  // a pin that only a fast flick can break.
  void _moveDragSession(GraphOffset delta) {
    _dragRawOffset = _dragRawOffset + delta;

    final moving = <(FlowNode<T>, GraphPosition)>[];
    for (final entry in _dragStartPositions.entries) {
      final n = _nodes[entry.key];
      if (n == null) continue;
      if (n.locked) {
        // Keep a node locked mid-drag anchored where it stopped, so it does
        // not teleport by the travel it sat out if it unlocks mid-drag.
        _dragAnchors[entry.key] = n.position.value.translate(
          _dragRawOffset * -1,
        );
        continue;
      }
      final anchor = _dragAnchors[entry.key] ?? entry.value;
      moving.add((n, anchor.translate(_dragRawOffset)));
    }
    if (moving.isEmpty) {
      _clearGuides();
      return;
    }

    var adjust = GraphOffset.zero;
    // Same large-selection guard as the non-session path above.
    if (snapGuidesEnabled && moving.length <= 10) {
      var union = moving.first.$1.boundsAt(moving.first.$2);
      for (final (n, raw) in moving.skip(1)) {
        union = union.expandToInclude(n.boundsAt(raw));
      }
      final movingIds = {for (final (n, _) in moving) n.id};
      final result = resolveAlignmentSnap(
        movingBounds: union,
        delta: GraphOffset.zero,
        others: [
          for (final n in _nodes.values)
            if (!movingIds.contains(n.id)) n.bounds,
        ],
        threshold: _effectiveSnapThreshold,
      );
      adjust = result.delta;
      if (!_sameGuides(_activeGuides.value, result.guides)) {
        _activeGuides.value = List.unmodifiable(result.guides);
      }
    } else {
      // Snapping skipped (disabled mid-drag or large selection): drop any
      // guides left over from an earlier event so a stale guide neither keeps
      // painting nor makes [commitMove] skip the grid.
      _clearGuides();
    }

    for (final (n, raw) in moving) {
      n.position.value = raw.translate(adjust);
      _activeMove.add(n.id);
    }
  }

  // [snapGuideThreshold] is screen pixels; alignment matching happens in
  // graph units, so convert at the current zoom. The zoom floor guards the
  // division against a zero/negative zoom smuggled in via [setViewport].
  double get _effectiveSnapThreshold =>
      snapGuideThreshold / math.max(_viewport.value.zoom, minZoom);

  void _clearGuides() {
    if (_activeGuides.value.isNotEmpty) _activeGuides.value = const [];
  }

  /// Snaps every node moved since the last commit to [snapGrid] and fires
  /// [onMoveCommitted] with their final positions. When alignment guides are
  /// active at commit time the aligned positions win over the grid (grid
  /// snapping would break the just-established alignment by up to half a
  /// grid cell). A drag session in flight is re-anchored to the committed
  /// positions, so a mid-drag commit sticks instead of being undone by the
  /// next pointer event.
  void commitMove() {
    final committed = _commitPositions();
    if (committed.isNotEmpty) onMoveCommitted?.call(committed);
  }

  Map<String, GraphPosition> _commitPositions() {
    final aligned = _activeGuides.value.isNotEmpty;
    if (aligned) _activeGuides.value = const [];
    if (_activeMove.isEmpty) return const {};
    final committed = <String, GraphPosition>{};
    for (final id in _activeMove) {
      final n = _nodes[id];
      if (n == null) continue;
      final start = _dragStartPositions[id];
      if (start != null) {
        // Returning to the origin must not pull the node onto a guide or
        // grid line. The live position may already include a guide offset.
        final anchor = _dragAnchors[id] ?? start;
        if (aligned && anchor.translate(_dragRawOffset) == start) {
          n.position.value = start;
        }
        if (n.position.value == start) continue;
      }
      final snapped = aligned ? n.position.value : _snap(n.position.value);
      n.position.value = snapped;
      if (snapped != start) committed[id] = snapped;
    }
    _activeMove.clear();
    if (_dragStartPositions.isNotEmpty) {
      for (final id in _dragStartPositions.keys) {
        final n = _nodes[id];
        if (n != null) _dragStartPositions[id] = n.position.value;
      }
      _dragAnchors.clear();
      _dragRawOffset = GraphOffset.zero;
    }
    return committed;
  }

  static bool _sameGuides(
    List<FlowAlignmentGuide> a,
    List<FlowAlignmentGuide> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i += 1) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Selects [id] (if needed), raises it to the top, and enters
  /// [FlowInteractionMode.draggingNode]. Preserves a multi-selection the node
  /// already belongs to.
  void beginNodeDrag(String id) {
    final node = _nodes[id];
    if (node == null || node.locked) return;
    clearEdgeSelection();
    if (!_selection.value.contains(id)) {
      _applySelection(<String>{id});
    }
    _bringToFront(id);
    final moving = <String>{
      for (final nid in _selection.value)
        if (_nodes[nid]?.locked == false) nid,
    };
    _nodeDrag = _NodeDrag(id);
    _dragAnchors.clear();
    _dragStartPositions
      ..clear()
      ..addEntries([
        for (final nid in moving)
          if (_nodes[nid] case final FlowNode<T> n)
            MapEntry(nid, n.position.value),
      ]);
    _dragRawOffset = GraphOffset.zero;
    _draggingNodeIds.value = Set<String>.unmodifiable(moving);
    _mode.value = FlowInteractionMode.draggingNode;
  }

  /// Commits the in-flight drag and returns to [FlowInteractionMode.idle]
  /// before [onMoveCommitted] so the app can [sync] corrected positions.
  void endNodeDrag() {
    final Map<String, GraphPosition> committed;
    try {
      committed = _commitPositions();
    } finally {
      _clearNodeDrag();
    }
    if (committed.isNotEmpty) onMoveCommitted?.call(committed);
  }

  /// Aborts the in-flight drag, restoring every dragged node to its position
  /// at [beginNodeDrag] (nothing is committed). Wired to the gesture's cancel
  /// callback so a system takeover mid-drag doesn't strand the session.
  ///
  /// No-op when no drag session is active — a recognizer can be cancelled
  /// without ever starting a drag, and that must not disturb another
  /// in-flight gesture's [mode].
  void cancelNodeDrag() {
    if (_dragStartPositions.isEmpty) return;
    for (final entry in _dragStartPositions.entries) {
      _activeMove.remove(entry.key);
      _nodes[entry.key]?.position.value = entry.value;
    }
    _clearNodeDrag();
  }

  void _clearNodeDrag() {
    _nodeDrag = null;
    _dragStartPositions.clear();
    _dragAnchors.clear();
    _dragRawOffset = GraphOffset.zero;
    _clearGuides();
    if (_draggingNodeIds.value.isNotEmpty) {
      _draggingNodeIds.value = const <String>{};
    }
    if (_mode.value == FlowInteractionMode.draggingNode) {
      _mode.value = FlowInteractionMode.idle;
    }
  }

  GraphPosition _snap(GraphPosition p) {
    if (snapGrid <= 0) return p;
    return GraphPosition.fromXY(
      (p.dx / snapGrid).round() * snapGrid,
      (p.dy / snapGrid).round() * snapGrid,
    );
  }

  void _bringToFront(String id) {
    final node = _nodes[id];
    if (node == null) return;
    var maxZ = node.zIndex.value;
    var othersMax = 0;
    for (final n in _nodes.values) {
      if (identical(n, node)) continue;
      othersMax = math.max(othersMax, n.zIndex.value);
    }
    maxZ = math.max(maxZ, othersMax);
    // Already strictly on top: nothing to do.
    if (node.zIndex.value > othersMax) return;
    node.zIndex.value = maxZ + 1;
    _bumpStructure();
  }

  // ---------------------------------------------------------------------------
  // Edges
  // ---------------------------------------------------------------------------

  /// Adds [edge]. Ignored if an edge with the same id already exists.
  void addEdge(FlowEdge<E> edge) {
    if (_edges.containsKey(edge.id)) return;
    _edges[edge.id] = edge;
    _bumpStructure();
  }

  /// Replaces an edge by id, preserving selection and insertion order.
  /// All other fields, including the app-owned accent, come from [edge].
  /// Returns `false` for an unknown id. The controller disposes the old edge.
  /// The caller retains ownership of its data.
  bool replaceEdge(FlowEdge<E> edge) {
    final existing = _edges[edge.id];
    if (existing == null) return false;
    if (identical(existing, edge)) return true;
    _installEdge(existing, edge);
    _bumpStructure();
    return true;
  }

  void _installEdge(FlowEdge<E> existing, FlowEdge<E> edge) {
    edge.selected.value = existing.selected.value;
    _edges[edge.id] = edge;
    existing.dispose();
  }

  /// Removes the edge with [id].
  void removeEdge(String id) {
    final edge = _edges.remove(id);
    if (edge == null) return;
    edge.dispose();
    _bumpStructure();
  }

  /// All edges in insertion order.
  List<FlowEdge<E>> get edges => _edges.values.toList(growable: false);

  /// Edges incident to [nodeId] (as source or target).
  List<FlowEdge<E>> edgesForNode(String nodeId) => <FlowEdge<E>>[
    for (final e in _edges.values)
      if (e.sourceNodeId == nodeId || e.targetNodeId == nodeId) e,
  ];

  /// Returns the edge with [id], or `null`.
  FlowEdge<E>? getEdge(String id) => _edges[id];

  /// Whether an edge already connects the given source/target port pair,
  /// regardless of id. Used to dedupe drag-to-connect requests.
  bool connectionExists(
    String sourceNodeId,
    String sourcePortId,
    String targetNodeId,
    String targetPortId,
  ) {
    for (final e in _edges.values) {
      if (e.sourceNodeId == sourceNodeId &&
          e.sourcePortId == sourcePortId &&
          e.targetNodeId == targetNodeId &&
          e.targetPortId == targetPortId) {
        return true;
      }
    }
    return false;
  }

  /// Selects the edge with [id]. When [additive] is `false` (the default) every
  /// other edge is deselected; when `true` the edge is added to the current
  /// edge selection. Unknown ids are ignored.
  void selectEdge(String id, {bool additive = false}) {
    final edge = _edges[id];
    if (edge == null) return;
    if (!additive) {
      for (final e in _edges.values) {
        if (!identical(e, edge) && e.selected.value) e.selected.value = false;
      }
    }
    edge.selected.value = true;
    _bumpEdgeSelection();
  }

  /// Deselects every edge.
  void clearEdgeSelection() {
    var changed = false;
    for (final e in _edges.values) {
      if (e.selected.value) {
        e.selected.value = false;
        changed = true;
      }
    }
    if (changed) _bumpEdgeSelection();
  }

  void _bumpEdgeSelection() {
    _edgeSelectionVersion.value++;
  }

  /// Sets the accent color of the edge with [id], or clears it with `null`.
  ///
  /// The accent is an app-owned highlight channel (a traversed path, a failing
  /// branch) that leaves selection to the user: an accented edge paints in
  /// [accent], a selected edge still paints selected. Unknown ids are ignored,
  /// and re-setting the color an edge already has does not notify.
  void setEdgeAccent(String id, Color? accent) {
    final edge = _edges[id];
    if (edge == null || edge.accent == accent) return;
    edge.accent = accent;
    _bumpEdgeAccent();
  }

  /// Clears every edge accent. Leaves the edge selection untouched.
  void clearEdgeAccents() {
    var changed = false;
    for (final e in _edges.values) {
      if (e.accent != null) {
        e.accent = null;
        changed = true;
      }
    }
    if (changed) _bumpEdgeAccent();
  }

  void _bumpEdgeAccent() {
    _edgeAccentVersion.value++;
  }

  // ---------------------------------------------------------------------------
  // Connection dragging
  // ---------------------------------------------------------------------------

  /// Begins a drag-to-connect gesture from [port] on [nodeId], with the pointer
  /// currently at [point] (graph coordinates). Enters
  /// [FlowInteractionMode.draggingConnection].
  void beginConnection(String nodeId, FlowPort port, GraphPosition point) {
    _pendingConnection.value = PendingConnection(
      sourceNodeId: nodeId,
      sourcePort: port,
      point: point,
    );
    _mode.value = FlowInteractionMode.draggingConnection;
  }

  /// Updates the in-flight connection's pointer [point] and, optionally, the
  /// compatible target port currently under the pointer. Pass
  /// [targetNodeId]/[targetPort] as `null` to clear the highlight.
  void updateConnection(
    GraphPosition point, {
    String? targetNodeId,
    FlowPort? targetPort,
  }) {
    final current = _pendingConnection.value;
    if (current == null) return;
    _pendingConnection.value = current.copyWith(
      point: point,
      targetNodeId: targetNodeId,
      targetPort: targetPort,
      clearTarget: targetNodeId == null || targetPort == null,
    );
  }

  /// Ends the in-flight connection gesture and returns to
  /// [FlowInteractionMode.idle]. The caller decides whether an edge is created.
  void endConnection() {
    if (_pendingConnection.value != null) _pendingConnection.value = null;
    if (_mode.value == FlowInteractionMode.draggingConnection) {
      _mode.value = FlowInteractionMode.idle;
    }
  }

  // ---------------------------------------------------------------------------
  // Selection
  // ---------------------------------------------------------------------------

  /// Replaces the node selection with [ids], ignoring unknown ids. Selecting
  /// any nodes clears edge selection. When [additive] is `true`, adds the nodes
  /// to the selection and keeps selected edges.
  void select(Iterable<String> ids, {bool additive = false}) {
    final incoming = <String>{
      for (final id in ids)
        if (_nodes.containsKey(id)) id,
    };
    if (!additive && incoming.isNotEmpty) clearEdgeSelection();
    final next = additive
        ? <String>{..._selection.value, ...incoming}
        : incoming;
    _applySelection(next);
  }

  /// Clears node selection. Use [clearEdgeSelection] to clear selected edges.
  void clearSelection() => _applySelection(const <String>{});

  /// Toggles [id] in the selection.
  void toggle(String id) {
    if (!_nodes.containsKey(id)) return;
    final next = <String>{..._selection.value};
    if (!next.remove(id)) next.add(id);
    _applySelection(next);
  }

  /// Selects every node.
  void selectAll() => select(_nodes.keys);

  /// Returns whether [id] is currently selected.
  bool isSelected(String id) => _selection.value.contains(id);

  /// Removes the selected nodes and the selected edges. Deleting a node also
  /// removes its incident edges. Fires [onDeleted] with the removed node ids
  /// (only when at least one node was removed) and [onEdgesDeleted] with every
  /// removed edge id (selected edges plus edges dropped with a deleted node).
  void deleteSelection() {
    final nodeIds = _selection.value.toSet();
    final selectedEdgeIds = <String>{
      for (final e in _edges.values)
        if (e.selected.value) e.id,
    };
    // Capture edges that will vanish with a deleted endpoint node before the
    // nodes (and thus those edges) are removed.
    final incidentEdgeIds = <String>{
      for (final id in nodeIds)
        for (final e in edgesForNode(id)) e.id,
    };
    if (nodeIds.isEmpty && selectedEdgeIds.isEmpty) return;

    for (final id in nodeIds) {
      removeNode(id); // also removes incident edges
    }
    for (final id in selectedEdgeIds) {
      removeEdge(id); // no-op for edges already removed with a node
    }

    if (nodeIds.isNotEmpty) onDeleted?.call(nodeIds);
    final removedEdges = <String>{...incidentEdgeIds, ...selectedEdgeIds};
    if (removedEdges.isNotEmpty) onEdgesDeleted?.call(removedEdges.toList());
  }

  void _applySelection(Set<String> next) {
    final previous = _selection.value;
    for (final id in previous) {
      if (!next.contains(id)) _nodes[id]?.selected.value = false;
    }
    for (final id in next) {
      _nodes[id]?.selected.value = true;
    }
    _selection.value = Set<String>.unmodifiable(next);
  }

  // ---------------------------------------------------------------------------
  // Marquee
  // ---------------------------------------------------------------------------

  /// Begins a marquee anchored at [start] (graph coordinates).
  void beginMarquee(GraphPosition start) {
    clearEdgeSelection();
    _marqueeAnchor = start;
    _mode.value = FlowInteractionMode.marquee;
    _marqueeRect.value = GraphRect.fromLTWH(start.dx, start.dy, 0, 0);
  }

  /// Extends the marquee to [current] and replaces the selection with every
  /// node whose bounds intersect the marquee.
  void updateMarquee(GraphPosition current) {
    final anchor = _marqueeAnchor;
    if (anchor == null) return;
    final rect = GraphRect.fromPoints(anchor, current);
    _marqueeRect.value = rect;
    final hit = <String>{
      for (final node in _nodes.values)
        if (node.bounds.overlaps(rect)) node.id,
    };
    _applySelection(hit);
  }

  /// Ends the marquee, keeping the resulting selection.
  void endMarquee() {
    _marqueeAnchor = null;
    _marqueeRect.value = null;
    _mode.value = FlowInteractionMode.idle;
  }

  // ---------------------------------------------------------------------------
  // Viewport
  // ---------------------------------------------------------------------------

  /// Sets the camera directly. Pan/zoom sync from the canvas flows through here.
  void setViewport(FlowViewport next) {
    final normalized = _normalizeViewport(next, minZoom, maxZoom);
    if (normalized != _viewport.value) _viewport.value = normalized;
  }

  /// Sets the absolute zoom, clamped to `[minZoom, maxZoom]`, keeping
  /// [focalPoint] (default: the screen center) fixed on screen.
  void zoomTo(double zoom, {ScreenPosition? focalPoint, Size? screenSize}) {
    final clamped = zoom.clamp(minZoom, maxZoom);
    final vp = _viewport.value;
    final size = screenSize ?? lastKnownScreenSize;
    final focal =
        focalPoint ??
        (size != null
            ? ScreenPosition.fromXY(size.width / 2, size.height / 2)
            : ScreenPosition.zero);
    final world = vp.toGraph(focal);
    setViewport(
      FlowViewport(
        x: focal.dx - world.dx * clamped,
        y: focal.dy - world.dy * clamped,
        zoom: clamped,
      ),
    );
  }

  /// Zooms in by a factor of 1.2 about the screen center.
  void zoomIn({Size? screenSize}) =>
      zoomTo(_viewport.value.zoom * 1.2, screenSize: screenSize);

  /// Zooms out by a factor of 1.2 about the screen center.
  void zoomOut({Size? screenSize}) =>
      zoomTo(_viewport.value.zoom / 1.2, screenSize: screenSize);

  /// Fits the current node bounds into view immediately. For the initial
  /// fit after node measurement, use `NodeFlow.fitViewOnLoad`.
  ///
  /// [padding] is a fraction of each screen dimension reserved as margin on
  /// each side (0.2 == 20%). The resulting zoom is clamped to
  /// `[minZoom, max(minZoom, min(maxZoom, this.maxZoom))]`, so a requested
  /// [maxZoom] below [minZoom] still fits at [minZoom]. No-op when there are no
  /// nodes or no known screen size.
  void fitView({Size? screenSize, double padding = 0.2, double maxZoom = 1}) {
    final size = screenSize ?? lastKnownScreenSize;
    if (size == null || size.isEmpty) return;
    final bounds = nodesBounds;
    if (bounds == null || bounds.isEmpty) return;

    final availableWidth = size.width * (1 - 2 * padding);
    final availableHeight = size.height * (1 - 2 * padding);
    if (availableWidth <= 0 || availableHeight <= 0) return;

    final scaleX = availableWidth / bounds.width;
    final scaleY = availableHeight / bounds.height;
    if (!maxZoom.isFinite || maxZoom <= 0) {
      throw ArgumentError.value(maxZoom, 'maxZoom', 'must be finite and > 0');
    }
    final upperZoom = math.max(minZoom, math.min(maxZoom, this.maxZoom));
    final zoom = math.min(scaleX, scaleY).clamp(minZoom, upperZoom);

    final center = bounds.center;
    setViewport(
      FlowViewport(
        x: size.width / 2 - center.dx * zoom,
        y: size.height / 2 - center.dy * zoom,
        zoom: zoom,
      ),
    );
  }

  /// Centers the viewport on the node with [id] without changing zoom.
  ///
  /// Uses the mounted canvas's last known size when [screenSize] is omitted.
  /// No-op when the node or a nonempty canvas size is unavailable.
  void centerOnNode(String id, [Size? screenSize]) {
    final size = screenSize ?? lastKnownScreenSize;
    final node = _nodes[id];
    if (node == null || size == null || size.isEmpty) return;
    final center = node.bounds.center;
    final zoom = _viewport.value.zoom;
    setViewport(
      FlowViewport(
        x: size.width / 2 - center.dx * zoom,
        y: size.height / 2 - center.dy * zoom,
        zoom: zoom,
      ),
    );
  }

  /// Converts a screen point to graph coordinates using the current camera.
  GraphPosition screenToGraph(ScreenPosition screenPoint) =>
      _viewport.value.toGraph(screenPoint);

  /// Converts a graph point to screen coordinates using the current camera.
  ScreenPosition graphToScreen(GraphPosition graphPoint) =>
      _viewport.value.toScreen(graphPoint);

  /// The union of every node's bounds, or `null` when there are no nodes.
  GraphRect? get nodesBounds {
    if (_nodes.isEmpty) return null;
    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = double.negativeInfinity;
    var maxY = double.negativeInfinity;
    for (final node in _nodes.values) {
      final b = node.bounds;
      minX = math.min(minX, b.left);
      minY = math.min(minY, b.top);
      maxX = math.max(maxX, b.right);
      maxY = math.max(maxY, b.bottom);
    }
    if (minX == double.infinity) return null;
    return GraphRect.fromLTWH(minX, minY, maxX - minX, maxY - minY);
  }

  // ---------------------------------------------------------------------------
  // Lifecycle
  // ---------------------------------------------------------------------------

  void _bumpStructure() {
    _structureVersion.value++;
    notifyListeners();
  }

  @override
  void dispose() {
    // A canvas detached this frame may still have a deferred cancellation.
    _dragStartPositions.clear();
    _dragAnchors.clear();
    for (final node in _nodes.values) {
      node.dispose();
    }
    for (final edge in _edges.values) {
      edge.dispose();
    }
    _nodes.clear();
    _edges.clear();
    _viewport.dispose();
    _structureVersion.dispose();
    _mode.dispose();
    _selection.dispose();
    _marqueeRect.dispose();
    _draggingNodeIds.dispose();
    _edgeSelectionVersion.dispose();
    _edgeAccentVersion.dispose();
    _pendingConnection.dispose();
    _activeGuides.dispose();
    super.dispose();
  }
}

// A sync can shrink a multi-node drag without ending the pointer session.
// Keep its identity separate from the immutable membership snapshots.
final class _NodeDrag {
  _NodeDrag(this.sourceId);
  final String sourceId;
}

extension CanvasDragSession<T, E> on FlowController<T, E> {
  Object? get nodeDragSession => _nodeDrag;
}

Map<String, V> _indexById<V>(
  Iterable<V> values,
  String Function(V) idOf,
  String name,
) {
  final result = <String, V>{};
  for (final value in values) {
    final id = idOf(value);
    if (result.containsKey(id)) {
      throw ArgumentError.value(id, name, 'duplicate id');
    }
    result[id] = value;
  }
  return result;
}

bool _sameNodeContent<T>(FlowNode<T> a, FlowNode<T> b) {
  if (a.type != b.type ||
      a.locked != b.locked ||
      a.data != b.data ||
      a.ports.length != b.ports.length) {
    return false;
  }
  for (var i = 0; i < a.ports.length; i++) {
    final x = a.ports[i];
    final y = b.ports[i];
    if (x.id != y.id ||
        x.kind != y.kind ||
        x.side != y.side ||
        x.visual != y.visual ||
        x.label != y.label ||
        x.accent != y.accent) {
      return false;
    }
  }
  return true;
}

bool _sameEdgeContent<E>(FlowEdge<E> a, FlowEdge<E> b) =>
    a.sourceNodeId == b.sourceNodeId &&
    a.sourcePortId == b.sourcePortId &&
    a.targetNodeId == b.targetNodeId &&
    a.targetPortId == b.targetPortId &&
    a.label == b.label &&
    a.dangling == b.dangling &&
    a.accent == b.accent &&
    a.data == b.data;

// Cache one view per notifier so listeners can subscribe across rebuilds
// without exposing the writable notifier through a downcast.
final class _ControllerNotifier<T> extends ValueNotifier<T> {
  _ControllerNotifier(super.value);

  late final ValueListenable<T> view = _ReadOnlyValue<T>(this);
}

final class _ReadOnlyValue<T> implements ValueListenable<T> {
  const _ReadOnlyValue(this._source);

  final ValueListenable<T> _source;

  @override
  T get value => _source.value;

  @override
  void addListener(VoidCallback listener) => _source.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _source.removeListener(listener);
}
