import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:flutter/widgets.dart';

/// Fully-resolved visual values consumed directly by the canvas painters.
///
/// This is a plain immutable value class on purpose: painters must not perform
/// context lookups while painting, and the canvas must not require any
/// particular design system. It depends on `package:flutter/widgets.dart`
/// only, so it works the same under Material, Cupertino, or a bare
/// `WidgetsApp`.
///
/// A canvas picks its palette in this order:
///
/// 1. An explicit `theme:` passed to the canvas widget.
/// 2. The nearest [FlowThemeScope] above the canvas.
/// 3. The built-in dark palette, [FlowTheme.dark].
///
/// Two themes with the same field values are equal, so rebuilding a theme
/// with unchanged values in `build` does not repaint the canvas.
@immutable
final class FlowTheme {
  const FlowTheme({
    this.background = _Defaults.background,
    this.gridDot = _Defaults.gridDot,
    this.gridGap = _Defaults.gridGap,
    this.selectionFill = _Defaults.selectionFill,
    this.selectionStroke = _Defaults.selectionStroke,
    this.selectionStrokeWidth = _Defaults.selectionStrokeWidth,
    this.edge = _Defaults.edge,
    this.edgeSelected = _Defaults.edgeSelected,
    this.warning = _Defaults.warning,
    this.nodeHandleFill = _Defaults.nodeHandleFill,
    this.nodeHandleBorder = _Defaults.nodeHandleBorder,
    this.connectionPreview = _Defaults.connectionPreview,
    this.minimapBackground = _Defaults.minimapBackground,
    this.minimapNode = _Defaults.minimapNode,
    this.minimapViewport = _Defaults.minimapViewport,
    this.minimapBorder = _Defaults.minimapBorder,
    this.snapGuide = _Defaults.snapGuide,
    this.handleSize = _Defaults.handleSize,
    this.branchHandleSize = _Defaults.branchHandleSize,
    this.minimapRadius = _Defaults.minimapRadius,
  });

  /// The dark default palette. Identical to a bare `FlowTheme()`; provided as
  /// a named constructor so call sites can state the intent explicitly.
  const FlowTheme.dark() : this();

  /// The palette of the nearest [FlowThemeScope] above [context], or
  /// [FlowTheme.dark] when there is none.
  ///
  /// This registers [context] as a dependent of that scope, so callers that
  /// read it in `build` or `didChangeDependencies` rebuild when the scope's
  /// palette changes.
  static FlowTheme of(BuildContext context) =>
      FlowThemeScope.maybeOf(context) ?? const FlowTheme.dark();

  /// The former name of [FlowTheme.of].
  ///
  /// Through 0.2.x this read a [FlowTheme] registered on Material's
  /// `ThemeData.extensions`. It now reads the nearest [FlowThemeScope], exactly
  /// like [FlowTheme.of].
  @Deprecated(
    'Use FlowTheme.of. It reads the nearest FlowThemeScope and no longer '
    'reads Material ThemeData. Will be removed in 0.4.0.',
  )
  static FlowTheme resolve(BuildContext context) => of(context);

  /// Canvas background fill.
  final Color background;

  /// Color of a single grid dot.
  final Color gridDot;

  /// Spacing between grid dots, in graph units.
  final double gridGap;

  /// Fill of the marquee selection rectangle.
  final Color selectionFill;

  /// Stroke of the marquee selection rectangle.
  final Color selectionStroke;

  /// Stroke width of the marquee selection rectangle, in screen pixels.
  final double selectionStrokeWidth;

  /// Default edge (connection) stroke color.
  final Color edge;

  /// Edge stroke color when the edge is selected.
  final Color edgeSelected;

  /// Accent used for warnings (e.g. the dangling-edge badge).
  final Color warning;

  /// Fill of a port handle.
  final Color nodeHandleFill;

  /// Border of a port handle.
  final Color nodeHandleBorder;

  /// Stroke color of the drag-to-connect preview line.
  final Color connectionPreview;

  /// Fill of the minimap's glass panel (a high-alpha [background]).
  final Color minimapBackground;

  /// Fill of an unselected node rectangle in the minimap. Selected nodes use
  /// [selectionStroke].
  final Color minimapNode;

