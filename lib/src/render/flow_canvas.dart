import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../controller/flow_controller.dart';
import '../controller/interaction_state.dart';
import '../edges/edge_style.dart';
import '../models/connection.dart';
import '../models/coordinates.dart';
import '../models/flow_edge.dart';
import '../models/flow_node.dart';
import '../models/flow_port.dart';
import '../models/flow_viewport.dart';
import '../geometry/port_anchor.dart';
import '../controller/alignment_snap.dart';
import '../theme/flow_theme.dart';
import 'connection_preview.dart';
import 'edges_painter.dart';
import 'grid_painter.dart';
import 'marquee.dart';
import 'minimap.dart';
import 'snap_guides_painter.dart';
import 'node_container.dart';
import 'unbounded.dart';

/// A customizable node canvas inspired by React Flow.
///
/// Node visuals are entirely app-defined through [nodeBuilder]; the canvas owns
/// camera (pan/zoom), the dotted grid, node positioning, selection, drag,
/// marquee, edges, and drag-to-connect. State lives on [controller].
///
/// The canvas fills its parent and requires bounded width and height. Use
/// [Expanded] in a bounded [Row] or [Column], or give it a finite [SizedBox].
class NodeFlow<T, E> extends StatefulWidget {
  const NodeFlow({
    super.key,
    required this.controller,
    required this.nodeBuilder,
    this.theme,
    this.fitViewOnLoad = true,
    this.edgeStyle = FlowEdgeStyle.bezier,
    this.animateEdges = true,
    this.minimap = true,
    this.minimapMargin = const EdgeInsets.only(right: 12, bottom: 12),
    this.snapGuides = true,
    this.onConnect,
    this.isValidConnection,
    this.onNodeTap,
    this.onNodeDoubleTap,
    this.onNodeContextMenu,
    this.onPortHover,
  });

  /// The state/behavior hub for this canvas.
  ///
  /// Use one mounted [NodeFlow] per controller. Canvas-local settings such as
  /// the last known screen size and alignment-guide enablement live on the
  /// controller and would otherwise compete across multiple canvases.
  final FlowController<T, E> controller;

  /// Builds the visual for a node. Should have a fixed width and intrinsic
  /// height; the canvas measures and reports the laid-out size.
  final Widget Function(BuildContext context, FlowNode<T> node) nodeBuilder;

  /// The palette the canvas paints with. An explicit value always wins.
  ///
  /// When `null`, the canvas uses the nearest [FlowThemeScope] above it (via
  /// [FlowTheme.of]) and follows that scope's changes, falling back to
  /// [FlowTheme.dark] when there is none.
  final FlowTheme? theme;

  /// Fits each controller once on this canvas, after the first non-empty graph
  /// has been measured. Nodes may arrive after mount. Changing the viewport
  /// before measurement cancels the fit, including a user pan or zoom.
  /// Set this to `false` to keep the controller's initial viewport.
  final bool fitViewOnLoad;

  /// How edges are routed between ports. Defaults to [FlowEdgeStyle.bezier].
  final FlowEdgeStyle edgeStyle;

  /// Whether edges render an animated flowing dash. When `false` they render as
  /// a static dashed line.
  final bool animateEdges;

  /// Whether the bottom-right [Minimap] overlay is mounted. Defaults to `true`.
  final bool minimap;

  /// Offset of the minimap from the canvas's bottom-right corner. Hosts that
  /// float other chrome over the canvas (e.g. an execution-log panel along
  /// the bottom) raise the bottom inset so the minimap stays clear of it.
  final EdgeInsets minimapMargin;

  /// Whether node drags detect alignment against other nodes, softly snapping
  /// and painting dashed guide lines. Defaults to `true`.
  final bool snapGuides;

  /// Called when a drag-to-connect gesture drops on a compatible target port
  /// with a normalized [FlowConnectionRequest]. Accept the request by adding
  /// an edge through the controller. Return early to decline it.
  ///
  /// Duplicate connections never reach this callback. Use [isValidConnection]
  /// to reject candidates during hover and drop.
  final void Function(FlowConnectionRequest request)? onConnect;

