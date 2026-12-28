import 'package:flutter/rendering.dart' show RenderCustomPaint;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:node_flow/node_flow.dart';
import 'package:node_flow/src/render/grid_painter.dart';

import 'support/host.dart';

const _red = Color(0xFFAB12CD);
const _green = Color(0xFF00FF88);

/// One override per [FlowTheme] field, each to a value that differs from the
/// dark default. Keep this in step with the class when a field is added.
final Map<String, FlowTheme Function(FlowTheme)> _fieldOverrides = {
  'background': (t) => t.copyWith(background: _red),
  'gridDot': (t) => t.copyWith(gridDot: _red),
  'gridGap': (t) => t.copyWith(gridGap: 99),
  'selectionFill': (t) => t.copyWith(selectionFill: _red),
  'selectionStroke': (t) => t.copyWith(selectionStroke: _red),
  'selectionStrokeWidth': (t) => t.copyWith(selectionStrokeWidth: 99),
  'edge': (t) => t.copyWith(edge: _red),
  'edgeSelected': (t) => t.copyWith(edgeSelected: _red),
  'warning': (t) => t.copyWith(warning: _red),
  'nodeHandleFill': (t) => t.copyWith(nodeHandleFill: _red),
  'nodeHandleBorder': (t) => t.copyWith(nodeHandleBorder: _red),
  'connectionPreview': (t) => t.copyWith(connectionPreview: _red),
  'minimapBackground': (t) => t.copyWith(minimapBackground: _red),
  'minimapNode': (t) => t.copyWith(minimapNode: _red),
  'minimapViewport': (t) => t.copyWith(minimapViewport: _red),
  'minimapBorder': (t) => t.copyWith(minimapBorder: _red),
  'snapGuide': (t) => t.copyWith(snapGuide: _red),
  'handleSize': (t) => t.copyWith(handleSize: 99),
  'branchHandleSize': (t) => t.copyWith(branchHandleSize: 99),
  'minimapRadius': (t) => t.copyWith(minimapRadius: 99),
};

/// A canvas that leaves `theme:` to [theme], sized well inside the surface.
Widget _canvas(FlowController<String, String> controller, {FlowTheme? theme}) =>
    SizedBox(
      width: 400,
      height: 300,
      child: NodeFlow<String, String>(
        controller: controller,
        theme: theme,
        fitViewOnLoad: false,
        minimap: false,
        nodeBuilder: (context, node) => const SizedBox(),
      ),
    );

/// The canvas paints its background through a [ColoredBox] reading
/// [FlowTheme.background], so this finds the palette that reached it.
Finder _background(Color color) => find.byWidgetPredicate(
  (widget) => widget is ColoredBox && widget.color == color,
);

