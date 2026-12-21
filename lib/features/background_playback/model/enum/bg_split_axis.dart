/// Orientation of the 副音 split layout.
///
/// [horizontal] places the two pictures side by side (foreground left,
/// 副音 right); [vertical] stacks them (foreground top, 副音 bottom). The
/// primary pane keeps [BackgroundPlaybackState.bgSplitPrimaryPercent] of the
/// usable axis and the secondary pane takes the rest.
enum BgSplitAxis {
  horizontal,
  vertical,
}