  /// Whether a proposed connection is eligible during dragging and dropping.
  ///
  /// The request is normalized from output to input. The canvas checks port
  /// direction, node identity, and duplicate pairs first. Invalid candidates
  /// are not highlighted and do not reach [onConnect]. The predicate must be
  /// synchronous and should not mutate the graph; the canvas checks it again
  /// at drop time. Omit it to allow every otherwise compatible connection.
  /// Programmatic calls to [FlowController.addEdge] do not use this predicate.
  final bool Function(FlowConnectionRequest request)? isValidConnection;

  /// Called after the canvas selects or toggles a node on a primary tap.
  /// Interactive controls inside [nodeBuilder] retain their own gestures.
  final ValueChanged<FlowNode<T>>? onNodeTap;

  /// Called instead of [onNodeTap] after a double tap selects the node.
  /// Selection updates on the first tap. Only [onNodeTap] waits for
  /// Flutter's double-tap interval.
  final ValueChanged<FlowNode<T>>? onNodeDoubleTap;

  /// Called on a secondary click or touch long press with global coordinates.
  /// The canvas does not change selection for this gesture; the app can open
  /// its own context menu or details panel at [globalPosition].
  final void Function(FlowNode<T> node, Offset globalPosition)?
  onNodeContextMenu;

  /// Called when a port handle is hovered (with the anchor) or unhovered (with
  /// `null`), so the app can render hover cards.
  final void Function(FlowPortAnchor? anchor)? onPortHover;

  @override
  State<NodeFlow<T, E>> createState() => _NodeFlowState<T, E>();
}

