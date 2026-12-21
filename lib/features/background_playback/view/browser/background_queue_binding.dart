import 'dart:async';

import 'package:flutter/material.dart';
import 'package:iris/features/background_playback/engine/background_queue_logic.dart';
import 'package:iris/features/background_playback/model/background_playback_state.dart';
import 'package:iris/features/background_playback/services/background_scenario_pool.dart';
import 'package:iris/features/background_playback/services/current_bg_resolver.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/features/media_library/model/media_lib/media_node.dart';
import 'package:iris/features/paginated_browser/models/generic_browser_models.dart';
import 'package:iris/features/scenario_playback/actions/scenario_playback_common.dart';
import 'package:iris/features/scenario_playback/model/domain/effective_playback_item.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_surface_policy.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_surface_target.dart';
import 'package:iris/features/scenario_playback/resolver/scenario_resolver.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/features/scenario_playback/view/queue/scenario_queue_binding.dart';
import 'package:iris/models/file.dart';
import 'package:iris/utils/get_localizations.dart';
import 'package:iris/utils/path_conv.dart';
import 'package:iris/widgets/dialogs/show_message_dialog.dart';

/// The 副音 instance's queue binding.
///
/// Its list is the 副音 workspace's scenario (real single files), its current
/// item is the file the ENGINE is actually sounding (a mapped segment outranks
/// the natural queue slot), and a tap goes through `jumpToOccurrence` so the
/// runtime's window slides onto a row outside it.
class BackgroundQueueBinding implements ScenarioQueueBinding {
  BackgroundQueueBinding({required this.scenarioId}) {
    final bg = useBackgroundPlaybackStore();
    _lastKey = _currentKeyOf(bg.state);
    _lastDurationFp = _durationFingerprint(bg.state);
    _bgSub = bg.stream.listen(_onBgState);
  }

  final String scenarioId;

  BackgroundPlaybackStore get _bg => useBackgroundPlaybackStore();
  PlaybackScenarioStore get _store => usePlaybackScenarioStore();

  StreamSubscription<BackgroundPlaybackState>? _bgSub;
  final _revisions =
      StreamController<ScenarioQueueRevision>.broadcast(sync: true);
  String? _lastKey;
  String _lastDurationFp = '';

  void _onBgState(BackgroundPlaybackState s) {
    final key = _currentKeyOf(s);
    if (key != _lastKey) {
      _lastKey = key;
      _revisions.add(ScenarioQueueRevision.identity);
    }
    final fp = _durationFingerprint(s);
    if (fp == _lastDurationFp) return;
    _lastDurationFp = fp;
    // Skip the mid-pass publish: the rows cannot read the outcome yet. The
    // pass's closing publish resolves the page exactly once.
    if (!s.bgDurationProbing) _revisions.add(ScenarioQueueRevision.rows);
  }

  FileItem? _currentFileOf(BackgroundPlaybackState s) {
    FileItem? natural;
    if (s.currentIndex >= 0 && s.currentIndex < s.queue.length) {
      natural = s.queue[s.currentIndex];
    }
    // Same precedence as the rest of the app (mapped segment outranks the
    // natural queue entry): a mapping-driven track is the audible one, so the
    // row highlight must follow it, not the queue slot it replaced.
    return resolveCurrentBgFile(
      mappedFile: s.mappedFile,
      engineFile: null,
      naturalFile: natural,
    );
  }

  String? _currentKeyOf(BackgroundPlaybackState s) {
    final file = _currentFileOf(s);
    return file == null ? null : backgroundMediaKey(file);
  }

  /// The 时长探测 state the rows must repaint on (the row decoration reads the
  /// failed/unknown sets and the in-flight flag).
  ///
  /// Keys are length-prefixed instead of comma-joined: a media key is a path,
  /// so a name containing the separator could otherwise make two different
  /// sets produce the same fingerprint and the rows would never repaint.
  String _durationFingerprint(BackgroundPlaybackState s) {
    String setOf(Iterable<String> keys) {
      final sorted = keys.toList()..sort();
      return sorted.map((k) => '${k.length}:$k').join('|');
    }

    return '${s.bgDurationProbing ? 1 : 0}#'
        '${setOf(s.bgDurationFailedKeys)}#'
        '${setOf(s.bgDurationUnknownKeys)}';
  }