  /// Stroke/fill accent of the minimap's viewport indicator rectangle.
  final Color minimapViewport;

  /// Border of the minimap's glass panel.
  final Color minimapBorder;

  /// Stroke of the alignment guide lines shown while dragging nodes.
  final Color snapGuide;

  /// Diameter of a [PortVisual.circle] handle, in graph units.
  final double handleSize;

  /// Diameter of a [PortVisual.branch] handle, in graph units.
  final double branchHandleSize;

  /// Corner radius of the minimap's glass panel, in logical pixels.
  final double minimapRadius;

  /// A copy of this palette with the given fields replaced.
  FlowTheme copyWith({
    Color? background,
    Color? gridDot,
    double? gridGap,
    Color? selectionFill,
    Color? selectionStroke,
    double? selectionStrokeWidth,
    Color? edge,
    Color? edgeSelected,
    Color? warning,
    Color? nodeHandleFill,
    Color? nodeHandleBorder,
    Color? connectionPreview,
    Color? minimapBackground,
    Color? minimapNode,
    Color? minimapViewport,
    Color? minimapBorder,
    Color? snapGuide,
    double? handleSize,
    double? branchHandleSize,
    double? minimapRadius,
  }) {
    return FlowTheme(
      background: background ?? this.background,
      gridDot: gridDot ?? this.gridDot,
      gridGap: gridGap ?? this.gridGap,
      selectionFill: selectionFill ?? this.selectionFill,
      selectionStroke: selectionStroke ?? this.selectionStroke,
      selectionStrokeWidth: selectionStrokeWidth ?? this.selectionStrokeWidth,
      edge: edge ?? this.edge,
      edgeSelected: edgeSelected ?? this.edgeSelected,
      warning: warning ?? this.warning,
      nodeHandleFill: nodeHandleFill ?? this.nodeHandleFill,
      nodeHandleBorder: nodeHandleBorder ?? this.nodeHandleBorder,
      connectionPreview: connectionPreview ?? this.connectionPreview,
      minimapBackground: minimapBackground ?? this.minimapBackground,
      minimapNode: minimapNode ?? this.minimapNode,
      minimapViewport: minimapViewport ?? this.minimapViewport,
      minimapBorder: minimapBorder ?? this.minimapBorder,
      snapGuide: snapGuide ?? this.snapGuide,
      handleSize: handleSize ?? this.handleSize,
      branchHandleSize: branchHandleSize ?? this.branchHandleSize,
      minimapRadius: minimapRadius ?? this.minimapRadius,
    );
  }

  /// Linearly interpolates every color and metric between [a] and [b].
  ///
  /// The result matches [a] at `t == 0` and [b] at `t == 1`.
  static FlowTheme lerp(FlowTheme a, FlowTheme b, double t) {
    if (identical(a, b)) return a;
    return FlowTheme(
      background: Color.lerp(a.background, b.background, t)!,
      gridDot: Color.lerp(a.gridDot, b.gridDot, t)!,
      gridGap: lerpDouble(a.gridGap, b.gridGap, t)!,
      selectionFill: Color.lerp(a.selectionFill, b.selectionFill, t)!,
      selectionStroke: Color.lerp(a.selectionStroke, b.selectionStroke, t)!,
      selectionStrokeWidth: lerpDouble(
        a.selectionStrokeWidth,
        b.selectionStrokeWidth,
        t,
      )!,
      edge: Color.lerp(a.edge, b.edge, t)!,
      edgeSelected: Color.lerp(a.edgeSelected, b.edgeSelected, t)!,
      warning: Color.lerp(a.warning, b.warning, t)!,
      nodeHandleFill: Color.lerp(a.nodeHandleFill, b.nodeHandleFill, t)!,
      nodeHandleBorder: Color.lerp(a.nodeHandleBorder, b.nodeHandleBorder, t)!,
      connectionPreview: Color.lerp(
        a.connectionPreview,
        b.connectionPreview,
        t,
      )!,
      minimapBackground: Color.lerp(
        a.minimapBackground,
        b.minimapBackground,
        t,
      )!,
      minimapNode: Color.lerp(a.minimapNode, b.minimapNode, t)!,
      minimapViewport: Color.lerp(a.minimapViewport, b.minimapViewport, t)!,
      minimapBorder: Color.lerp(a.minimapBorder, b.minimapBorder, t)!,
      snapGuide: Color.lerp(a.snapGuide, b.snapGuide, t)!,
      handleSize: lerpDouble(a.handleSize, b.handleSize, t)!,
      branchHandleSize: lerpDouble(a.branchHandleSize, b.branchHandleSize, t)!,
      minimapRadius: lerpDouble(a.minimapRadius, b.minimapRadius, t)!,
    );
  }

