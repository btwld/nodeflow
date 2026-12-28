import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../controller/flow_controller.dart';
import '../geometry/port_anchor.dart';
import '../interaction/non_trackpad_pan_gesture_recognizer.dart';
import '../models/connection.dart';
import '../models/coordinates.dart';
import '../models/flow_node.dart';
import '../models/flow_port.dart';
import '../theme/flow_theme.dart';
import 'port_handle.dart';
import 'unbounded.dart';

/// Hosts a single node's builder output at the node's graph position, with its
/// port handles stacked over the node edges.
///
/// Responsibilities:
/// - Positions the node via a [Positioned] driven by [FlowNode.position].
/// - Reports the child's laid-out size back into [FlowNode.measuredSize].
/// - Handles tap (select / additive-select) and mouse/touch drag (move the
///   selection, snapping on release). Trackpad pans bubble to the canvas'
///   [InteractiveViewer] via [NonTrackpadPanGestureRecognizer].
/// - Renders a [PortHandle] per port, reporting hover and starting
///   drag-to-connect gestures through the canvas callbacks.
///
/// This widget lives inside the canvas' transformed subtree, so pointer deltas
/// it receives are already in graph coordinates (no zoom division needed).
class NodeContainer<T, E> extends StatefulWidget {
  const NodeContainer({
    super.key,
    required this.node,
    required this.controller,
    required this.theme,
    required this.child,
    required this.onPortPointerDown,
    required this.onPortDragStart,
    required this.onPortDragUpdate,
    required this.onPortDragEnd,
    required this.onPortDragCancel,
    this.onPortHover,
    this.onNodeTap,
    this.onNodeDoubleTap,
    this.onNodeContextMenu,
  });

  final FlowNode<T> node;
  final FlowController<T, E> controller;
  final FlowTheme theme;

  /// The app-built visual for this node (fixed width, intrinsic height).
  final Widget child;

  /// Reports port hover/exit to the app so it can render hover cards.
  final void Function(FlowPortAnchor? anchor)? onPortHover;

  /// Called after a primary tap updates selection.
  final ValueChanged<FlowNode<T>>? onNodeTap;

  /// Called for a double tap instead of [onNodeTap].
  final ValueChanged<FlowNode<T>>? onNodeDoubleTap;

  /// Called for a secondary click or touch long press.
  final void Function(FlowNode<T> node, Offset globalPosition)?
  onNodeContextMenu;

  /// Claims the handle hit before the canvas processes the same down event.
  final PointerDownEventListener onPortPointerDown;

  /// Called when a connection drag begins from a port on this node.
  final void Function(String nodeId, FlowPort port, Offset globalPosition)
  onPortDragStart;

  /// Called on each connection-drag move.
  final void Function(Offset globalPosition) onPortDragUpdate;

  /// Called when the connection drag ends.
  final void Function(Offset globalPosition) onPortDragEnd;

  /// Called when the connection drag is cancelled.
  final VoidCallback onPortDragCancel;

  @override
  State<NodeContainer<T, E>> createState() => _NodeContainerState<T, E>();
}

class _NodeContainerState<T, E> extends State<NodeContainer<T, E>> {
  bool _additiveAtDown = false;
  Timer? _singleTapTimer;
  Offset? _firstTapPosition;
  bool _firstTapAdditive = false;
  Offset? _pointerDownPosition;
  bool _mousePanMayBeDoubleTap = false;
  // Each beginNodeDrag publishes a fresh set, even for the same selection.
  // Ignore late recognizer callbacks once that session has been cancelled.
  Set<String>? _dragSession;
  bool get _ownsDrag =>
      identical(_dragSession, controller.draggingNodeIds.value);

