import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// The canvas clips at the viewport. Inside it, a node or handle can be
/// visible even when its parent's layout rectangle is entirely off screen.
mixin _HitOverflow on RenderBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (size.contains(position)) {
      return super.hitTest(result, position: position);
    }
    return hitTestChildren(result, position: position);
  }
}

/// Stacks graph elements in paint order, including handles across node edges.
class UnboundedStack extends Stack {
  const UnboundedStack({
    super.key,
    super.children,
    super.fit,
    super.alignment,
    super.textDirection,
    super.clipBehavior,
  });

  @override
  RenderStack createRenderObject(BuildContext context) {
    final stack = _CanvasStack();
    updateRenderObject(context, stack);
    return stack;
  }
}

class _CanvasStack extends RenderStack with _HitOverflow {}

/// Gives the viewer a finite layout size while keeping distant nodes reachable.
class UnboundedSizedBox extends SizedBox {
  const UnboundedSizedBox({super.key, super.width, super.height, super.child});

  @override
  RenderConstrainedBox createRenderObject(BuildContext context) =>
      _CanvasBox(BoxConstraints.tightFor(width: width, height: height));
}

class _CanvasBox extends RenderConstrainedBox with _HitOverflow {
  _CanvasBox(BoxConstraints limits) : super(additionalConstraints: limits);
}
