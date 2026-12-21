/// Display layout of the 副音 (background) video surface while
/// [BackgroundPlaybackState.showBgVideo] is on.
///
/// - [fullscreen]: the 副音 picture covers the player area while the DISPLAY
///   target is 副音 (sub_media §5.3).
/// - [pip]: the 副音 picture floats in a corner window over the foreground.
/// - [split]: the foreground and 副音 pictures share the area along
///   [BackgroundPlaybackState.bgSplitAxis].
///
/// The geometry lives in `services/bg_surface_layout.dart`; the persisted
/// choice is a shared-KV field of the background playback state.
enum BgVideoLayout {
  fullscreen,
  pip,
  split,
}
