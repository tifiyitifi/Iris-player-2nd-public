/// How long a picture adjustment lives.
///
/// Runtime-only like the adjustment itself: the scope never survives an app
/// restart, it only decides what happens when the media changes during the
/// current run.
enum VideoTransformScope {
  /// Only the playback on screen now; the next media starts neutral.
  once,

  /// Every playback until the user resets; the next video keeps the picture.
  always,
}
