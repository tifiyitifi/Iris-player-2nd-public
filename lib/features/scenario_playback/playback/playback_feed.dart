import 'package:iris/features/scenario_playback/playback/playback_provider.dart';
import 'package:iris/models/file.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/store/use_play_queue_store.dart';

/// Sink for the entry a [ScenarioPlaybackProvider] resolved to.
///
/// The provider owns the scenario BOOKKEEPING (which occurrence is current,
/// where it sits in the effective stream); the feed owns WHO plays it. The
/// foreground feeds the shared play queue; the seam keeps tests and other
/// foreground sinks from having to build a play queue.
abstract interface class PlaybackFeed {
  /// Arms autoplay for the next feed (the player hook reads this flag).
  Future<void> autoplay();

  /// Hands [entry] to the player.
  Future<void> feed(PlaybackEntry entry, {bool autoplay = true});
}

/// The foreground feed: the unified play queue plus the autoplay flag.
class QueuePlaybackFeed implements PlaybackFeed {
  const QueuePlaybackFeed();

  @override
  Future<void> autoplay() => useAppStore().updateAutoPlay(true);

  @override
  Future<void> feed(PlaybackEntry entry, {bool autoplay = true}) =>
      usePlayQueueStore().update(
        playQueue: [PlayQueueItem(file: entry.file, index: 0)],
        index: 0,
      );
}
