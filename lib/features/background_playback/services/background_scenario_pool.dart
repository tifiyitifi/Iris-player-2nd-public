import 'package:iris/features/background_playback/engine/background_queue_logic.dart';
import 'package:iris/features/background_playback/services/background_file_builder.dart';
import 'package:iris/features/background_playback/services/current_foreground_media_key.dart';
import 'package:iris/features/media_library/model/media_lib/media_node.dart';
import 'package:iris/features/scenario_playback/actions/scenario_playback_common.dart';
import 'package:iris/features/scenario_playback/model/domain/effective_playback_item.dart';
import 'package:iris/features/scenario_playback/model/domain/playback_occurrence_id.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_state.dart';
import 'package:iris/features/scenario_playback/resolver/scenario_resolver.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/models/file.dart';
import 'package:iris/models/storages/storage.dart';
import 'package:iris/utils/path_conv.dart';

/// A WINDOW over the 副音 queue.
///
/// 副音 never materializes the whole list into its queue: the runtime holds one
/// page of its background scenario around the position it is playing, plus the
/// offset that page starts at ([start]) and the total stream size ([total]) so
/// step/jump can wrap and slide.
///
/// [focusIndex] / [focusKey] describe the item the workspace remembered (or -1
/// / null when nothing is remembered): [focusKey] is the remembered item's
/// canonical media key, which is what a caller feeds into
/// `BackgroundQueueLogic.pickStartIndex` — the offset is only meaningful
/// against THIS page, the key is not.
class BgQueueWindow {
  const BgQueueWindow({
    required this.files,
    required this.start,
    required this.total,
    this.focusIndex = -1,
    this.focusKey,
  });

  final List<FileItem> files;
  final int start;
  final int total;

  /// Offset of the remembered item inside [files], or -1.
  final int focusIndex;

  /// Canonical media key of the remembered item, or null.
  final String? focusKey;

  /// A caller-supplied plain list, treated as a window at the head.
  factory BgQueueWindow.ofList(List<FileItem> files) =>
      BgQueueWindow(files: files, start: 0, total: files.length);
}

/// The 副音 queue, read as bounded pages of the 副音 workspace's OWN scenario.
///
/// 副音 is a second instance of the scenario mechanism (ADR 0025): its
/// workspace owns sources, sort, shuffle, dedup and excludes, and this pool
/// reads them through the SAME `resolvePageFor` the foreground queue uses. No
/// tag-view shortcut is left.
///
/// [pool] is unguarded (the foreground's own file is a legitimate member — the
/// 「音库」gesture tags the file you are watching for the NEXT foreground);
/// [guardedPool] applies the double-play guard for foreground-facing consumers.
class BackgroundScenarioPool {
  BackgroundScenarioPool();

  /// Window size: one page of the resolved scenario. This is the part the
  /// runtime holds.
  static const int defaultCap = 400;

  static BackgroundScenarioPool? _shared;
  static BackgroundScenarioPool get shared =>
      _shared ??= BackgroundScenarioPool();

  /// Resolves ONE page of the 副音 workspace's scenario.
  ///
  /// The workspace's own definition (sources, sort, order, seed, dedup,
  /// excludes) drives the read exactly like it drives the foreground queue;
  /// there is no 副音-specific view override left (ADR 0033).
  Future<ScenarioResolvePage> resolvePage(int page, int size) async {
    final bg = await ensureBackgroundPlaybackWorkspace();
    return _resolvePageOf(bg.id, page, size);
  }

  static Future<ScenarioResolvePage> _resolvePageOf(
    String scenarioId,
    int page,
    int size,
  ) {
    return usePlaybackScenarioStore().resolvePageFor(
      scenarioId,
      page: page,
      pageSize: size,
    );
  }

  /// Global queue position of [file] in the 副音 view, or null when it is not
  /// in it (or the scenario DB is unavailable).
  ///
  /// Bounded: the derived index answers occurrence → display position without
  /// walking the stream (the legacy walk is the resolver's own fallback).
  Future<int?> indexOf(FileItem file) async {
    final bg = await ensureBackgroundPlaybackWorkspace();
    return _indexIn(bg.id, file);
  }

