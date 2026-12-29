import 'dart:ui';

// Share scalar measurements only. Arithmetic stays on the concrete types so
// that each operation requires both arguments in the same coordinate system.
extension type _Components(Offset offset) {
  double get dx => offset.dx;
  double get dy => offset.dy;
}

extension type _Position(Offset offset) implements _Components {
  bool get isFinite => offset.isFinite;
}

extension type _Movement(Offset offset) implements _Components {
  double get distance => offset.distance;
}

/// A point in the graph, independent of the current view.
extension type const GraphPosition(Offset offset) implements _Position {
  static const zero = GraphPosition(Offset.zero);

  GraphPosition.fromXY(double x, double y) : offset = Offset(x, y);

  double distanceTo(GraphPosition point) => (this - point).offset.distance;

  static GraphPosition lerp(GraphPosition start, GraphPosition end, double t) {
    final sample = Offset.lerp(start.offset, end.offset, t);
    return GraphPosition(sample!);
  }

  GraphPosition operator +(GraphPosition point) =>
      GraphPosition.fromXY(dx + point.dx, dy + point.dy);

  GraphPosition operator -(GraphPosition point) =>
      GraphPosition.fromXY(dx - point.dx, dy - point.dy);

  GraphPosition operator *(double scale) => GraphPosition(offset * scale);
}

/// A point relative to the top left of the canvas, in logical pixels.
extension type const ScreenPosition(Offset offset) implements _Position {
  static const zero = ScreenPosition(Offset.zero);

  ScreenPosition.fromXY(double x, double y) : offset = Offset(x, y);

  ScreenPosition operator +(ScreenPosition point) =>
      ScreenPosition.fromXY(dx + point.dx, dy + point.dy);

  ScreenPosition operator -(ScreenPosition point) =>
      ScreenPosition.fromXY(dx - point.dx, dy - point.dy);
}

/// Travel in graph units, for example the change in a node's position.
extension type const GraphOffset(Offset offset) implements _Movement {
  static const zero = GraphOffset(Offset.zero);

  GraphOffset.fromXY(double x, double y) : offset = Offset(x, y);

  GraphOffset operator +(GraphOffset step) => GraphOffset(offset + step.offset);

  GraphOffset operator -(GraphOffset step) => GraphOffset(offset - step.offset);

  GraphOffset operator *(double factor) => GraphOffset(offset * factor);
}

/// Travel measured in logical pixels on the canvas.
extension type const ScreenOffset(Offset offset) implements _Movement {
  static const zero = ScreenOffset(Offset.zero);

  ScreenOffset.fromXY(double x, double y) : offset = Offset(x, y);

  ScreenOffset operator +(ScreenOffset step) =>
      ScreenOffset(offset + step.offset);

  ScreenOffset operator -(ScreenOffset step) =>
      ScreenOffset(offset - step.offset);
}

extension GraphPositionOffsetExtension on GraphPosition {
  GraphPosition translate(GraphOffset by) =>
      GraphPosition(offset.translate(by.dx, by.dy));
}

extension ScreenPositionOffsetExtension on ScreenPosition {
  ScreenPosition translate(ScreenOffset by) =>
      ScreenPosition(offset.translate(by.dx, by.dy));
}

extension type _Dimensions(Rect rect) {
  Size get size => rect.size;
  double get width => rect.width;
  double get height => rect.height;
}

/// Axis-aligned bounds in the graph. The right and bottom edges are exclusive.
extension type const GraphRect(Rect rect) implements _Dimensions {
  static const zero = GraphRect(Rect.zero);

  GraphRect.fromPoints(GraphPosition start, GraphPosition end)
    : rect = Rect.fromPoints(start.offset, end.offset);

  GraphRect.fromLTWH(double x, double y, double width, double height)
    : rect = Rect.fromLTWH(x, y, width, height);

  GraphRect.fromCenter({
    required GraphPosition center,
    required double width,
    required double height,
  }) : rect = Rect.fromCenter(
         center: center.offset,
         width: width,
         height: height,
       );

  bool get isEmpty => rect.isEmpty;

  GraphPosition get center => GraphPosition(rect.center);
  GraphPosition get topLeft => GraphPosition.fromXY(left, top);
  GraphPosition get bottomRight => GraphPosition.fromXY(right, bottom);

  double get left => rect.left;
  double get right => rect.right;
  double get top => rect.top;
  double get bottom => rect.bottom;

  GraphRect translate(GraphOffset by) => GraphRect(rect.shift(by.offset));

  GraphRect inflate(double margin) => GraphRect(rect.inflate(margin));

  GraphRect expandToInclude(GraphRect bounds) =>
      GraphRect(rect.expandToInclude(bounds.rect));

  bool contains(GraphPosition location) => rect.contains(location.offset);
  bool overlaps(GraphRect bounds) => rect.overlaps(bounds.rect);
}

/// Axis-aligned bounds relative to the canvas origin.
extension type const ScreenRect(Rect rect) implements _Dimensions {
  static const zero = ScreenRect(Rect.zero);

  ScreenRect.fromPoints(ScreenPosition start, ScreenPosition end)
    : rect = Rect.fromPoints(start.offset, end.offset);

  ScreenRect.fromLTWH(double x, double y, double width, double height)
    : rect = Rect.fromLTWH(x, y, width, height);

  ScreenPosition get center => ScreenPosition(rect.center);
  ScreenPosition get topLeft => ScreenPosition.fromXY(rect.left, rect.top);

  bool contains(ScreenPosition location) => rect.contains(location.offset);
  bool overlaps(ScreenRect bounds) => rect.overlaps(bounds.rect);
}
