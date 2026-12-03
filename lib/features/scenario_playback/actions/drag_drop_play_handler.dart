import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show immutable, visibleForTesting;
import 'package:flutter/widgets.dart' show BuildContext, Navigator;
import 'package:iris/features/media_library/model/enum/basic_enum.dart'
    show SortDirection;
import 'package:iris/features/media_library/model/enum/media_lib_sources.dart'
    show MediaSourceKind;
import 'package:iris/features/media_library/model/enum/media_node.dart'
    show MediaNodeKind;
import 'package:iris/features/media_library/model/media_lib/media_node.dart'
    show MediaNode, MediaType;
import 'package:iris/features/meta_settings/engine/browse_media_scope.dart'
    show scopeMediaTypes;
import 'package:iris/features/meta_settings/engine/browse_scope_snapshot.dart'
    show currentBrowseMediaScope;
import 'package:iris/features/scenario_playback/actions/scan_play_gate.dart';
import 'package:iris/features/scenario_playback/actions/explicit_file_probe.dart';
import 'package:iris/features/scenario_playback/actions/media_revision_actions.dart';
import 'package:iris/features/scenario_playback/actions/scenario_append_actions.dart';
import 'package:iris/features/scenario_playback/actions/scenario_override_actions.dart';
import 'package:iris/features/scenario_playback/actions/scenario_playback_actions.dart';
import 'package:iris/features/scenario_playback/model/enum/queue_reveal.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_placement.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_sort_field.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_source_kind.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/models/db/storage_path_codec.dart';
import 'package:iris/models/file.dart';
import 'package:iris/models/storages/local.dart' show getLocalStorages;
import 'package:iris/models/storages/storage.dart';
import 'package:iris/models/storages/volume_identity.dart';
import 'package:iris/models/store/app_state.dart' show BrowseMediaScope;
import 'package:iris/store/use_app_store.dart';
import 'package:iris/store/use_storage_store.dart';
import 'package:iris/store/warning_dialogs.dart';
import 'package:iris/utils/check_content_type.dart';
import 'package:iris/utils/get_localizations.dart';
import 'package:iris/utils/logger.dart';
import 'package:iris/utils/path_conv.dart';
import 'package:iris/widgets/dialogs/show_confirm_suppressible_dialog.dart';
import 'package:iris/widgets/dialogs/show_message_dialog.dart';
import 'package:iris/widgets/popups/storages/db/storages_utils/storage_utils.dart';

final _log = AreaKeyLog(LogKeys.legacyScenario);

/// Kind of a single dropped filesystem target after a stat.
enum DragDropEntryKind { directory, file, ignored }

/// Which play action a drop must perform, decided by the drop position inside
/// the player (PotPlayer-style):
///
/// - the top strip APPENDS to the play queue and its horizontal 35/30/35 bands
///   pick head / current-order / tail;
/// - the rest OVERRIDES playback.
enum DragDropZone {
  /// Top strip, left 35%: switch to the custom order and pin the batch to the
  /// queue head.
  appendHead,

  /// Top strip, middle 30%: keep the current order and merge the batch.
  appendMiddle,

  /// Top strip, right 35%: switch to the custom order and pin the batch to the
  /// queue tail.
  appendTail,

  /// Below the strip: override the workspace and play.
  override,
}

extension DragDropZoneX on DragDropZone {
  /// True for every append band (head / middle / tail).
  bool get isAppend => this != DragDropZone.override;

  /// The head/tail pinning this zone requests; null = the ordinary middle.
  ScenarioPlacement? get placement => switch (this) {
        DragDropZone.appendHead => ScenarioPlacement.head,
        DragDropZone.appendTail => ScenarioPlacement.tail,
        DragDropZone.appendMiddle || DragDropZone.override => null,
      };

  /// Which end an open queue view must reveal after this band's append
  /// (decision 0010). The middle band deliberately keeps the viewport.
  QueueReveal get reveal => switch (this) {
        DragDropZone.appendHead => QueueReveal.head,
        DragDropZone.appendTail => QueueReveal.tail,
        DragDropZone.appendMiddle || DragDropZone.override => QueueReveal.none,
      };
}

/// Default share of the player height that appends (PotPlayer uses 30%).
const double kDropAppendPercentDefault = 35;

/// Hard lower/upper bounds of the append-zone split, regardless of any
/// configured value.
const double kDropAppendPercentMin = 10;
const double kDropAppendPercentMax = 90;