  /// The canonical media key of [item], in the SAME space the duration probe
  /// and the runtime timeline publish ([backgroundMediaKey]).
  String _keyOf(EffectivePlaybackItem item) {
    final f = item.media.maybeMap(file: (v) => v, orElse: () => null);
    if (f == null) {
      return canonicalKey(item.occurrenceId.storageId, item.occurrenceId.path);
    }
    return canonicalProgressKey(f.storageId, f.path, uri: f.uri);
  }

  /// Duration resolution state of one row: `ok` when the DB (or the live
  /// engine) already carries it, otherwise WHY it is missing. A row without a
  /// duration cannot be aligned, so it must read as a problem, never as a
  /// plausible "0:00".
  _BgDurationState _durationState(EffectivePlaybackItem item) {
    final f = item.media.maybeMap(file: (v) => v, orElse: () => null);
    final d = f?.durationMs;
    if (d != null && d > 0) return _BgDurationState.ok;
    final s = _bg.state;
    final key = _keyOf(item);
    if (s.bgDurationFailedKeys.contains(key)) {
      return _BgDurationState.failed;
    }
    if (s.bgDurationProbing) return _BgDurationState.probing;
    return _BgDurationState.unknown;
  }

  /// Explains a row's unresolved duration and offers a retry.
  Future<void> _showDurationDialog(
    BuildContext context,
    EffectivePlaybackItem item,
  ) async {
    final t = getLocalizations(context);
    final failed = _durationState(item) == _BgDurationState.failed;
    final key = _keyOf(item);
    final retry = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(
          Icons.error_outline_rounded,
          color: Theme.of(dialogContext).colorScheme.error,
        ),
        title: Text(t.bg_duration_failed_title),
        content: Text(
          failed
              ? t.bg_duration_failed_body(item.media.name)
              : t.bg_duration_unknown_body(item.media.name),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(t.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(t.bg_duration_retry),
          ),
        ],
      ),
    );
    if (retry == true) _bg.retryBgDuration(key);
  }

  @override
  ScenarioSurfaceTarget get target => ScenarioSurfaceTarget.background;

  @override
  ScenarioSurfacePolicy get policy => ScenarioSurfacePolicy.background;

  @override
  bool get vmEnabled => false;

  @override
  bool get tagViewEnabled => false;

  @override
  Future<ScenarioResolvePage> resolvePage({
    required int page,
    required int pageSize,
  }) async {
    // Resolve is read-only: the source rows are synced on explicit events,
    // never by a page read (ADR 0042).
    final bg = await ensureBackgroundPlaybackWorkspace();
    return _store.resolvePageFor(bg.id, page: page, pageSize: pageSize);
  }

  @override
  String? currentMediaKey(BuildContext context) => _currentKeyOf(_bg.state);

  @override
  String? currentIdentity() => _currentKeyOf(_bg.state);

  @override
  bool rowOwnsCurrent(EffectivePlaybackItem item, String currentKey) {
    if (_keyOf(item) != currentKey) return false;
    final s = _bg.state;
    // The duplicate policy can put one file in the list twice: only the
    // window slot tells the copies apart. A mapped segment has no stable
    // slot of its own, so there the key match is all the binding knows.
    if (s.mappedFile != null) return true;
    return item.virtualIndex == s.queueWindowStart + s.currentIndex;
  }

  @override
  Future<int?> currentGlobalIndex() async {
    final s = _bg.state;
    final file = _currentFileOf(s);
    if (file == null) return null;
    // The window slot is occurrence-aware; the pool lookup knows only the
    // FILE and would answer the FIRST copy of a duplicated entry. A mapped
    // segment is not a window slot, so it keeps the pool lookup.
    if (s.mappedFile == null) return s.queueWindowStart + s.currentIndex;
    // The contract is the WHOLE-list 0-based position; the pool locates it in
    // the scenario without walking the stream (bounded occurrence recovery).
    return BackgroundScenarioPool.shared.indexOf(file);
  }

  @override
  Scenario? get saveWorkspace =>
      _store.state.scenarios.where((s) => s.id == scenarioId).firstOrNull;

  @override
  Stream<ScenarioQueueRevision>? get revisions => _revisions.stream;

  @override
  Widget? buildItemLeadingExtra(
    BuildContext context,
    EffectivePlaybackItem item,
  ) {
    // An unresolved duration is a REAL problem (副音 cannot be aligned to the
    // video without it), so the row must not read as a normal track: a red
    // error icon for a failed probe, an hourglass while one is in flight.
    switch (_durationState(item)) {
      case _BgDurationState.failed:
        return Icon(
          Icons.error_outline_rounded,
          size: 18,
          color: Theme.of(context).colorScheme.error,
        );
      case _BgDurationState.probing:
      case _BgDurationState.unknown:
        return Icon(
          Icons.hourglass_empty_rounded,
          size: 18,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        );
      case _BgDurationState.ok:
        break;
    }
    // A video row must not read as just another audio track.
    final type = item.media.maybeMap(
      file: (f) => f.mediaType,
      orElse: () => null,
    );
    return Icon(
      type == MediaType.video ? Icons.videocam_rounded : Icons.audio_file_rounded,
      size: 18,
    );
  }

  @override
  Widget? buildItemSubtitleOverride(
    BuildContext context,
    EffectivePlaybackItem item,
  ) {
    final theme = Theme.of(context);
    switch (_durationState(item)) {
      case _BgDurationState.ok:
        // The shared meta row is the better subtitle when nothing is wrong.
        return null;
      case _BgDurationState.failed:
        return Text(
          getLocalizations(context).bg_duration_failed,
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.error),
        );
      case _BgDurationState.probing:
        return Text(
          getLocalizations(context).bg_duration_probing,
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        );
      case _BgDurationState.unknown:
        return Text(
          getLocalizations(context).bg_duration_unknown,
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        );
    }
  }

  @override
  List<GenericItemAction<EffectivePlaybackItem>> getItemTrailingExtras(
    BuildContext context,
    EffectivePlaybackItem item,
  ) {
    if (_durationState(item) == _BgDurationState.ok) return const [];
    // One entry per row: explains WHY the duration is missing and offers the
    // retry, instead of a silent no-op.
    return [
      GenericItemAction<EffectivePlaybackItem>(
        label: getLocalizations(context).bg_duration_retry,
        icon: const Icon(Icons.refresh_rounded),
        onPressed: (ctx, _) => unawaited(_showDurationDialog(ctx, item)),
      ),
    ];
  }

  @override
  Future<void> playItem(
    BuildContext context,
    EffectivePlaybackItem item,
  ) async {
    final outcome = await _bg.jumpToOccurrence(
      virtualIndex: item.virtualIndex,
      mediaKey: _keyOf(item),
      userInitiated: true,
    );
    if (outcome == BgJumpOutcome.refusedForegroundFile) {
      if (!context.mounted) return;
      final t = getLocalizations(context);
      await showMessageDialog(
        Navigator.of(context, rootNavigator: true),
        title: t.bg_queue_same_file_title,
        message: t.bg_queue_same_file_body,
        type: MessageDialogType.info,
      );
      return;
    }
    if (outcome == BgJumpOutcome.ignored) {
      // The stream moved under the row (a membership write, a shuffle, a
      // window rebuild): the identity check refused the jump. Signal a
      // re-resolve so every open queue shows where the entries are NOW.
      await _store.notifyQueueRefetch();
    }
  }

  @override
  Future<void> onSurfaceOrderChanged() =>
      // The shared menu writes the scenario row directly: refresh the cached
      // repeat/shuffle mirror AND reload the runtime window in the new order.
      _bg.onSurfaceOrderChanged(scenarioId);

  @override
  Future<void> syncAfterQueueMutation() async {
    // The 副音 runtime owns its queue (ADR 0043): the source revision is what
    // its queue-sync observer reconciles from - it rebuilds the window around
    // the playing file and pauses when that file left the pool. Revalidating
    // the foreground provider here advanced an UNRELATED instance while the
    // 副音 engine kept the removed entry.
    await _store.notifyQueueRefetch();
  }

  @override
  void dispose() {
    _bgSub?.cancel();
    _bgSub = null;
    unawaited(_revisions.close());
  }
}

/// How well a 副音 queue row's duration is resolved. Drives the row decoration:
/// anything but [ok] means the alignment cannot map this file.
enum _BgDurationState {
  /// The DB (or the live engine) already carries a usable duration.
  ok,

  /// A probe pass could not resolve it (or its write-back hit no DB row).
  failed,

  /// A probe pass is in flight.
  probing,

  /// Still missing: not (yet) probed, or a network storage the probe skips.
  unknown,
}
