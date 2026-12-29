/// NodeFlow — a React-Flow-style node canvas for Flutter.
///
/// The canvas is domain-agnostic: node visuals come from the app through a
/// `nodeBuilder`, node data is generic, and serialization stays with the
/// caller. Rendering is layered (grid, edges, nodes, overlays) with
/// read-only `ValueListenable` views of controller state and per-node notifiers.
library;

// Models
export 'src/models/connection.dart'
    show FlowConnectionRequest, FlowPortAnchor, PendingConnection;
export 'src/models/coordinates.dart'
    show
        GraphOffset,
        GraphPosition,
        GraphPositionOffsetExtension,
        GraphRect,
        ScreenOffset,
        ScreenPosition,
        ScreenPositionOffsetExtension,
        ScreenRect;
export 'src/models/flow_edge.dart' show FlowEdge;
export 'src/models/flow_node.dart' show FlowNode;
export 'src/models/flow_port.dart'
    show FlowPort, PortKind, PortSide, PortVisual;
export 'src/models/flow_viewport.dart' show FlowViewport;

// Controller
export 'src/controller/alignment_snap.dart' show FlowAlignmentGuide;
export 'src/controller/flow_controller.dart' show FlowController;
export 'src/controller/interaction_state.dart' show FlowInteractionMode;

// Edges (path math + public style seam)
export 'src/edges/edge_path.dart'
    show
        EdgePathMath,
        kDefaultCornerRadius,
        kDefaultEdgeCurvature,
        kDefaultPortExtension;
export 'src/edges/edge_style.dart'
    show EdgeGeometry, FlowEdgeStyle, FlowEdgeStyleGeometry;
export 'src/edges/path_segments.dart'
    show CubicSegment, PathSegment, QuadraticSegment, StraightSegment;

// Geometry
export 'src/geometry/port_anchor.dart' show portAnchor;

// Rendering
export 'src/render/flow_canvas.dart' show NodeFlow;
export 'src/render/minimap.dart' show Minimap;

// Theme
export 'src/theme/flow_theme.dart' show FlowTheme, FlowThemeScope;