class _NodeFlowState<T, E> extends State<NodeFlow<T, E>>
    with SingleTickerProviderStateMixin {
  late final TransformationController _transformationController;
  late final AnimationController _dashController;

  final GlobalKey _rootKey = GlobalKey();

  /// Guards the bidirectional viewport <-> transform sync against feedback.
  bool _syncing = false;

  /// Whether a shift key is currently held. While held, the InteractiveViewer's
  /// pan/zoom is suppressed so shift-drag draws a marquee instead of panning.
  final _shiftHeld = ValueNotifier<bool>(false);

  final _activePointers = <int>{};
  int? _childPointer;
  ({int pointer, Offset position})? _canvasDown;
  bool _tapCandidate = false;

  FlowController<T, E> get _controller => widget.controller;

  /// The theme resolved from the nearest [FlowThemeScope] when
  /// [NodeFlow.theme] is null. Recomputed in [didChangeDependencies] so scope
  /// changes re-resolve without touching the paint path.
  FlowTheme? _resolvedTheme;

  FlowTheme get _theme =>
      widget.theme ?? _resolvedTheme ?? const FlowTheme.dark();

  Animation<double> get _dash => widget.animateEdges
      ? _dashController
      : const AlwaysStoppedAnimation<double>(0);

  @override
  void initState() {
    super.initState();
    _transformationController = TransformationController(
      _matrixOf(_controller.viewport.value),
    );
    _dashController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _transformationController.addListener(_onTransformChanged);
    _attachController(_controller);
    HardwareKeyboard.instance.addHandler(_onKeyEvent);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncDashAnimation();
    });
  }

  // Remember completed and cancelled fits across tab switches without
  // keeping detached controllers alive.
  final _initialFitHandled = Expando<bool>();
  ValueNotifier<Size>? _waitingForSize;

  Future<void> _fitAfterLayout(List<FlowNode<T>> nodes) async {
    _stopWaitingForSize();
    final controller = _controller;
    if (!widget.fitViewOnLoad ||
        nodes.isEmpty ||
        _initialFitHandled[controller] == true) {
      return;
    }
    final version = controller.structureVersion.value;
    // NodeContainer publishes sizes in post-frame callbacks, even when a
    // seed already matches. Resume after all reports from this layout.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted ||
        _initialFitHandled[controller] == true ||
        !widget.fitViewOnLoad ||
        !identical(controller, _controller) ||
        controller.structureVersion.value != version ||
        (controller.lastKnownScreenSize?.isEmpty ?? true)) {
      return;
    }

    _stopWaitingForSize();
    for (final node in nodes) {
      if (node.measuredSize.value.isEmpty) {
        // A placeholder may grow without a graph or canvas rebuild.
        _waitingForSize = node.measuredSize..addListener(_retryFit);
        return;
      }
    }
    _initialFitHandled[controller] = true;
    controller.fitView();
  }

  void _retryFit() {
    _fitAfterLayout(_controller.nodes);
  }

  void _stopWaitingForSize() {
    _waitingForSize?.removeListener(_retryFit);
    _waitingForSize = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Resolve the canvas palette from the nearest FlowThemeScope once per
    // dependency change (never in paint()). No scope -> dark defaults.
    _resolvedTheme = widget.theme == null ? FlowTheme.of(context) : null;
  }

  @override
  void didUpdateWidget(covariant NodeFlow<T, E> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _cancelControllerInteraction(oldWidget.controller);
      _detachController(oldWidget.controller);
      _attachController(widget.controller);
      _syncTransformFromController();
      _resetPointer();
      _syncDashAnimation();
    } else {
      _controller.snapGuidesEnabled = widget.snapGuides;
      if (oldWidget.animateEdges != widget.animateEdges) _syncDashAnimation();
    }
    if (oldWidget.theme != widget.theme) {
      _resolvedTheme = widget.theme == null ? FlowTheme.of(context) : null;
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    _shiftHeld.dispose();
    _transformationController.removeListener(_onTransformChanged);
    _cancelControllerInteraction(_controller);
    _detachController(_controller);
    _dashController.dispose();
    _transformationController.dispose();
    super.dispose();
  }

  void _cancelControllerInteraction(FlowController<T, E> controller) {
    switch (controller.mode.value) {
      case FlowInteractionMode.draggingNode:
        // Rollback notifies position and mode listeners. Wait until the tree
        // is unlocked, and leave any newer drag on this controller alone.
        final session = controller.nodeDragSession;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (identical(controller.nodeDragSession, session)) {
            controller.cancelNodeDrag();
          }
        });
      case FlowInteractionMode.draggingConnection:
        controller.endConnection();
      case FlowInteractionMode.marquee:
        controller.endMarquee();
      case FlowInteractionMode.idle:
      case FlowInteractionMode.panning:
        break;
    }
  }

  void _attachController(FlowController<T, E> controller) {
    controller.viewport.addListener(_onViewportChanged);
    controller.structureVersion.addListener(_syncDashAnimation);
    controller.snapGuidesEnabled = widget.snapGuides;
  }

  void _detachController(FlowController<T, E> controller) {
    _stopWaitingForSize();
    controller.viewport.removeListener(_onViewportChanged);
    controller.structureVersion.removeListener(_syncDashAnimation);
  }

  void _syncTransformFromController() {
    _syncing = true;
    try {
      _transformationController.value = _matrixOf(_controller.viewport.value);
    } finally {
      _syncing = false;
    }
  }

  void _syncDashAnimation() {
    final shouldRun = widget.animateEdges && _controller.edges.isNotEmpty;
    if (shouldRun) {
      if (!_dashController.isAnimating) _dashController.repeat();
    } else if (_dashController.isAnimating) {
      _dashController.stop();
    }
  }

  bool _onKeyEvent(KeyEvent event) {
    if (mounted) _shiftHeld.value = HardwareKeyboard.instance.isShiftPressed;
    return false; // Never consume; other handlers still run.
  }

  // The TransformationController is the source of truth during user pan/zoom;
  // public viewport ops write back through the controller's viewport notifier.
  Matrix4 _matrixOf(FlowViewport vp) => Matrix4.identity()
    ..translateByDouble(vp.x, vp.y, 0, 1)
    ..scaleByDouble(vp.zoom, vp.zoom, vp.zoom, 1);

  void _onTransformChanged() {
    if (_syncing) return;
    final matrix = _transformationController.value;
    final translation = matrix.getTranslation();
    final next = FlowViewport(
      x: translation.x,
      y: translation.y,
      zoom: matrix.getMaxScaleOnAxis(),
    );
    if (next == _controller.viewport.value) return;
    _syncing = true;
    try {
      _controller.setViewport(next);
    } finally {
      _syncing = false;
    }
  }

  void _onViewportChanged() {
    // Viewer gestures also change the controller while _syncing is true.
    if (_initialFitHandled[_controller] != true) {
      _initialFitHandled[_controller] = true;
      _stopWaitingForSize();
    }
    if (_syncing) return;
    _syncTransformFromController();
  }

  bool get _shiftPressed {
    final keys = HardwareKeyboard.instance.logicalKeysPressed;
    return keys.contains(LogicalKeyboardKey.shiftLeft) ||
        keys.contains(LogicalKeyboardKey.shiftRight);
  }

  FlowNode<T>? _hitTestNode(GraphPosition point) {
    final ordered = _controller.nodes; // ascending z-order
    for (var i = ordered.length - 1; i >= 0; i--) {
      final node = ordered[i];
      if (node.bounds.contains(point)) return node;
    }
    return null;
  }

  // Hit-test entries receive the down event from child to parent. Let the
  // actual port and minimap hits claim it before the canvas sees it.
  void _claimChildPointer(PointerDownEvent event) {
    _childPointer = event.pointer;
  }

  void _onPointerDown(PointerDownEvent event) {
    final claimed = _childPointer == event.pointer;
    _childPointer = null;
    // Count child hits too. Overlapping presses rule out a canvas tap in
    // either order, even if the first finger stays still throughout a pinch.
    _activePointers.add(event.pointer);
    if (_activePointers.length > 1) {
      _tapCandidate = false;
      return;
    }
    if (claimed || event.buttons != kPrimaryButton) return;
    final graph = _controller.screenToGraph(
      ScreenPosition(event.localPosition),
    );
    if (_hitTestNode(graph) != null) return;
    _canvasDown = (pointer: event.pointer, position: event.localPosition);
    _tapCandidate = true;
    if (_shiftPressed) _controller.beginMarquee(graph);
  }

  void _onPointerMove(PointerMoveEvent event) {
    final down = _canvasDown;
    if (down == null || down.pointer != event.pointer) return;
    if ((event.localPosition - down.position).distance > kTouchSlop) {
      _tapCandidate = false;
    }
    if (_controller.mode.value == FlowInteractionMode.marquee) {
      _controller.updateMarquee(
        _controller.screenToGraph(ScreenPosition(event.localPosition)),
      );
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    _activePointers.remove(event.pointer);
    if (event.pointer != _canvasDown?.pointer) return;
    if (_controller.mode.value == FlowInteractionMode.marquee) {
      _controller.endMarquee();
      _resetPointer();
      return;
    }
    if (_tapCandidate && !_shiftPressed) {
      final edge = _hitTestEdge(event.localPosition);
      _controller.clearSelection();
      if (edge != null) {
        _controller.selectEdge(edge.id);
      } else {
        _controller.clearEdgeSelection();
      }
    }
    _resetPointer();
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _activePointers.remove(event.pointer);
    if (event.pointer != _canvasDown?.pointer) return;
    if (_controller.mode.value == FlowInteractionMode.marquee) {
      _controller.endMarquee();
    }
    _resetPointer();
  }

  void _resetPointer() {
    _canvasDown = null;
    _tapCandidate = false;
  }

  // ---------------------------------------------------------------------------
  // Edge hit-testing
  // ---------------------------------------------------------------------------

  FlowEdge<E>? _hitTestEdge(Offset localScreen) {
    final vp = _controller.viewport.value;
    const tolerance = 3.0 + 6.0; // stroke width + slack, in screen pixels.
    final edges = _controller.edges;
    for (var i = edges.length - 1; i >= 0; i--) {
      final edge = edges[i];
      final geometry = resolveEdgeGeometry(
        _controller,
        edge,
        vp,
        widget.edgeStyle,
      );
      if (geometry == null) continue;
      for (final rect in geometry.hitTestRects(tolerance)) {
        if (rect.contains(localScreen)) return edge;
      }
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Drag-to-connect
  // ---------------------------------------------------------------------------

  Offset _globalToLocal(Offset global) {
    final box = _rootKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return global;
    return box.globalToLocal(global);
  }

  void _onPortDragStart(String nodeId, FlowPort port, Offset globalPosition) {
    final local = _globalToLocal(globalPosition);
    final graph = _controller.screenToGraph(ScreenPosition(local));
    _controller.beginConnection(nodeId, port, graph);
  }

  void _onPortDragUpdate(Offset globalPosition) {
    final pending = _controller.pendingConnection.value;
    if (pending == null) return;
    try {
      final local = _globalToLocal(globalPosition);
      final graph = _controller.screenToGraph(ScreenPosition(local));
      final hit = _hitTestPort(local, pending.sourceNodeId, pending.sourcePort);
      _controller.updateConnection(
        graph,
        targetNodeId: hit?.$1,
        targetPort: hit?.$2,
      );
    } catch (_) {
      _controller.endConnection();
      rethrow;
    }
  }

  void _onPortDragEnd(Offset globalPosition) {
    final pending = _controller.pendingConnection.value;
    if (pending == null) {
      _controller.endConnection();
      return;
    }
    try {
      final local = _globalToLocal(globalPosition);
      final hit = _hitTestPort(local, pending.sourceNodeId, pending.sourcePort);
      if (hit != null) {
        final request = _normalizeRequest(
          pending.sourceNodeId,
          pending.sourcePort,
          hit.$1,
          hit.$2,
        );
        if (request != null) {
          // The canvas never adds the edge: the app owns the model and adds it
          // through the controller when it accepts the request.
          widget.onConnect?.call(request);
        }
      }
    } finally {
      _controller.endConnection();
    }
  }

  void _onPortDragCancel() {
    _controller.endConnection();
  }

  /// Finds the nearest compatible port (opposite kind, different node) whose
  /// screen anchor is within tolerance of [localScreen].
  (String, FlowPort)? _hitTestPort(
    Offset localScreen,
    String sourceNodeId,
    FlowPort sourcePort,
  ) {
    final vp = _controller.viewport.value;
    final maxHandle = _theme.branchHandleSize > _theme.handleSize
        ? _theme.branchHandleSize
        : _theme.handleSize;
    final tolerance = maxHandle * vp.zoom / 2 + 10;

    (String, FlowPort)? best;
    var bestDistance = double.infinity;
    final ordered = _controller.nodes;
    for (var i = ordered.length - 1; i >= 0; i--) {
      final node = ordered[i];
      if (node.id == sourceNodeId) continue; // no self-connections
      for (final port in node.ports) {
        if (port.kind == sourcePort.kind) continue; // need opposite kind
        final anchorScreen = vp.toScreen(portAnchor(node, port)).offset;
        final distance = (anchorScreen - localScreen).distance;
        if (distance <= tolerance && distance < bestDistance) {
          bestDistance = distance;
          best = (node.id, port);
        }
      }
    }
    if (best == null) return null;
    return _allowsConnection(sourceNodeId, sourcePort, best.$1, best.$2)
        ? best
        : null;
  }

  bool _allowsConnection(
    String sourceNodeId,
    FlowPort sourcePort,
    String targetNodeId,
    FlowPort targetPort,
  ) {
    final request = _normalizeRequest(
      sourceNodeId,
      sourcePort,
      targetNodeId,
      targetPort,
    );
    if (request == null ||
        _controller.connectionExists(
          request.sourceNodeId,
          request.sourcePortId,
          request.targetNodeId,
          request.targetPortId,
        )) {
      return false;
    }
    return widget.isValidConnection?.call(request) ?? true;
  }

  /// Normalizes a dropped port pair so the output side becomes the source.
  /// Returns `null` when the two ports are not input/output complementary.
  FlowConnectionRequest? _normalizeRequest(
    String aNode,
    FlowPort aPort,
    String bNode,
    FlowPort bPort,
  ) {
    if (aPort.kind == bPort.kind) return null;
    final aIsOutput = aPort.kind == PortKind.output;
    final outNode = aIsOutput ? aNode : bNode;
    final outPort = aIsOutput ? aPort : bPort;
    final inNode = aIsOutput ? bNode : aNode;
    final inPort = aIsOutput ? bPort : aPort;
    return FlowConnectionRequest(
      sourceNodeId: outNode,
      sourcePortId: outPort.id,
      targetNodeId: inNode,
      targetPortId: inPort.id,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ConstraintsTransformBox(
      constraintsTransform: _viewportConstraints,
      child: RepaintBoundary(child: _buildCanvas()),
    );
  }

  // Tight bounds isolate relayout under loose parents. Leave an unbounded
  // axis loose so LayoutBuilder can report the problem before expansion.
  static BoxConstraints _viewportConstraints(BoxConstraints constraints) =>
      BoxConstraints.tightForFinite(
        width: constraints.maxWidth,
        height: constraints.maxHeight,
      );

  Widget _buildCanvas() {
    final theme = _theme;
    return LayoutBuilder(
      builder: (context, constraints) {
        assert(
          constraints.hasBoundedWidth && constraints.hasBoundedHeight,
          'NodeFlow requires bounded width and height. Use Expanded in a '
          'bounded Row or Column, or wrap NodeFlow in a finite SizedBox.',
        );
        final size = constraints.biggest;
        _controller.lastKnownScreenSize = size;

        return Listener(
          key: _rootKey,
          behavior: HitTestBehavior.translucent,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerCancel,
          child: ClipRect(
            child: ColoredBox(
              color: theme.background,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  // Grid: screen space, behind everything.
                  RepaintBoundary(
                    child: ValueListenableBuilder<FlowViewport>(
                      valueListenable: _controller.viewport,
                      builder: (context, viewport, _) => CustomPaint(
                        painter: GridPainter(viewport: viewport, theme: theme),
                        size: Size.infinite,
                      ),
                    ),
                  ),

                  // Edges: screen space, behind the nodes.
                  IgnorePointer(
                    child: EdgesLayer<T, E>(
                      controller: _controller,
                      theme: theme,
                      style: widget.edgeStyle,
                      dash: _dash,
                    ),
                  ),

                  // Node layer: transformed by the InteractiveViewer.
                  ListenableBuilder(
                    listenable: Listenable.merge([
                      _controller.mode,
                      _shiftHeld,
                    ]),
                    builder: (context, child) {
                      final mode = _controller.mode.value;
                      final interactive =
                          !_shiftHeld.value &&
                          (mode == FlowInteractionMode.idle ||
                              mode == FlowInteractionMode.panning);
                      return InteractiveViewer(
                        transformationController: _transformationController,
                        constrained: false,
                        boundaryMargin: const EdgeInsets.all(double.infinity),
                        minScale: _controller.minZoom,
                        maxScale: _controller.maxZoom,
                        trackpadScrollCausesScale: true,
                        panEnabled: interactive,
                        scaleEnabled: interactive,
                        child: child!,
                      );
                    },
                    child: UnboundedSizedBox(
                      width: size.width,
                      height: size.height,
                      child: _NodeLayer<T, E>(
                        controller: _controller,
                        theme: theme,
                        nodeBuilder: widget.nodeBuilder,
                        onNodesBuilt: _fitAfterLayout,
                        onNodeTap: widget.onNodeTap,
                        onNodeDoubleTap: widget.onNodeDoubleTap,
                        onNodeContextMenu: widget.onNodeContextMenu,
                        onPortHover: widget.onPortHover,
                        onPortPointerDown: _claimChildPointer,
                        onPortDragStart: _onPortDragStart,
                        onPortDragUpdate: _onPortDragUpdate,
                        onPortDragEnd: _onPortDragEnd,
                        onPortDragCancel: _onPortDragCancel,
                      ),
                    ),
                  ),

                  // Drag-to-connect preview: screen space, above the nodes.
                  IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: ConnectionPreviewPainter<T, E>(
                          controller: _controller,
                          theme: theme,
                          repaint: Listenable.merge(<Listenable>[
                            _controller.pendingConnection,
                            _controller.viewport,
                          ]),
                        ),
                        size: Size.infinite,
                      ),
                    ),
                  ),

                  // Marquee: screen space, above content, non-interactive.
                  IgnorePointer(
                    child: RepaintBoundary(
                      child: ValueListenableBuilder<GraphRect?>(
                        valueListenable: _controller.marqueeRect,
                        builder: (context, rect, _) =>
                            ValueListenableBuilder<FlowViewport>(
                              valueListenable: _controller.viewport,
                              builder: (context, viewport, _) => CustomPaint(
                                painter: MarqueePainter(
                                  rect: rect,
                                  viewport: viewport,
                                  theme: theme,
                                ),
                                size: Size.infinite,
                              ),
                            ),
                      ),
                    ),
                  ),

                  // Alignment guides: screen space, non-interactive; painted
                  // only while a drag has active alignments.
                  if (widget.snapGuides)
                    IgnorePointer(
                      child: RepaintBoundary(
                        child: ValueListenableBuilder<List<FlowAlignmentGuide>>(
                          valueListenable: _controller.activeGuides,
                          builder: (context, guides, _) =>
                              ValueListenableBuilder<FlowViewport>(
                                valueListenable: _controller.viewport,
                                builder: (context, viewport, _) => CustomPaint(
                                  painter: SnapGuidesPainter(
                                    guides: guides,
                                    viewport: viewport,
                                    theme: theme,
                                  ),
                                  size: Size.infinite,
                                ),
                              ),
                        ),
                      ),
                    ),

                  // Minimap: screen space, bottom-right, interactive (pans).
                  if (widget.minimap)
                    Positioned(
                      right: widget.minimapMargin.right,
                      bottom: widget.minimapMargin.bottom,
                      child: Listener(
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: _claimChildPointer,
                        child: Minimap<T, E>(
                          controller: _controller,
                          theme: theme,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The set of node widgets, rebuilt only when the graph structure changes.
class _NodeLayer<T, E> extends StatelessWidget {
  const _NodeLayer({
    required this.controller,
    required this.theme,
    required this.nodeBuilder,
    required this.onNodesBuilt,
    required this.onPortPointerDown,
    required this.onPortDragStart,
    required this.onPortDragUpdate,
    required this.onPortDragEnd,
    required this.onPortDragCancel,
    this.onNodeTap,
    this.onNodeDoubleTap,
    this.onNodeContextMenu,
    this.onPortHover,
  });

  final FlowController<T, E> controller;
  final FlowTheme theme;
  final ValueChanged<List<FlowNode<T>>> onNodesBuilt;
  final Widget Function(BuildContext context, FlowNode<T> node) nodeBuilder;
  final void Function(FlowPortAnchor? anchor)? onPortHover;
  final ValueChanged<FlowNode<T>>? onNodeTap;
  final ValueChanged<FlowNode<T>>? onNodeDoubleTap;
  final void Function(FlowNode<T> node, Offset globalPosition)?
  onNodeContextMenu;
  final PointerDownEventListener onPortPointerDown;
  final void Function(String nodeId, FlowPort port, Offset globalPosition)
  onPortDragStart;
  final void Function(Offset globalPosition) onPortDragUpdate;
  final void Function(Offset globalPosition) onPortDragEnd;
  final VoidCallback onPortDragCancel;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<PendingConnection?>(
      valueListenable: controller.pendingConnection,
      builder: (context, pending, child) =>
          PortHighlights(pending: pending, child: child!),
      child: _buildNodes(),
    );
  }

  Widget _buildNodes() {
    return ValueListenableBuilder<int>(
      valueListenable: controller.structureVersion,
      builder: (context, _, _) {
        final nodes = controller.nodes; // ascending z-order
        onNodesBuilt(nodes);
        return UnboundedStack(
          clipBehavior: Clip.none,
          children: <Widget>[
            for (final node in nodes)
              NodeContainer<T, E>(
                key: ValueKey<String>(node.id),
                node: node,
                controller: controller,
                theme: theme,
                onPortHover: onPortHover,
                onNodeTap: onNodeTap,
                onNodeDoubleTap: onNodeDoubleTap,
                onNodeContextMenu: onNodeContextMenu,
                onPortPointerDown: onPortPointerDown,
                onPortDragStart: onPortDragStart,
                onPortDragUpdate: onPortDragUpdate,
                onPortDragEnd: onPortDragEnd,
                onPortDragCancel: onPortDragCancel,
                child: nodeBuilder(context, node),
              ),
          ],
        );
      },
    );
  }
}