/// Horizontal split of the append strip: left 35% head, middle 30% current
/// order, right 35% tail.
const double kDropAppendHeadFraction = 0.35;
const double kDropAppendTailFraction = 0.65;

/// Clamps a configured append-zone percentage into the hard bounds; a missing
/// value degrades to [kDropAppendPercentDefault].
double clampDropAppendPercent(double? value) => (value ?? kDropAppendPercentDefault)
    .clamp(kDropAppendPercentMin, kDropAppendPercentMax)
    .toDouble();

/// Pure zone decision for a drop. [localX]/[localY] are relative to the top-left
/// of the drop target and [boxWidth]/[boxHeight] are that target's size.
///
/// An unknown/zero size degrades to [DragDropZone.override] (the safe "play"
/// default); inside the top strip an unknown horizontal fraction degrades to the
/// middle band (the ordinary append).
DragDropZone resolveDropZone({
  required double localX,
  required double localY,
  required double boxWidth,
  required double boxHeight,
  required double appendPercent,
}) {
  if (boxHeight <= 0 ||
      !boxHeight.isFinite ||
      boxWidth <= 0 ||
      !boxWidth.isFinite) {
    return DragDropZone.override;
  }
  final threshold = clampDropAppendPercent(appendPercent) / 100.0;
  final fractionY = localY / boxHeight;
  if (fractionY.isNaN) return DragDropZone.override;
  if (fractionY >= threshold) return DragDropZone.override;
  final fractionX = localX / boxWidth;
  if (fractionX.isNaN) return DragDropZone.appendMiddle;
  if (fractionX < kDropAppendHeadFraction) return DragDropZone.appendHead;
  if (fractionX < kDropAppendTailFraction) return DragDropZone.appendMiddle;
  return DragDropZone.appendTail;
}

/// Pure classifier: a dropped target is a directory, a playable file, or
/// ignored. The filesystem kind is resolved by the CALLER (stat) and decides
/// FIRST — a directory named `Movie.2020` must never be mistaken for media by
/// an extension probe.
DragDropEntryKind classifyDropKind({
  required bool exists,
  required bool isDirectory,
}) {
  if (!exists) return DragDropEntryKind.ignored;
  return isDirectory ? DragDropEntryKind.directory : DragDropEntryKind.file;
}

/// Whether [contentType] can enter the play queue.
bool isPlayableContentType(ContentType contentType) =>
    contentType == ContentType.video || contentType == ContentType.audio;

/// Folds a path segment for case/separator-insensitive matching. Windows drive
/// letters and UNC hosts are case-insensitive; separators are already
/// normalized by [pathConv].
@visibleForTesting
String foldMatchSegment(String segment) => segment.toLowerCase();

/// Absolute match segments of a storage's base path (via [pathConv], so a UNC
/// shortcut's single `\\server\share` base expands to two comparable segments).
List<String> storageMatchSegments(Storage storage) =>
    pathConv(storage.basePath.join('/'));

/// A dropped path resolved against a storage. [relative] is the base-relative
/// segment list (empty = the storage root itself).
@immutable
class DragDropStorageMatch {
  const DragDropStorageMatch({required this.storage, required this.relative});

  final Storage storage;
  final List<String> relative;
}

/// Longest segment-prefix match of [absoluteSegments] against [storages].
///
/// Comparison is segment-wise and case-insensitive, so a dropped
/// `d:\movies\x.mkv` still matches the `D:` drive. The longest base wins, so a
/// UNC shortcut (`\\server\share`) beats a drive mapping when both could match.
/// Returns null when no storage's base path is a prefix.
DragDropStorageMatch? matchDropStorage({
  required List<String> absoluteSegments,
  required Iterable<Storage> storages,
}) {
  DragDropStorageMatch? best;
  var bestLength = -1;
  for (final storage in storages) {
    final base = storageMatchSegments(storage);
    if (base.isEmpty || base.length > absoluteSegments.length) continue;
    var isPrefix = true;
    for (var i = 0; i < base.length; i++) {
      if (foldMatchSegment(base[i]) !=
          foldMatchSegment(absoluteSegments[i])) {
        isPrefix = false;
        break;
      }
    }
    if (!isPrefix) continue;
    if (base.length > bestLength) {
      bestLength = base.length;
      best = DragDropStorageMatch(
        storage: storage,
        relative: absoluteSegments.sublist(base.length),
      );
    }
  }
  return best;
}

