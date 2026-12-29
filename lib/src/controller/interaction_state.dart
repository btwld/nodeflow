/// The canvas' current pointer-interaction mode.
///
/// Pan and zoom leave the controller in [idle]. A node drag, connection
/// drag, or marquee suppresses pan and zoom.
enum FlowInteractionMode {
  /// No active pointer interaction.
  idle,

  /// Legacy pan and zoom mode. The canvas stays in [idle] during navigation.
  @Deprecated(
    'Pan and zoom stay idle. Listen to FlowController.viewport for changes.',
  )
  panning,

  /// One or more nodes are being dragged.
  draggingNode,

  /// A connection is being drawn.
  draggingConnection,

  /// A marquee (rubber-band) selection is in progress.
  marquee,
}