  /// The window of the queue, centred on [aroundFile] (exact identity, used
  /// after an ORDER CHANGE where a numeric index is stale), else on [around]
  /// (a GLOBAL scenario index in the current view), else on the position the
  /// workspace remembered, else the head.
  ///
  /// [BgQueueWindow.focusKey] still reports the REMEMBERED item, so a caller
  /// can order its preferences (playing item first, remembered position second)
  /// without a second resolve.
  Future<BgQueueWindow> window({
    int size = defaultCap,
    int? around,
    FileItem? aroundFile,
  }) async {
    final bg = await ensureBackgroundPlaybackWorkspace();
    final state = await _stateOf(bg.id);
    final remembered = state?.currentPlaybackOccurrence;
    final rememberedKey = remembered == null
        ? null
        : canonicalKey(remembered.storageId, remembered.path);

    int? anchor;
    if (aroundFile != null) anchor = await _indexIn(bg.id, aroundFile);
    anchor ??= around;
    if (anchor == null && remembered != null) {
      anchor = await _locateIn(bg.id, remembered);
    }
    anchor ??= state?.currentVirtualPos;
    if (anchor == null || anchor < 0) anchor = 0;

    var page = anchor ~/ size;
    var resolved = await _resolvePageOf(bg.id, page, size);
    // A stale anchor can point past the end: fall back to the last page so the
    // window is never empty while the queue has items.
    if (resolved.items.isEmpty && resolved.totalItems > 0 && page > 0) {
      page = (resolved.totalItems - 1) ~/ size;
      resolved = await _resolvePageOf(bg.id, page, size);
    }
    final focus = rememberedKey == null
        ? -1
        : resolved.items.indexWhere((it) {
            final media = it.media;
            return media is MediaFile &&
                backgroundItemMediaKey(media) == rememberedKey;
          });
    return BgQueueWindow(
      files: _filesOf(resolved.items),
      start: page * size,
      total: resolved.totalItems,
      focusIndex: focus,
      focusKey: rememberedKey,
    );
  }

  /// The window (page) that CONTAINS the global index [index] — the slide
  /// target when a step/jump lands outside the window currently held by the
  /// runtime.
  Future<BgQueueWindow> windowAt(int index, {int size = defaultCap}) async {
    final page = index < 0 ? 0 : index ~/ size;
    final resolved = await resolvePage(page, size);
    final start = page * size;
    if (start >= resolved.totalItems) {
      return BgQueueWindow(
          files: const [], start: start, total: resolved.totalItems);
    }
    return BgQueueWindow(
      files: _filesOf(resolved.items),
      start: start,
      total: resolved.totalItems,
    );
  }

  /// The active background workspace's resolved head, as playback files.
  ///
  /// Kept for consumers that only need the file list (the picker, the live
  /// reconcile); the playback runtime uses [window] so it also learns where the
  /// list starts.
  Future<List<FileItem>> pool({int cap = defaultCap}) async =>
      (await window(size: cap)).files;

  /// [pool] with the foreground double-play guard applied — the shape every
  /// foreground-facing consumer wants (playback launch, the editor's prev/next,
  /// the picker, the browse surface).
  Future<List<FileItem>> guardedPool({int cap = defaultCap}) async {
    final files = await pool(cap: cap);
    final fgKey = excludedForegroundKey();
    if (fgKey == null) return List<FileItem>.of(files);
    return [
      for (final f in files)
        if (backgroundMediaKey(f) != fgKey) f,
    ];
  }

  /// No-op. Pages are resolved on demand from the scenario; a source or
  /// membership change is announced through the scenario's own revision. Kept
  /// so the refresh/launch call sites keep their explicit "re-resolve"
  /// affordance.
  void invalidate() {}

  static Future<ScenarioState?> _stateOf(String scenarioId) async {
    try {
      return await usePlaybackScenarioStore().getState(scenarioId);
    } catch (_) {
      return null;
    }
  }

  static Future<int?> _indexIn(String scenarioId, FileItem file) =>
      _locateIn(
        scenarioId,
        PlaybackOccurrenceId(
          storageId: file.storageId,
          path: backgroundOccurrencePath(file),
          occurrenceIndex: 0,
        ),
      );

  static Future<int?> _locateIn(
    String scenarioId,
    PlaybackOccurrenceId occurrence,
  ) async {
    try {
      final item =
          await usePlaybackScenarioStore().resolver.resolveItemByOccurrenceFor(
                scenarioId: scenarioId,
                occurrence: occurrence,
              );
      return item?.virtualIndex;
    } catch (_) {
      return null;
    }
  }

  /// Playback files of a resolved page.
  ///
  /// Every item is a real single file (VM overlay stays off for 副音), so a
  /// non-file item is skipped defensively. The storage lookup is memoized per
  /// storageId: a page holds one storage in practice, and the lookup is a
  /// linear scan.
  static List<FileItem> _filesOf(Iterable<EffectivePlaybackItem> items) {
    final out = <FileItem>[];
    final storages = <String, Storage?>{};
    for (final item in items) {
      final media = item.media;
      if (media is MediaFile) {
        out.add(backgroundFileItemFromMediaFile(media, storages: storages));
      }
    }
    return out;
  }
}

/// Backwards-compatible alias for the retired `guardedBgPool()`.
Future<List<FileItem>> guardedBgPool() =>
    BackgroundScenarioPool.shared.guardedPool();