/// Raw storage path (base-prefixed) for [relative], matching the form the
/// storage browser and scanner use. Empty [relative] yields the storage base.
String rawStoragePath(Storage storage, List<String> relative) {
  final base = storage.basePath.join('/');
  if (relative.isEmpty) return base;
  return '$base/${relative.join('/')}';
}

/// A dropped directory, resolved to its owner storage.
@immutable
class DragDropResolvedDir {
  const DragDropResolvedDir({
    required this.storageId,
    required this.path,
    required this.relative,
  });

  final String storageId;

  /// Spec path (base-prefixed raw path); empty string = storage root.
  final String path;

  /// Base-relative segments (used for de-duplication / coverage checks).
  final List<String> relative;
}

/// A dropped media file, resolved to its owner storage.
@immutable
class DragDropResolvedFile {
  const DragDropResolvedFile({
    required this.rawPath,
    required this.storageId,
    required this.path,
    required this.relative,
    required this.contentType,
    required this.size,
    required this.modifiedAt,
  });

  final String rawPath;
  final String storageId;

  /// Base-prefixed raw path (used to build the DB node row).
  final String path;

  /// Base-relative segments (includes the file name).
  final List<String> relative;

  final ContentType contentType;

  /// File size in bytes (captured at classification time; the drop path must
  /// not stat the same file twice).
  final int size;

  /// Filesystem mtime (captured at classification time).
  final DateTime? modifiedAt;
}

/// De-duplicates directory specs by (storage, path), preserving first-seen
/// order.
///
/// Case folds only on a case-insensitive filesystem (Windows drive-letter /
/// UNC) so the same folder dropped twice in a different case collapses to one
/// row; POSIX/SAF/remote paths stay byte-exact, where case-only variants are
/// genuinely distinct folders.
List<DragDropResolvedDir> dedupeDropDirs(List<DragDropResolvedDir> dirs) {
  final seen = <String>{};
  final out = <DragDropResolvedDir>[];
  for (final dir in dirs) {
    final keyPath = pathRidesCaseInsensitiveFs(dir.path)
        ? dir.path.toLowerCase()
        : dir.path;
    if (seen.add('${dir.storageId}\u0000$keyPath')) out.add(dir);
  }
  return out;
}

/// Removes files already covered by a dropped directory (same storage and under
/// its subtree) so a file dropped alongside its parent folder never appears
/// twice in the queue.
List<DragDropResolvedFile> dropFilesNotCoveredByDirs({
  required List<DragDropResolvedFile> files,
  required List<DragDropResolvedDir> dirs,
}) {
  return [
    for (final file in files)
      if (!dirs.any((dir) => _coveredBy(file, dir))) file,
  ];
}

bool _coveredBy(DragDropResolvedFile file, DragDropResolvedDir dir) {
  if (file.storageId != dir.storageId) return false;
  if (dir.relative.length > file.relative.length) return false;
  // Fold case ONLY on a case-insensitive filesystem (Windows drive-letter /
  // UNC). On POSIX/SAF/remote, `A.mkv` and `a/` are genuinely different, so
  // folding there would wrongly mark the file as covered and drop it.
  final fold = pathRidesCaseInsensitiveFs(file.path) ||
      pathRidesCaseInsensitiveFs(dir.path);
  for (var i = 0; i < dir.relative.length; i++) {
    final d = dir.relative[i];
    final f = file.relative[i];
    if (fold ? d.toLowerCase() != f.toLowerCase() : d != f) {
      return false;
    }
  }
  return true;
}

/// Result of the browse-scope restriction pre-check.
@immutable
class DragDropScopeReport {
  const DragDropScopeReport({
    required this.restricted,
    required this.hasScopedMedia,
  });

  /// True when the requested scope hides at least one playable item.
  final bool restricted;

  /// True when at least one in-scope item survives (dirs or files).
  final bool hasScopedMedia;
}

/// Counts playable file nodes under a directory spec for a media-type filter.
typedef DropDirCount = Future<int> Function(
  DragDropResolvedDir dir,
  List<MediaType>? mediaTypes,
);

