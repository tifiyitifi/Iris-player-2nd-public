/// Where the picture-in-picture 副音 window sits inside the player area.
///
/// The window is a fixed fraction of the area ([BackgroundPlaybackState
/// .bgPipSizePercent]); this enum only decides the 3x3 anchor cell, with a
/// small inset from the edge cells so the window never touches the border.
enum BgPipAnchor {
  topLeft,
  topCenter,
  topRight,
  centerLeft,
  center,
  centerRight,
  bottomLeft,
  bottomCenter,
  bottomRight,
}