void main() {
  group('FlowTheme.copyWith', () {
    test('overridden fields win, untouched fields keep their defaults', () {
      const overriddenEdge = Color(0xFFAB12CD);
      const dark = FlowTheme.dark();

      final themed = dark.copyWith(edge: overriddenEdge, handleSize: 21.0);

      // Overridden fields win.
      expect(themed.edge, overriddenEdge);
      expect(themed.handleSize, 21.0);
      // Fields left alone still resolve to the dark defaults.
      expect(themed.background, dark.background);
      expect(themed.edgeSelected, dark.edgeSelected);
    });
  });

  group('FlowTheme equality', () {
    test('palettes with the same values are equal and hash alike', () {
      const dark = FlowTheme.dark();
      final rebuilt = dark.copyWith();

      expect(identical(rebuilt, dark), isFalse);
      expect(rebuilt, dark);
      expect(rebuilt.hashCode, dark.hashCode);
      expect(const FlowTheme(), dark);
    });

    test('every field takes part in ==, copyWith and lerp', () {
      const dark = FlowTheme.dark();

      for (final MapEntry(key: field, value: override)
          in _fieldOverrides.entries) {
        final changed = override(dark);

        expect(changed, isNot(dark), reason: '$field must affect ==');
        expect(override(dark), changed, reason: '$field must copy stably');
        expect(changed.copyWith(), changed, reason: '$field must be kept');
        expect(
          FlowTheme.lerp(dark, changed, 1),
          changed,
          reason: '$field must be interpolated',
        );
        expect(
          FlowTheme.lerp(dark, changed, 0.5),
          isNot(anyOf(dark, changed)),
          reason: '$field must not jump',
        );
      }
    });
  });

  group('FlowTheme.lerp', () {
    test('interpolates colors and metrics and is exact at both ends', () {
      const a = FlowTheme.dark();
      final b = a.copyWith(
        gridGap: 64,
        handleSize: 20,
        background: const Color(0xFF303033),
      );

      final mid = FlowTheme.lerp(a, b, 0.5);

      expect(mid.gridGap, 48);
      expect(mid.handleSize, 16);
      expect(mid.background, Color.lerp(a.background, b.background, 0.5));
      expect(mid.edge, a.edge);
      expect(FlowTheme.lerp(a, b, 0), a);
      expect(FlowTheme.lerp(a, b, 1), b);
      expect(identical(FlowTheme.lerp(a, a, 0.5), a), isTrue);
    });
  });

  group('FlowTheme.of', () {
    testWidgets('reads the palette of the nearest FlowThemeScope', (
      tester,
    ) async {
      const overriddenEdge = Color(0xFFAB12CD);
      late FlowTheme resolved;

      await tester.pumpWidget(
        FlowThemeScope(
          data: const FlowTheme.dark().copyWith(background: _green),
          child: FlowThemeScope(
            data: const FlowTheme.dark().copyWith(
              edge: overriddenEdge,
              handleSize: 21.0,
            ),
            child: Builder(
              builder: (context) {
                resolved = FlowTheme.of(context);
                return const SizedBox();
              },
            ),
          ),
        ),
      );

      expect(resolved.edge, overriddenEdge);
      expect(resolved.handleSize, 21.0);
      // The inner scope replaces the outer one; scopes do not merge.
      expect(resolved.background, const FlowTheme.dark().background);
    });

    testWidgets('falls back to the dark defaults when there is no scope', (
      tester,
    ) async {
      const dark = FlowTheme.dark();
      late FlowTheme resolved;
      FlowTheme? scoped = dark;

      await tester.pumpWidget(
        Builder(
          builder: (context) {
            resolved = FlowTheme.of(context);
            scoped = FlowThemeScope.maybeOf(context);
            return const SizedBox();
          },
        ),
      );

      expect(resolved.edge, dark.edge);
      expect(resolved.background, dark.background);
      expect(resolved.handleSize, dark.handleSize);
      expect(resolved, dark);
      expect(scoped, isNull);
    });

    testWidgets('the deprecated resolve alias returns the same palette', (
      tester,
    ) async {
      final palette = const FlowTheme.dark().copyWith(edge: _red);
      late FlowTheme viaOf;
      late FlowTheme viaResolve;

      await tester.pumpWidget(
        FlowThemeScope(
          data: palette,
          child: Builder(
            builder: (context) {
              viaOf = FlowTheme.of(context);
              viaResolve = FlowTheme.resolve(context);
              return const SizedBox();
            },
          ),
        ),
      );

      expect(viaOf, palette);
      expect(viaResolve, palette);
    });
  });

  group('FlowThemeScope', () {
    testWidgets('rebuilds dependents only when the palette changes value', (
      tester,
    ) async {
      var builds = 0;
      late FlowTheme resolved;
      final dependent = Builder(
        builder: (context) {
          builds++;
          resolved = FlowTheme.of(context);
          return const SizedBox();
        },
      );
      Widget scope(FlowTheme data) =>
          FlowThemeScope(data: data, child: dependent);

      await tester.pumpWidget(scope(const FlowTheme.dark()));
      expect(builds, 1);

      // A new instance with the same values is not a change.
      await tester.pumpWidget(scope(const FlowTheme.dark().copyWith()));
      expect(builds, 1);

      await tester.pumpWidget(
        scope(const FlowTheme.dark().copyWith(edge: _red)),
      );
      expect(builds, 2);
      expect(resolved.edge, _red);
    });

    testWidgets('InheritedTheme.capture carries the palette out of the tree', (
      tester,
    ) async {
      final palette = const FlowTheme.dark().copyWith(edge: _red);
      late CapturedThemes captured;

      await tester.pumpWidget(
        FlowThemeScope(
          data: palette,
          child: Builder(
            builder: (context) {
              captured = InheritedTheme.capture(from: context, to: null);
              return const SizedBox();
            },
          ),
        ),
      );

      // Rebuild outside the scope, as a route or overlay entry would be.
      late FlowTheme resolved;
      await tester.pumpWidget(
        captured.wrap(
          Builder(
            builder: (context) {
              resolved = FlowTheme.of(context);
              return const SizedBox();
            },
          ),
        ),
      );

      expect(resolved, palette);
    });
  });

  group('NodeFlow theme resolution', () {
    testWidgets('theme:null resolves the background from the FlowThemeScope', (
      tester,
    ) async {
      final controller = FlowController<String, String>();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        host(
          FlowThemeScope(
            data: const FlowTheme.dark().copyWith(background: _green),
            // theme omitted -> resolves from the scope above.
            child: _canvas(controller),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(_background(_green), findsOneWidget);
    });

    testWidgets('with no scope and no theme it paints the dark palette', (
      tester,
    ) async {
      final controller = FlowController<String, String>();
      addTearDown(controller.dispose);

      await tester.pumpWidget(host(_canvas(controller)));
      await tester.pumpAndSettle();

      expect(_background(const FlowTheme.dark().background), findsOneWidget);
    });

    testWidgets('an explicit theme wins over the scope', (tester) async {
      final controller = FlowController<String, String>();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        host(
          FlowThemeScope(
            data: const FlowTheme.dark().copyWith(background: _green),
            child: _canvas(
              controller,
              theme: const FlowTheme.dark().copyWith(background: _red),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(_background(_red), findsOneWidget);
      expect(_background(_green), findsNothing);
    });

    testWidgets('rebuilding with an equal theme does not repaint the grid', (
      tester,
    ) async {
      final controller = FlowController<String, String>();
      addTearDown(controller.dispose);
      // A fresh instance per build, as an app that maps its design tokens to
      // a FlowTheme inside build() produces.
      Widget app({double gridGap = 32}) => host(
        _canvas(
          controller,
          theme: const FlowTheme.dark().copyWith(gridGap: gridGap),
        ),
      );

      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      final grid = tester.renderObject<RenderCustomPaint>(
        find.byWidgetPredicate(
          (widget) => widget is CustomPaint && widget.painter is GridPainter,
        ),
      );
      expect(grid.debugNeedsPaint, isFalse);

      // Rebuild and lay out, stopping before the paint phase.
      await tester.pumpWidget(app(), phase: EnginePhase.layout);
      expect(grid.debugNeedsPaint, isFalse);

      await tester.pumpWidget(app(gridGap: 48), phase: EnginePhase.layout);
      expect(grid.debugNeedsPaint, isTrue);
      await tester.pump();
    });

    testWidgets('a mounted canvas follows scope changes and theme hand-offs', (
      tester,
    ) async {
      final controller = FlowController<String, String>();
      addTearDown(controller.dispose);
      Widget app({required Color scope, FlowTheme? theme}) => host(
        FlowThemeScope(
          data: const FlowTheme.dark().copyWith(background: scope),
          child: _canvas(controller, theme: theme),
        ),
      );
      const blue = Color(0xFF2244CC);
      State state() => tester.state(find.byType(NodeFlow<String, String>));

      const explicit = FlowTheme(background: _red);

      // Mounted with an explicit theme: the scope is ignored.
      await tester.pumpWidget(app(scope: _green, theme: explicit));
      await tester.pumpAndSettle();
      final mounted = state();
      expect(_background(_red), findsOneWidget);
      expect(_background(_green), findsNothing);

      // Dropping the explicit theme hands the canvas to the scope...
      await tester.pumpWidget(app(scope: _green));
      await tester.pump();
      expect(_background(_green), findsOneWidget);
      expect(_background(_red), findsNothing);

      // ...whose later changes it follows.
      await tester.pumpWidget(app(scope: blue));
      await tester.pump();
      expect(_background(blue), findsOneWidget);
      expect(_background(_green), findsNothing);

      // An explicit theme takes over again and outlasts a scope change.
      await tester.pumpWidget(app(scope: blue, theme: explicit));
      await tester.pump();
      expect(_background(_red), findsOneWidget);
      await tester.pumpWidget(app(scope: _green, theme: explicit));
      await tester.pump();
      expect(_background(_red), findsOneWidget);
      expect(_background(_green), findsNothing);

      // Removing it picks up the scope's current palette.
      await tester.pumpWidget(app(scope: _green));
      await tester.pump();
      expect(_background(_green), findsOneWidget);
      expect(_background(_red), findsNothing);

      // All of that happened on one State: nothing was remounted.
      expect(identical(state(), mounted), isTrue);
    });
  });
}