/// Browse-scope pre-check: a directory is restricted when its unscoped
/// playable count exceeds its scoped count; a file is restricted when its own
/// type is out of scope.
Future<DragDropScopeReport> evaluateDropScopeRestriction({
  required List<FileItem> files,
  required List<DragDropResolvedDir> dirs,
  required BrowseMediaScope scope,
  required DropDirCount countDir,
}) async {
  final allPlayable = const <MediaType>[MediaType.video, MediaType.audio];
  final scoped = scopeMediaTypes(scope) ?? allPlayable;
  var restricted = false;
  var hasScopedMedia = false;

  for (final dir in dirs) {
    final full = await countDir(dir, allPlayable);
    final within = await countDir(dir, scoped);
    if (within > 0) hasScopedMedia = true;
    if (full > within) restricted = true;
  }

  var inScopeFiles = 0;
  for (final file in files) {
    if (file.matchesBrowseScope(scope)) {
      inScopeFiles++;
    } else {
      restricted = true;
    }
  }
  if (inScopeFiles > 0) hasScopedMedia = true;

  return DragDropScopeReport(
    restricted: restricted,
    hasScopedMedia: hasScopedMedia,
  );
}

/// Routes a desktop drag-and-drop of files/directories into the
/// scenario-override playback path.
///
/// Dropped DIRECTORIES become recursive folder sources (their subtree is
/// scanned through the shared scan gate first); dropped FILES become explicit
/// items (indexed directly so the playability pre-check has DB rows). The
/// current browse media scope narrows what actually plays, with a suppressive
/// notice the first time content is filtered. [zone] selects the action: the
/// top strip appends to the queue, the rest overrides and plays. The handler is
/// self-contained so the scan gate's resume closure can simply re-run it with
/// the same paths and zone.
abstract final class DragDropPlayHandler {
  const DragDropPlayHandler._();

  static Future<void> handle(
    BuildContext context,
    List<String> rawPaths, {
    required DragDropZone zone,
  }) async {
    if (rawPaths.isEmpty) return;

    final classified = <_ClassifiedDrop>[];
    for (final raw in rawPaths) {
      var exists = false;
      var isDirectory = false;
      var size = 0;
      DateTime? modifiedAt;
      try {
        // One stat per dropped path: the type decides folder vs file, and the
        // same stat supplies size/mtime for the DB index (no second syscall).
        final stat = await FileStat.stat(raw);
        exists = stat.type != FileSystemEntityType.notFound;
        isDirectory = stat.type == FileSystemEntityType.directory;
        size = stat.size;
        modifiedAt = stat.modified;
      } catch (_) {
        exists = false;
      }
      final kind = classifyDropKind(
        exists: exists,
        isDirectory: isDirectory,
      );
      if (kind == DragDropEntryKind.ignored) continue;
      final contentType = kind == DragDropEntryKind.file
          ? checkContentType(raw)
          : ContentType.other;
      if (kind == DragDropEntryKind.file &&
          !isPlayableContentType(contentType)) {
        continue;
      }
      classified.add(_ClassifiedDrop(
        rawPath: raw,
        kind: kind,
        contentType: contentType,
        size: size,
        modifiedAt: modifiedAt,
      ));
    }
    if (classified.isEmpty) return;

    final known = <Storage>[];
    final seenIds = <String>{};
    void addKnown(Storage storage) {
      if (seenIds.add(storage.id)) known.add(storage);
    }

    if (!context.mounted) return;
    try {
      for (final storage in await getLocalStorages(context)) {
        addKnown(storage);
      }
    } catch (_) {
      // Enumerating drives is best-effort; fall through to store entries.
    }
    for (final storage in useStorageStore().state.storages) {
      addKnown(storage);
    }

    final dirs = <DragDropResolvedDir>[];
    final files = <DragDropResolvedFile>[];
    final toPersist = <Storage>[];

    for (final entry in classified) {
      final segments = pathConv(entry.rawPath);
      if (segments.isEmpty) continue;
      var match = matchDropStorage(
        absoluteSegments: segments,
        storages: known,
      );
      if (match == null) {
        match = await _ephemeralMatch(entry, segments);
        if (match == null) continue;
        addKnown(match.storage);
      }
      // The store may already own this display root under a different (legacy)
      // id. Key the drop on THAT entry so the scan/playback writes land in the
      // tree the library, scenarios and tags reference.
      final storage = switch (match.storage) {
        final LocalStorage local =>
          useStorageStore().existingLocalRoot(local) ?? local,
        final other => other,
      };
      final relative = match.relative;
      if (useStorageStore().findById(storage.id) == null &&
          !toPersist.any((s) => s.id == storage.id)) {
        toPersist.add(storage);
      }
      if (entry.kind == DragDropEntryKind.directory) {
        dirs.add(DragDropResolvedDir(
          storageId: storage.id,
          path: relative.isEmpty ? '' : rawStoragePath(storage, relative),
          relative: relative,
        ));
      } else {
        files.add(DragDropResolvedFile(
          rawPath: entry.rawPath,
          storageId: storage.id,
          path: rawStoragePath(storage, relative),
          relative: relative,
          contentType: entry.contentType,
          size: entry.size,
          modifiedAt: entry.modifiedAt,
        ));
      }
    }

    // The scan gate resolves its storage via the store (`_startScansFor`), so
    // every storage feeding a scan must be persisted before the gate runs.
    for (final storage in toPersist) {
      await _persistStorage(storage);
    }

    final uniqueDirs = dedupeDropDirs(dirs);
    final explicit = dropFilesNotCoveredByDirs(
      files: files,
      dirs: uniqueDirs,
    );

    // Index every explicit file in ONE chunked batch (not one DB round trip per
    // file), then probe duration/dimensions silently in the background so the
    // queue shows metadata without waiting for the per-play backfill.
    final indexed = await _indexFiles(explicit);
    if (indexed.missing.isNotEmpty) {
      _log.w('[drag-drop] ${indexed.missing.length}/${explicit.length} '
          'dropped file(s) missing from the index after upsert: '
          '${indexed.missing.join(', ')}');
    }
    if (indexed.probes.isNotEmpty) {
      unawaited(_probeInBackground(indexed.probes));
    }

    if (!context.mounted) return;
    await _proceedAfterResolve(
      context,
      dirs: uniqueDirs,
      files: indexed.fileItems,
      zone: zone,
    );
  }

