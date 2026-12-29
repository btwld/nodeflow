import 'dart:ui';

import 'coordinates.dart';

/// A uniform scale around the graph origin, followed by a screen translation.
/// [x] and [y] locate graph (0, 0) in logical pixels within the canvas.
final class FlowViewport {
  final double x;
  final double y;

  /// Logical pixels per graph unit.
  final double zoom;

  const FlowViewport({this.x = 0, this.y = 0, this.zoom = 1});

  Offset get _origin => Offset(x, y);

  // Displacements have no origin. Only absolute points need the translation.
  ScreenOffset toScreenOffset(GraphOffset delta) =>
      ScreenOffset(delta.offset * zoom);

  GraphOffset toGraphOffset(ScreenOffset delta) =>
      GraphOffset(delta.offset / zoom);

  ScreenPosition toScreen(GraphPosition point) =>
      ScreenPosition(point.offset * zoom + _origin);

  GraphPosition toGraph(ScreenPosition point) =>
      GraphPosition((point.offset - _origin) / zoom);

  ScreenRect toScreenRect(GraphRect bounds) => ScreenRect.fromPoints(
    toScreen(bounds.topLeft),
    toScreen(bounds.bottomRight),
  );

  GraphRect toGraphRect(ScreenRect bounds) {
    final opposite = ScreenPosition(bounds.rect.bottomRight);
    return GraphRect.fromPoints(toGraph(bounds.topLeft), toGraph(opposite));
  }

  /// The graph footprint of a canvas with its top left at screen (0, 0).
  GraphRect getVisibleArea(Size screenSize) =>
      toGraphRect(ScreenRect(Offset.zero & screenSize));

  bool isRectVisible(GraphRect bounds, Size screenSize) =>
      bounds.overlaps(getVisibleArea(screenSize));

  FlowViewport copyWith({double? x, double? y, double? zoom}) =>
      FlowViewport(zoom: zoom ?? this.zoom, x: x ?? this.x, y: y ?? this.y);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FlowViewport && zoom == other.zoom && _origin == other._origin;

  @override
  int get hashCode => Object.hash(zoom, _origin);

  @override
  String toString() => 'FlowViewport(x: $x, y: $y, zoom: $zoom)';
}
