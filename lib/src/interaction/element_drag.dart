import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Leaves trackpad pan/zoom sequences to the enclosing InteractiveViewer.
final _dragDevices = Set<PointerDeviceKind>.unmodifiable(
  PointerDeviceKind.values.where((kind) => kind != PointerDeviceKind.trackpad),
);

// RawGestureDetector maps the exact PanGestureRecognizer key to accessibility
// scroll actions. A distinct key keeps those actions from editing the graph
// while leaving the node's tap semantics intact.
final class _ElementPanGestureRecognizer extends PanGestureRecognizer {
  _ElementPanGestureRecognizer() : super(supportedDevices: _dragDevices);
}

/// Recognizes a drag on a node or port alongside its other gestures.
Widget elementDragDetector({
  required GestureDragStartCallback onStart,
  required GestureDragUpdateCallback onUpdate,
  required GestureDragEndCallback onEnd,
  required GestureDragCancelCallback onCancel,
  required Widget child,
  required PointerDownEventListener onPointerDown,
  HitTestBehavior behavior = HitTestBehavior.deferToChild,
  DragStartBehavior dragStartBehavior = DragStartBehavior.start,
  Map<Type, GestureRecognizerFactory> gestures = const {},
}) {
  // An accepted pan ends on both up and cancel. The hit-test path sees the
  // terminal event before Flutter routes that same event to the recognizer.
  var cancelled = false;
  return Listener(
    onPointerDown: (event) {
      cancelled = false;
      onPointerDown(event);
    },
    onPointerUp: (_) => cancelled = false,
    onPointerCancel: (_) => cancelled = true,
    child: RawGestureDetector(
      behavior: behavior,
      gestures: {
        ...gestures,
        _ElementPanGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<_ElementPanGestureRecognizer>(
              _ElementPanGestureRecognizer.new,
              (pan) => pan
                ..dragStartBehavior = dragStartBehavior
                ..onStart = onStart
                ..onUpdate = onUpdate
                ..onCancel = onCancel
                ..onEnd = (details) {
                  if (cancelled) {
                    onCancel();
                  } else {
                    onEnd(details);
                  }
                },
            ),
      },
      child: child,
    ),
  );
}