  /// Second half of the drop flow, after paths are resolved and files indexed.
  ///
  /// Split out so the scan gate's resume closure re-runs ONLY this tail with
  /// the already-resolved specs — it must not re-enumerate storages nor re-stat
  /// every dropped path (the old `handle(context, rawPaths, ...)` resume did).
  ///
  /// [skipGate] is true only on the post-scan resume: the user already chose to
  /// scan, so the tail must play instead of re-opening the gate (a root whose
  /// scan failed would otherwise re-prompt forever).
  static Future<void> _proceedAfterResolve(
    BuildContext context, {
    required List<DragDropResolvedDir> dirs,
    required List<FileItem> files,
    required DragDropZone zone,
    bool skipGate = false,
  }) async {
    final specs = <ScenarioSourceSpec>[
      for (final dir in dirs)
        (
          storageId: dir.storageId,
          path: dir.path,
          recursive: true,
          kind: ScenarioSourceKind.folder,
        ),
    ];

    if (shouldRunScanGate(
      skipGate: skipGate,
      hasRecursiveDirs: specs.isNotEmpty,
    )) {
      if (!context.mounted) return;
      // The drop IS the user's play request, so a scan-started gate resumes
      // straight into playback once THAT scan settles — no confirmation step
      // that could swallow it (the reported "drop scans, then never plays").
      //
      // With `playback.dropAutoScan` ON (the default) the gate asks nothing at
      // all: the scan starts immediately and its failure is reported by the
      // batch itself (never silently).
      final proceed = await ensureDirsScannedWithAutoPlay(
        context,
        specs,
        ask: !useAppStore().state.dropAutoScan,
        playOnScanNow: () => _proceedAfterResolve(
          context,
          dirs: dirs,
          files: files,
          zone: zone,
          skipGate: true,
        ),
      );
      if (!proceed) return;
    }

    if (!context.mounted) return;

    final scope = currentBrowseMediaScope();
    final report = await evaluateDropScopeRestriction(
      files: files,
      dirs: dirs,
      scope: scope,
      countDir: _countDirInDb,
    );
    if (!context.mounted) return;

    if (report.restricted) {
      final t = getLocalizations(context);
      final proceed = await showConfirmSuppressibleDialog(
        context,
        warningId: kWarningDragDropScopeRestricted,
        title: t.dragdrop_scope_restricted_title,
        message: t.dragdrop_scope_restricted_body,
        confirmLabel: t.dragdrop_scope_restricted_continue,
        cancelLabel: t.cancel,
        defaultDontAsk: true,
      );
      // Suppressed ids auto-confirm (silent continue); the in-scope subset is
      // still what plays. When nothing survives, say so: returning silently
      // left the user staring at an unchanged queue ("the drop did nothing").
      if (!proceed || !context.mounted) return;
      if (!report.hasScopedMedia) {
        final navigator = Navigator.of(context, rootNavigator: true);
        await showMessageDialog(
          navigator,
          message: getLocalizations(context).dragdrop_scope_empty_body,
        );
        return;
      }
    }

    if (!context.mounted) return;
    final inScopeFiles = <FileItem>[
      for (final file in files)
        if (file.matchesBrowseScope(scope)) file,
    ];

    // Append bands: the horizontal 35/30/35 split decides head / current order /
    // tail. The bottom zone overrides the workspace and plays immediately.
    if (zone.isAppend) {
      // The band's head/tail choice is kept, and the append reports how the
      // queue actually changed: a silent append (plus a repeat add that only
      // upserts a row the queue already had) is indistinguishable from "the
      // drop did nothing".
      await ScenarioAppendActions.appendToDefaultScenarioWithFeedback(
        context,
        inScopeFiles,
        directories: specs,
        skipGate: true,
        placement: zone.placement,
        defaultToTailInCustom: false,
        reveal: zone.reveal,
        // The band IS the user's placement choice: the middle band (null) must
        // be able to move an already-pinned row back (decision 0009/0002).
        updatePlacement: true,
      );
      return;
    }

    await ScenarioPlaybackActions.runPlayActionWithNoMediaConfirm(
      context,
      action: ({bool force = false}) =>
          ScenarioOverrideActions.playSelectionInDefaultScenario(
        files: inScopeFiles,
        directories: specs,
        sortField: ScenarioSortField.name,
        sortDirection: SortDirection.asc,
        force: force,
      ),
    );
  }

