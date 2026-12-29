# node_flow example

A runnable demo of the [node_flow](https://pub.dev/packages/node_flow) canvas
with four pages:

- **01 · Static camera** — a three-node graph with pan / zoom / fit.
- **02 · Editing** — node dragging, selection, marquee, snap guides, focus, status, and detail actions.
- **03 · Edges** — animated dashed Bézier edges, branch handles, accents and a warning badge.
- **04 · Connect** — ports, drag-to-connect, app-side validation, dedupe.

The page chrome uses [Remix](https://pub.dev/packages/remix) `1.0.0-rc.7` and
its icon font on a plain `WidgetsApp`. `lib/demo_shell.dart` holds the styles.
Remix needs Flutter 3.44 or later, so this example does too. The `node_flow`
package depends only on the Flutter SDK and supports Flutter 3.41. To work on
the package with Flutter 3.41 to 3.43, run `flutter pub get --no-example` and
`flutter test --no-pub` in the repository root.

Run the demo from `example/`.

```sh
flutter run
```

## Data updates and navigation

On **02 · Editing**, use **Focus Alpha** to center that node without changing
zoom. **Toggle Alpha status** switches its card between Idle and Running through
`updateNodeData`. Selection and node position survive the update. Both controls
do nothing if Alpha has been deleted. Double-click or right-click a node to
open a Remix details dialog. Embedded buttons keep their own gestures.

The Connect demo uses `isValidConnection` to keep occupied inputs from being
highlighted or accepted. Its `onConnect` handler checks the same rule again
before calling `addEdge`.

On **03 · Edges**, the TRUE/FALSE labels belong to branch ports.
`FlowEdge.label` stores application metadata.

## Browser integration tests

The web suites use Flutter's SDK `integration_test` runner and a local
ChromeDriver on port 4444. Install a matching Chrome and ChromeDriver pair,
then start ChromeDriver in another terminal:

```sh
chromedriver --port=4444
```

Set `CHROME_EXECUTABLE` to the matching Chrome executable (including when it
is not the system default). From `example/`, run the smoke and functional suites:

```sh
flutter pub get
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/app_smoke_test.dart -d web-server --chrome-binary="$CHROME_EXECUTABLE" --headless --browser-dimension=1600x1024@1
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/workflow_test.dart -d web-server --chrome-binary="$CHROME_EXECUTABLE" --headless --browser-dimension=1600x1024@1
```

The lifecycle suite compares cropped Chrome screenshots and is pinned to
Flutter 3.44.0, Chrome/ChromeDriver 154.0.8037.57, and device pixel ratio 1.
Run it with:

```sh
flutter drive --driver=test_driver/lifecycle_driver.dart --target=integration_test/lifecycle_test.dart -d web-server --chrome-binary="$CHROME_EXECUTABLE" --headless --browser-dimension=1600x1024@1
```

The visual driver saves PNGs in `build/integration_artifacts/`. It checks that
graph changes alter minimap or edge pixels while a static canvas region stays
unchanged; changing the browser size or pixel ratio invalidates its crop
mapping. The CI browser jobs save command logs and upload these artifacts on
failure, with seven-day retention. The suites exercise desktop Chrome mouse and keyboard input; they do
not establish native touch, trackpad, or IME behavior.
