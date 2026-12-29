import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../controller/flow_controller.dart';
import '../geometry/port_anchor.dart';
import '../interaction/element_drag.dart';
import '../models/connection.dart';
import '../models/coordinates.dart';
import '../models/flow_node.dart';
import '../models/flow_port.dart';
import '../theme/flow_theme.dart';
import 'port_handle.dart';
import 'unbounded.dart';

/// Each handle depends on its (node id, port id) pair. Pointer movement
/// within the same target only affects the connection preview.
class PortHighlights extends InheritedModel<(String, String)> {
  PortHighlights({
    super.key,
    required PendingConnection? pending,
    required super.child,
  }) : _target = pending != null && pending.hasTarget
           ? (pending.targetNodeId!, pending.targetPort!.id)
           : null;

  final (String, String)? _target;

  static bool isHighlighted(BuildContext context, (String, String) port) {
    final highlights = InheritedModel.inheritFrom<PortHighlights>(
      context,
      aspect: port,
    );
    return highlights?._target == port;
  }

  @override
  bool updateShouldNotify(PortHighlights oldWidget) =>
      _target != oldWidget._target;

  @override
  bool updateShouldNotifyDependent(
    PortHighlights oldWidget,
    Set<(String, String)> dependencies,
  ) =>
      dependencies.contains(oldWidget._target) ||
      dependencies.contains(_target);
}

/// Hosts a single node's builder output at the node's graph position, with its
/// port handles stacked over the node edges.
///
/// Responsibilities:
/// - Positions the node via a [Positioned] driven by [FlowNode.position].
/// - Reports the child's laid-out size back into [FlowNode.measuredSize].
/// - Handles tap (select / additive-select) and mouse/touch drag (move the
///   selection, snapping on release). The canvas [InteractiveViewer] handles
///   trackpad gestures.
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
  static const _mouseDragSlop = 4.0;

  bool _additiveAtDown = false;
  Timer? _singleTapTimer;
  Offset? _firstTapPosition;
  DragStartDetails? _pendingMouseDrag;
  // Ignore late recognizer callbacks once that session has been cancelled.
  Object? _dragSession;
  bool get _ownsDrag =>
      _dragSession != null &&
      identical(_dragSession, controller.nodeDragSession);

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
                    child: elementDragDetector(
                      dragStartBehavior: DragStartBehavior.down,
                      onStart: _handleDragStart,
                      onUpdate: _handleDragUpdate,
                      onEnd: _handleDragEnd,
                      onCancel: _handleDragCancel,
                      onPointerDown: (_) {
                        _additiveAtDown = _additivePressed;
                      },
                      gestures: <Type, GestureRecognizerFactory>{
                        TapGestureRecognizer:
                            GestureRecognizerFactoryWithHandlers<
                              TapGestureRecognizer
                            >(TapGestureRecognizer.new, (recognizer) {
                              recognizer
                                ..onTapUp = (details) {
                                  _handleTap(details.globalPosition);
                                }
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
                      },
                      child: _MeasureSize(
                        measuredSize: node.measuredSize,
                        isCurrent: () =>
                            identical(controller.getNode(node.id), node),
                        child: child,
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
      child: Builder(
        builder: (context) {
          final portId = (node.id, port.id);
          return PortHandle(
            onPointerDown: widget.onPortPointerDown,
            port: port,
            theme: theme,
            highlighted: PortHighlights.isHighlighted(context, portId),
            onHoverChanged: (entered) => _reportHover(port, size, entered),
            onDragStart: (g) => onPortDragStart(node.id, port, g),
            onDragUpdate: onPortDragUpdate,
            onDragEnd: onPortDragEnd,
            onDragCancel: onPortDragCancel,
          );
        },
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

  void _handleTap(Offset position) {
    final first = _firstTapPosition;
    if (first != null) {
      if ((position - first).distance <= kDoubleTapSlop) {
        _cancelPendingTap();
        onNodeDoubleTap?.call(node);
        return;
      }
      _dispatchPendingTap();
    }

    // Apply selection once on the first tap. Only activation waits for a
    // possible second tap, so the timer cannot overwrite a newer selection.
    if (_additiveAtDown) {
      controller.toggle(node.id);
    } else {
      controller.select(<String>[node.id]);
    }
    if (onNodeDoubleTap == null) {
      onNodeTap?.call(node);
      return;
    }
    _firstTapPosition = position;
    _singleTapTimer = Timer(kDoubleTapTimeout, _dispatchPendingTap);
  }

  void _dispatchPendingTap() {
    if (_singleTapTimer == null) return;
    _cancelPendingTap();
    onNodeTap?.call(node);
  }

  void _cancelPendingTap() {
    _singleTapTimer?.cancel();
    _singleTapTimer = null;
    _firstTapPosition = null;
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
    // Flutter's mouse pan wins the arena at 2px, ahead of our click
    // threshold. Keep ownership so the InteractiveViewer cannot pan.
    if (details.kind == PointerDeviceKind.mouse) {
      _pendingMouseDrag = details;
      return;
    }
    _beginDrag();
  }

  void _beginDrag() {
    _dispatchPendingTap();
    if (node.locked) return;
    controller.beginNodeDrag(node.id);
    _dragSession = controller.nodeDragSession;
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    var delta = details.delta;
    final down = _pendingMouseDrag;
    if (down != null) {
      if ((details.globalPosition - down.globalPosition).distance <=
          _mouseDragSlop) {
        return;
      }
      _pendingMouseDrag = null;
      _beginDrag();
      // Include the travel before crossing slop, in graph coordinates.
      delta = details.localPosition - down.localPosition;
    }
    if (!_ownsDrag || node.locked) return;
    controller.moveNodeBy(node.id, GraphOffset(delta));
  }

  // No locked guard here: locking a node mid-drag must not skip the commit,
  // or the drag session (and the interaction mode) would be stranded.
  void _handleDragEnd(DragEndDetails details) {
    if (_pendingMouseDrag != null) {
      _pendingMouseDrag = null;
      _handleTap(details.globalPosition);
      return;
    }
    if (_ownsDrag) controller.endNodeDrag();
    _dragSession = null;
  }

  void _handleDragCancel() {
    _pendingMouseDrag = null;
    if (_ownsDrag) controller.cancelNodeDrag();
    _dragSession = null;
  }
}

/// Reports its child's laid-out size when the size or [measuredSize] changes.
///
/// The report is deferred to a post-frame callback so it never mutates state
/// during layout.
class _MeasureSize extends SingleChildRenderObjectWidget {
  const _MeasureSize({
    required this.measuredSize,
    required this.isCurrent,
    required Widget super.child,
  });

  final bool Function() isCurrent;

  final ValueNotifier<Size> measuredSize;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _MeasureSizeRenderObject(measuredSize, isCurrent);

  @override
  void updateRenderObject(
    BuildContext context,
    _MeasureSizeRenderObject renderObject,
  ) {
    renderObject
      ..isCurrent = isCurrent
      ..measuredSize = measuredSize;
  }
}

class _MeasureSizeRenderObject extends RenderProxyBox {
  _MeasureSizeRenderObject(this._measuredSize, this.isCurrent);

  bool Function() isCurrent;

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
      // An earlier post-frame callback can replace or remove the node
      // before the render tree has a chance to detach its old notifier.
      if (!attached || _lastReported != size || !isCurrent()) return;
      _measuredSize.value = size;
    });
  }
}