  /// Fallback for a path that no enumerated/store storage owns: root an
  /// ephemeral local storage at the dropped directory (or the file's parent).
  static Future<DragDropStorageMatch?> _ephemeralMatch(
    _ClassifiedDrop entry,
    List<String> segments,
  ) async {
    final List<String> relative;
    if (entry.kind == DragDropEntryKind.directory) {
      relative = const [];
    } else {
      if (segments.length < 2) return null;
      relative = [segments.last];
    }
    final base = entry.kind == DragDropEntryKind.directory
        ? segments
        : segments.sublist(0, segments.length - 1);
    if (base.isEmpty) return null;
    final storage = makeLocalStorage(
      type: StorageType.internal,
      name: base.last,
      basePath: base,
      volumeId: await VolumeIdentity.of(base.join('/')),
    );
    return DragDropStorageMatch(storage: storage, relative: relative);
  }

  static Future<void> _persistStorage(Storage storage) async {
    try {
      await DbModule.storageRepo.updateInsertStorage(storage);
    } catch (e, st) {
      // A failed DB write must not abort playback: the in-memory store entry
      // still lets the scan gate resolve the storage. Log it so a later
      // "file is not in the database" has a traceable cause instead of none.
      _log.w('[drag-drop] failed to persist storage ${storage.id}', e, st);
    }
    await useStorageStore().addStorage(storage);
  }