  FlowNode<T> get node => widget.node;
  FlowController<T, E> get controller => widget.controller;
  FlowTheme get theme => widget.theme;
  Widget get child => widget.child;
  ValueChanged<FlowNode<T>>? get onNodeTap => widget.onNodeTap;
  ValueChanged<FlowNode<T>>? get onNodeDoubleTap => widget.onNodeDoubleTap;
  void Function(FlowNode<T>, Offset)? get onNodeContextMenu =>
      widget.onNodeContextMenu;
  void Function(FlowPortAnchor?)? get onPortHover => widget.onPortHover;
  void Function(String, FlowPort, Offset) get onPortDragStart =>
      widget.onPortDragStart;
  void Function(Offset) get onPortDragUpdate => widget.onPortDragUpdate;
  void Function(Offset) get onPortDragEnd => widget.onPortDragEnd;
  VoidCallback get onPortDragCancel => widget.onPortDragCancel;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<GraphPosition>(
      valueListenable: node.position,
      builder: (context, position, _) {
        return Positioned(
          left: position.dx,
          top: position.dy,
          child: ValueListenableBuilder<Size>(
            valueListenable: node.measuredSize,
            builder: (context, _, _) {
              return UnboundedStack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  RepaintBoundary(
                    child: Listener(
                      onPointerDown: (event) {
                        _additiveAtDown = _additivePressed;
                        _pointerDownPosition = event.position;
                      },
                      child: RawGestureDetector(
                        behavior: HitTestBehavior.deferToChild,
                        gestures: <Type, GestureRecognizerFactory>{
                          TapGestureRecognizer:
                              GestureRecognizerFactoryWithHandlers<
                                TapGestureRecognizer
                              >(TapGestureRecognizer.new, (recognizer) {
                                recognizer
                                  ..onTapCancel = () {
                                    _additiveAtDown = false;
                                  }
                                  ..onTapUp = _handleTapUp
                                  ..onSecondaryTapUp = onNodeContextMenu == null
                                      ? null
                                      : (details) => onNodeContextMenu!(
                                          node,
                                          details.globalPosition,
                                        );
                              }),
                          if (onNodeContextMenu != null)
                            LongPressGestureRecognizer:
                                GestureRecognizerFactoryWithHandlers<
                                  LongPressGestureRecognizer
                                >(
                                  LongPressGestureRecognizer.new,
                                  (recognizer) => recognizer
                                    ..supportedDevices = const {
                                      PointerDeviceKind.touch,
                                    }
                                    ..onLongPressStart = (details) =>
                                        onNodeContextMenu!(
                                          node,
                                          details.globalPosition,
                                        ),
                                ),
                          NonTrackpadPanGestureRecognizer:
                              GestureRecognizerFactoryWithHandlers<
                                NonTrackpadPanGestureRecognizer
                              >(NonTrackpadPanGestureRecognizer.new, (
                                recognizer,
                              ) {
                                recognizer
                                  ..onStart = _handleDragStart
                                  ..onUpdate = _handleDragUpdate
                                  ..onEnd = _handleDragEnd
                                  ..onCancel = _handleDragCancel;
                              }),
                        },
                        child: _MeasureSize(
                          measuredSize: node.measuredSize,
                          child: child,
                        ),
                      ),
                    ),
                  ),
                  ..._buildHandles(position),
                ],
              );
            },
          ),
        );
      },
    );
  }

  List<Widget> _buildHandles(GraphPosition nodeTopLeft) {
    if (node.ports.isEmpty) return const <Widget>[];
    return <Widget>[
      for (final port in node.ports) _positionedHandle(port, nodeTopLeft),
    ];
  }

  Widget _positionedHandle(FlowPort port, GraphPosition nodeTopLeft) {
    final size = port.visual == PortVisual.branch
        ? theme.branchHandleSize
        : theme.handleSize;
    final anchor = portAnchor(node, port);
    final localX = anchor.dx - nodeTopLeft.dx;
    final localY = anchor.dy - nodeTopLeft.dy;

    return Positioned(
      key: ValueKey<String>('port-${node.id}-${port.id}'),
      left: localX - size / 2,
      top: localY - size / 2,
      child: Listener(
        onPointerDown: widget.onPortPointerDown,
        child: ValueListenableBuilder<PendingConnection?>(
          valueListenable: controller.pendingConnection,
          builder: (context, pending, _) {
            final highlighted =
                pending != null &&
                pending.targetNodeId == node.id &&
                pending.targetPort?.id == port.id;
            return PortHandle(
              port: port,
              theme: theme,
              highlighted: highlighted,
              onHoverChanged: (entered) => _reportHover(port, size, entered),
              onDragStart: (g) => onPortDragStart(node.id, port, g),
              onDragUpdate: onPortDragUpdate,
              onDragEnd: onPortDragEnd,
              onDragCancel: onPortDragCancel,
            );
          },
        ),
      ),
    );
  }

  void _reportHover(FlowPort port, double size, bool entered) {
    final handler = onPortHover;
    if (handler == null) return;
    if (!entered) {
      handler(null);
      return;
    }
    final anchor = portAnchor(node, port);
    final half = size / 2;
    final graphRect = GraphRect.fromLTWH(
      anchor.dx - half,
      anchor.dy - half,
      size,
      size,
    );
    handler(
      FlowPortAnchor(
        nodeId: node.id,
        port: port,
        anchorScreenRect: controller.viewport.value.toScreenRect(graphRect),
      ),
    );
  }

  bool get _additivePressed {
    final keys = HardwareKeyboard.instance.logicalKeysPressed;
    return keys.contains(LogicalKeyboardKey.shiftLeft) ||
        keys.contains(LogicalKeyboardKey.shiftRight) ||
        keys.contains(LogicalKeyboardKey.metaLeft) ||
        keys.contains(LogicalKeyboardKey.metaRight) ||
        keys.contains(LogicalKeyboardKey.controlLeft) ||
        keys.contains(LogicalKeyboardKey.controlRight);
  }

  void _handleTapUp(TapUpDetails details) {
    final additive = _additiveAtDown;
    _additiveAtDown = false;
    if (onNodeDoubleTap == null) {
      _dispatchTap(additive);
      return;
    }

    final firstPosition = _firstTapPosition;
    if (_singleTapTimer != null && firstPosition != null) {
      if ((details.globalPosition - firstPosition).distance <= kDoubleTapSlop) {
        _cancelPendingTap();
        controller.select(<String>[node.id]);
        onNodeDoubleTap?.call(node);
        return;
      }
      _dispatchPendingTap();
    }

    _firstTapPosition = details.globalPosition;
    _firstTapAdditive = additive;
    _singleTapTimer = Timer(kDoubleTapTimeout, _dispatchPendingTap);
  }

  void _dispatchPendingTap() {
    if (_singleTapTimer == null) return;
    final additive = _firstTapAdditive;
    _cancelPendingTap();
    _dispatchTap(additive);
  }

  void _cancelPendingTap() {
    _singleTapTimer?.cancel();
    _singleTapTimer = null;
    _firstTapPosition = null;
    _firstTapAdditive = false;
  }

  void _dispatchTap(bool additive) {
    if (additive) {
      controller.toggle(node.id);
    } else {
      controller.select(<String>[node.id]);
    }
    onNodeTap?.call(node);
  }

  @override
  void didUpdateWidget(covariant NodeContainer<T, E> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.node.id != node.id ||
        (oldWidget.onNodeDoubleTap == null) != (onNodeDoubleTap == null)) {
      _cancelPendingTap();
    }
  }

  @override
  void dispose() {
    _cancelPendingTap();
    super.dispose();
  }

  void _handleDragStart(DragStartDetails details) {
    final down = _pointerDownPosition;
    final first = _firstTapPosition;
    if (details.kind == PointerDeviceKind.mouse &&
        onNodeDoubleTap != null &&
        _singleTapTimer != null &&
        down != null &&
        first != null &&
        (down - first).distance <= kDoubleTapSlop &&
        (details.globalPosition - down).distance <= kDoubleTapTouchSlop) {
      _mousePanMayBeDoubleTap = true;
      _singleTapTimer!.cancel();
      return;
    }
    _dispatchPendingTap();
    _beginDrag();
  }

  void _beginDrag() {
    if (node.locked) return;
    controller.beginNodeDrag(node.id);
    _dragSession = controller.draggingNodeIds.value;
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (_mousePanMayBeDoubleTap) {
      final down = _pointerDownPosition;
      if (down != null &&
          (details.globalPosition - down).distance <= kDoubleTapTouchSlop) {
        return;
      }
      _mousePanMayBeDoubleTap = false;
      _dispatchPendingTap();
      _beginDrag();
    }
    if (!_ownsDrag || node.locked) return;
    // `details.delta` is already in graph coordinates because this recognizer
    // lives inside the InteractiveViewer's transformed subtree.
    controller.moveNodeBy(node.id, GraphOffset(details.delta));
  }

  // No locked guard here: locking a node mid-drag must not skip the commit,
  // or the drag session (and the interaction mode) would be stranded.
  void _handleDragEnd(DragEndDetails details) {
    if (_mousePanMayBeDoubleTap) {
      _mousePanMayBeDoubleTap = false;
      _cancelPendingTap();
      controller.select(<String>[node.id]);
      onNodeDoubleTap?.call(node);
      return;
    }
    if (_ownsDrag) controller.endNodeDrag();
    _dragSession = null;
  }

  void _handleDragCancel() {
    if (_mousePanMayBeDoubleTap) _dispatchPendingTap();
    _mousePanMayBeDoubleTap = false;
    if (_ownsDrag) controller.cancelNodeDrag();
    _dragSession = null;
  }
}

/// Reports its child's laid-out size when the size or [measuredSize] changes.
///
/// The report is deferred to a post-frame callback so it never mutates state
/// during layout.
class _MeasureSize extends SingleChildRenderObjectWidget {
  const _MeasureSize({required this.measuredSize, required Widget super.child});

  final ValueNotifier<Size> measuredSize;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _MeasureSizeRenderObject(measuredSize);

  @override
  void updateRenderObject(
    BuildContext context,
    _MeasureSizeRenderObject renderObject,
  ) {
    renderObject.measuredSize = measuredSize;
  }
}

class _MeasureSizeRenderObject extends RenderProxyBox {
  _MeasureSizeRenderObject(this._measuredSize);

  ValueNotifier<Size> _measuredSize;
  Size? _lastReported;

  set measuredSize(ValueNotifier<Size> value) {
    if (identical(_measuredSize, value)) return;
    // A new node with the same id reuses this render object. Its notifier
    // needs a report even when the child and its constraints are unchanged.
    _measuredSize = value;
    _lastReported = null;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    super.performLayout();
    final size = child?.size ?? Size.zero;
    if (_lastReported == size) return;
    _lastReported = size;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!attached || _lastReported != size) return;
      _measuredSize.value = size;
    });
  }
}