  List<Object> get _props => [
    background,
    gridDot,
    gridGap,
    selectionFill,
    selectionStroke,
    selectionStrokeWidth,
    edge,
    edgeSelected,
    warning,
    nodeHandleFill,
    nodeHandleBorder,
    connectionPreview,
    minimapBackground,
    minimapNode,
    minimapViewport,
    minimapBorder,
    snapGuide,
    handleSize,
    branchHandleSize,
    minimapRadius,
  ];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FlowTheme && listEquals(other._props, _props);

  @override
  int get hashCode => Object.hashAll(_props);
}

/// Provides a [FlowTheme] to every canvas below it.
///
/// ```dart
/// FlowThemeScope(
///   data: const FlowTheme.dark().copyWith(gridGap: 24),
///   child: const EditorScreen(),
/// )
/// ```
///
/// To cover every route of an app, place the scope above the navigator, for
/// example in the `builder` of `WidgetsApp`, `MaterialApp`, or
/// `CupertinoApp`.
///
/// A canvas with an explicit `theme:` ignores the scope. A canvas without one
/// uses the nearest scope and updates when that scope's [data] changes value.
/// Scopes do not merge: the nearest one supplies the whole palette.
///
/// This is an [InheritedTheme], so [InheritedTheme.capture] carries it into
/// routes and overlays that are built outside the scope's subtree.
class FlowThemeScope extends InheritedTheme {
  const FlowThemeScope({super.key, required this.data, required super.child});

  /// The palette handed to canvases below this scope.
  final FlowTheme data;

  /// The nearest scope's [data], or `null` when there is none.
  ///
  /// Prefer [FlowTheme.of], which falls back to [FlowTheme.dark].
  static FlowTheme? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FlowThemeScope>()?.data;

  @override
  bool updateShouldNotify(FlowThemeScope oldWidget) => data != oldWidget.data;

  @override
  Widget wrap(BuildContext context, Widget child) =>
      FlowThemeScope(data: data, child: child);
}

/// Authoritative default values for the canvas palette and metrics (the dark
/// look). The [FlowTheme] constructor defaults reference these, so
/// [FlowTheme.dark] and a bare `FlowTheme()` can never drift.
abstract final class _Defaults {
  // Colors (mirror every FlowTheme color field).
  static const background = Color(0xFF101013);
  static const gridDot = Color(0x24FFFFFF); // white @ ~14% alpha
  static const selectionFill = Color(0x1A3EB8C9); // cyan @ ~10% alpha
  static const selectionStroke = Color(0xFF3EB8C9);
  static const edge = Color(0x8C3EB8C9); // cyan @ ~55% alpha
  static const edgeSelected = Color(0xFF3EB8C9);
  static const warning = Color(0xFFF5B544);
  static const nodeHandleFill = Color(0xFF141418);
  static const nodeHandleBorder = Color(0x1FFFFFFF); // white @ ~12% alpha
  static const connectionPreview = Color(0xFF3EB8C9);
  static const minimapBackground = Color(0xE6101013); // #101013 @ ~90% alpha
  static const minimapNode = Color(0x59FFFFFF); // white @ ~35% alpha
  static const minimapViewport = Color(0xFF3EB8C9);
  static const minimapBorder = Color(0x1FFFFFFF); // white @ ~12% alpha
  static const snapGuide = Color(0x993EB8C9); // cyan @ ~60% alpha

  // Sizes / metrics.
  static const gridGap = 32.0;
  static const selectionStrokeWidth = 1.0;
  static const handleSize = 12.0;
  static const branchHandleSize = 14.0;
  static const minimapRadius = 8.0;
}