  /// Indexes dropped explicit files in ONE chunked batch and returns the
  /// [FileItem]s for the playability pre-check plus the probe targets for the
  /// background duration backfill — a light, non-recursive substitute for
  /// scanning the whole parent directory.
  ///
  /// [missing] lists the dropped paths whose row is absent after the write.
  /// `batchUpsertNodes` swallows a row that keeps failing, so a returned
  /// write is NOT proof the rows exist; an unindexed file would later read as
  /// "not in the media database" everywhere. Callers log it (never silently
  /// install a ghost explicit item).
  static Future<
      ({
        List<FileItem> fileItems,
        List<ExplicitFileProbeTarget> probes,
        List<String> missing,
      })>
      _indexFiles(List<DragDropResolvedFile> files) async {
    final fileItems = <FileItem>[];
    final nodes = <MediaNode>[];
    final probes = <ExplicitFileProbeTarget>[];
    for (final file in files) {
      if (file.relative.isEmpty) continue;
      final name = file.relative.last;
      final nodeSegments =
          file.path.split('/').where((s) => s.isNotEmpty).toList();
      if (nodeSegments.isEmpty) continue;
      final canonical = canonicalDbPath(file.path);
      final safUri = isSafPath(file.rawPath) ? file.rawPath : null;
      nodes.add(MediaNode.file(
        id: '${file.storageId}:$canonical',
        storageId: file.storageId,
        path: nodeSegments,
        parentPath: nodeSegments.length > 1
            ? nodeSegments.sublist(0, nodeSegments.length - 1).join('/')
            : null,
        pathDepth: nodeSegments.length,
        name: name,
        mediaType: file.contentType == ContentType.audio
            ? MediaType.audio
            : MediaType.video,
        sizeInBytes: file.size,
        modifiedAt: file.modifiedAt,
        uri: safUri,
        isPresent: true,
      ));
      fileItems.add(FileItem(
        storageId: file.storageId,
        name: name,
        uri: file.rawPath,
        path: pathConv(file.rawPath),
        isDir: false,
        size: file.size,
        lastModified: file.modifiedAt,
        type: file.contentType,
      ));
      probes.add(ExplicitFileProbeTarget(
        storageId: file.storageId,
        path: canonical,
        uri: nodePlayableUri(nodeSegments, uri: safUri),
      ));
    }
    try {
      await DbModule.mediaNodeRepo.batchUpsertNodes(nodes);
    } catch (e, st) {
      // A failed index must not abort playback. Keep the resolved file items
      // so the play/append scope still carries the user's selection; only drop
      // the probes (a probe needs the rows this write would have created).
      _log.e('[drag-drop] batch index failed for ${nodes.length} file(s)',
          e, st);
      return (
        fileItems: fileItems,
        probes: const <ExplicitFileProbeTarget>[],
        missing: <String>[
          for (final f in files)
            if (f.relative.isNotEmpty) f.path,
        ],
      );
    }
    // `batchUpsertNodes` degrades to per-row writes and silently swallows a row
    // that still fails, so verify the rows once and report the ghosts.
    final missing = <String>[];
    try {
      final byStorage = <String, List<String>>{};
      for (final f in files) {
        if (f.relative.isEmpty) continue;
        byStorage.putIfAbsent(f.storageId, () => []).add(f.path);
      }
      for (final entry in byStorage.entries) {
        final found = await DbModule.mediaNodeRepo.getExistingFilePaths(
          storageId: entry.key,
          paths: entry.value,
        );
        final foundKeys = {
          for (final p in found) StoragePathCodec.relativeKey(entry.key, p),
        };
        for (final path in entry.value) {
          if (!foundKeys
              .contains(StoragePathCodec.relativeKey(entry.key, path))) {
            missing.add(path);
          }
        }
      }
    } catch (e, st) {
      // Verification is diagnostic only; never let it break the drop.
      _log.w('[drag-drop] index verification failed', e, st);
    }
    return (fileItems: fileItems, probes: probes, missing: missing);
  }

  /// Fires the silent duration/dimension probe and announces the storages it
  /// touched so an open queue re-fetches. Best-effort: [probeExplicitFiles]
  /// swallows its own failures, and the announce is guarded here.
  static Future<void> _probeInBackground(
    List<ExplicitFileProbeTarget> probes,
  ) async {
    try {
      final touched = await probeExplicitFiles(probes);
      if (touched.isNotEmpty) {
        await MediaRevisionActions.mediaNodesChanged(touched);
      }
    } catch (_) {
      // Background best-effort: a probe failure never surfaces to the user.
    }
  }

  static Future<int> _countDirInDb(
    DragDropResolvedDir dir,
    List<MediaType>? mediaTypes,
  ) async {
    final result = await DbModule.mediaNodeRepo.getPagedNodesForSources(
      sources: [
        (
          storageId: dir.storageId,
          path: dir.path.isEmpty ? null : dir.path,
          kind: MediaSourceKind.directory,
          recursive: true,
          scenarioSourceId: null,
        ),
      ],
      nodeKind: MediaNodeKind.file,
      mediaTypes: mediaTypes,
      page: 0,
      pageSize: 1,
    );
    return result.totalItems;
  }
}

@immutable
class _ClassifiedDrop {
  const _ClassifiedDrop({
    required this.rawPath,
    required this.kind,
    required this.contentType,
    required this.size,
    required this.modifiedAt,
  });

  final String rawPath;
  final DragDropEntryKind kind;
  final ContentType contentType;
  final int size;
  final DateTime? modifiedAt;
}
