import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:iris/app_shutdown.dart';
import 'package:iris/store/kv/kv_keys.dart';
import 'package:iris/store/kv/use_kv_store.dart';
import 'package:flutter_zustand/flutter_zustand.dart';
import 'package:iris/features/media_library/model/enum/basic_enum.dart';
import 'package:iris/features/paginated_browser/data_source/paginated_browser_data_source.dart'
    show clampPageSize;
import 'package:iris/features/scenario_playback/commands/scenario_commands.dart';
import 'package:iris/features/scenario_playback/model/db/repositories/scenario_repository.dart';
import 'package:iris/features/scenario_playback/model/domain/effective_playback_item.dart';
import 'package:iris/features/scenario_playback/model/domain/playback_occurrence_id.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_exclude_rule.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_explicit_item.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_sort_spec.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_source.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_source_spec.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_state.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_workspace_order.dart';
import 'package:iris/features/scenario_playback/model/enum/duplicate_policy.dart';
import 'package:iris/features/scenario_playback/model/enum/playback_order.dart';
import 'package:iris/features/background_playback/model/enum/background_source_mode.dart';
import 'package:iris/features/background_playback/model/enum/background_sync_mode.dart';
import 'package:iris/features/scenario_playback/model/enum/queue_reveal.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_kind.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_list_sort_by.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_manage_sort_by.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_placement.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_sort_field.dart';
import 'package:iris/features/scenario_playback/model/db/dao/scenario_queue_index_dao.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_source_kind.dart';
import 'package:iris/features/scenario_playback/resolver/scenario_resolver.dart';
import 'package:iris/features/scenario_playback/resolver/scenario_source_provider.dart';
import 'package:iris/features/scenario_playback/store/playback_scenario_store_state.dart';
import 'package:iris/features/scenario_playback/logging/scenario_log_keys.dart';
import 'package:iris/features/tag_play/model/db/dao/video_tag_members_dao.dart';
import 'package:iris/features/tag_play/model/db/repositories/tag_play_repository.dart';
import 'package:iris/features/meta_settings/engine/browse_scope_snapshot.dart'
    show currentBrowseScopeMediaTypes;
import 'package:iris/features/virtual_media/service/vm_membership_pin.dart';
import 'package:iris/features/virtual_media/service/vm_overlay_service.dart';
import 'package:uuid/uuid.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/models/store/app_state.dart' show Repeat;
import 'package:iris/store/persistent_store.dart';
import 'package:iris/utils/app_instance.dart';
import 'package:iris/utils/logger.dart';
import 'package:iris/utils/natural_sort_key.dart';
import 'package:iris/utils/path_conv.dart';

final areaKeyLog = AreaKeyLog(ScenarioLogKeys.store);

/// Manages Scenarios and the active scenario selection.
///
/// The store is a thin coordinator over [ScenarioRepository] and
/// [ScenarioResolver]. Per-scenario playback state (current item, shuffle,
/// repeat, sort) lives in the media database, not in this in-memory state.
class PlaybackScenarioStore
    extends PersistentStore<PlaybackScenarioStoreState> {
  static const _activeScenarioKey = KvKeys.playbackScenarioActiveId;

  /// Session KV key for this window's entry-workspace claims.
  static const _claimsKey = KvKeys.workspaceClaims;

  PlaybackScenarioStore() : super(PlaybackScenarioStoreState());

  /// Per-window claims: `entry:<entryId>:fg|bg` → workspace scenario id.
  ///
  /// The ENTRY row keeps the canonical (primary) workspace; an extra window
  /// remembers its own row here so both windows can play the same entry without
  /// sharing one queue. Loaded in [load] (before the state blob, so a claim is
  /// never missed) and mirrored in memory for the synchronous resolvers.
  Map<String, String> _entryClaims = const {};

  /// Rows minted by an EPHEMERAL window. Its session KV is process-local, so
  /// nothing could ever claim them again; they are deleted on window close
  /// (see [_purgeEphemeralWorkspaces]) instead of waiting for the age sweep.
  static final List<String> _ephemeralCreated = [];
  static bool _ephemeralCleanupRegistered = false;

  ScenarioRepository get _repo => DbModule.scenarioRepo;

  /// ADR 0042: installed by the background bootstrap. A foreground source-row
  /// edit is an explicit sync event, never a resolve side effect.
  Future<void> Function(String scenarioId)? _sourceRowsChangedHook;

  /// Test seam / bootstrap wiring for [_sourceRowsChangedHook].
  void attachSourceRowsChangedHook(
    Future<void> Function(String scenarioId)? hook,
  ) {
    _sourceRowsChangedHook = hook;
  }

  Future<void> _notifySourceRowsChanged(String scenarioId) async {
    final hook = _sourceRowsChangedHook;
    if (hook == null) return;
    try {
      await hook(scenarioId);
    } catch (e) {
      areaKeyLog.w('source rows changed sync failed ($scenarioId): $e');
    }
  }

  /// Test seam: how many `resolvePageFor` reads one operation performed.
  @visibleForTesting
  int debugResolvePageForCalls = 0;

  late final ScenarioResolver _resolver = ScenarioResolver(
    repo: _repo,
    nodeRepo: DbModule.mediaNodeRepo,
    queueIndexDao: DbModule.scenarioQueueIndexDao,
    mediaOrderDao: DbModule.mediaOrderDao,
    sharedIndexDao: DbModule.scenarioSharedIndexDao,
    // ONE revision source for the shared orders: the same scoped revision the
    // index signature keys on, so an order and its bitmaps can never disagree.
    mediaRevisionProvider: _mediaScopeRevision,
    // Tag membership as node ids, for the shared tag read (the resolver has no
    // tag repository). Without it a tag read declines and its callers keep their
    // own walk.
    tagMemberNodeIds: activeTagMemberNodeIds,
    tagMembersByTag: (addedAfter) => activeTagMemberNodeIdsByTag(
      addedAfter,
      repo: DbModule.tagPlayRepo,
      membersDao: DbModule.videoTagMembersDao,
    ),
    // A `tagMembers` scenario source: the resolver expands it per storage and
    // this provider resolves each (tag, storage) window.
    tagMembersProvider: TagMembersSourceProvider(
      memberNodeIds: activeTagMemberNodeIds,
      nodesByIds: DbModule.mediaNodeRepo.nodesByIds,
      membershipRevisionOf: DbModule.tagPlayRepo.membershipRevisionOf,
      scopedMediaTypes: currentBrowseScopeMediaTypes,
      // A rescan changes the member nodes without a membership write. The
      // epoch is the touched storage's revision: a scoped rescan only bumps
      // that one (TAGS-19).
      cacheEpoch: _mediaScopeRevision,
    ),
    tagMembershipRevision: DbModule.tagPlayRepo.membershipRevisionOf,
    tagMemberStorages: (tagId) async =>
        (await DbModule.tagPlayRepo.memberStorageIds(tagId)).toSet(),
    // 副音 workspaces never merge: their list is a plain real-single-file list
    // (see `background_playback_no_virtual_merge_test`). The foreground
    // scenarios keep merging — the gate is per-scenario because one resolver
    // serves both.
    vmEnabledFor: _vmEnabledForScenario,
  );

  /// Whether VM merge applies when resolving [scenarioId]. 副音 workspaces
  /// (default + per-entry) opt OUT: a VM rule must never fold their files into
  /// a merged row, because the absorbed members would then vanish from the 副音
  /// queue. The scenario kind is immutable per id, so the answer is cached.
  final Map<String, bool> _vmDisabledScenarios = {};
  Future<bool> _vmEnabledForScenario(String scenarioId) async {
    final cached = _vmDisabledScenarios[scenarioId];
    if (cached != null) return !cached;
    final scenario = await _repo.getScenario(scenarioId);
    final isBackground = scenario?.type == ScenarioKind.background ||
        scenario?.type == ScenarioKind.entryBackground;
    _vmDisabledScenarios[scenarioId] = isBackground;
    return !isBackground;
  }

  /// Retention-aware tag membership node ids.
  ///
  /// The raw member DAO only knows an `addedAfter` cutoff; a tag's own expiry
  /// window lives on the tag row. Applying it here keeps the indexed tag view
  /// consistent with the tag repository's `activeMembersOf`: expired members
  /// are hidden even before the background purge sweep physically deletes them.
  ///
  /// Static so the retention policy is unit-testable without a store instance.
  static Future<List<int>> activeTagMemberNodeIds(
    int tagId,
    DateTime? addedAfter,
  ) async {
    final tag = await DbModule.tagPlayRepo.tagById(tagId);
    final cutoff = tagMembershipCutoff(
      addedAfter: addedAfter,
      retention: tag?.retention,
      now: DateTime.now(),
    );
    return DbModule.videoTagMembersDao.memberNodeIds(tagId, addedAfter: cutoff);
  }

  /// Retention-aware `(tagId, nodeId)` pairs for the shared intersection count
  /// ([ScenarioResolver.tagIntersectionCountsFor]).
  ///
  /// A single [addedAfter] cannot express per-TAG expiry, so tags WITH a
  /// retention window are read one at a time with their own cutoff and the
  /// unbounded ones in one batch — the same rule [activeTagMemberNodeIds]
  /// applies to the indexed tag view. Without it an expired-but-not-yet-purged
  /// member still counted towards `scenarioCount` in the tag sheet.
  static Future<List<({int tagId, int nodeId})>> activeTagMemberNodeIdsByTag(
    DateTime? addedAfter, {
    required TagPlayRepository repo,
    required VideoTagMembersDao membersDao,
  }) async {
    final tags = await repo.tags();
    final out = <({int tagId, int nodeId})>[];
    final unbounded = <int>[];
    final now = DateTime.now();
    for (final tag in tags) {
      final retention = tag.retention;
      if (retention == null) {
        unbounded.add(tag.id);
        continue;
      }
      final ids = await membersDao.memberNodeIds(
        tag.id,
        addedAfter: tagMembershipCutoff(
          addedAfter: addedAfter,
          retention: retention,
          now: now,
        ),
      );
      for (final id in ids) {
        out.add((tagId: tag.id, nodeId: id));
      }
    }
    if (unbounded.isNotEmpty) {
      final keep = unbounded.toSet();
      final rows = await membersDao.memberNodeIdsByTag(addedAfter: addedAfter);
      for (final r in rows) {
        if (keep.contains(r.tagId)) out.add(r);
      }
    }
    return out;
  }

  ScenarioResolver get resolver => _resolver;

  /// Scenarios whose derived queue index has been built this process lifetime,
  /// mapped to the content [signature] the build reflects. Any content change
  /// (definition rows, a media rescan, a VM rule edit) changes the signature, so
  /// the next read rebuilds automatically — switching scenarios does not.
  final Map<String, ({int buildId, String signature})> _queueIndexBuilds = {};

  /// Builds in flight, so concurrent readers of the same scenario share ONE
  /// rebuild instead of each walking the library. Every read path (page fetch,
  /// locate, single-item seek) funnels through [ensureQueueIndex].
  final Map<String, ({String signature, Future<int> build})>
      _queueIndexBuildsInFlight = {};

  /// Viewport hint carried by [notifyQueueRefetch] (decision 0010).
  ///
  /// Carries a monotonically increasing [seq] so EVERY mounted queue surface
  /// (the desktop dock and the full-screen queue can coexist) may reveal once
  /// for the same append, while an unrelated later refresh (same [seq]) never
  /// re-moves a view that already consumed it. Expires as a backstop so a hint
  /// whose view never consumed it cannot move an unrelated refresh much later.
  ({int seq, QueueReveal reveal, String scenarioId, DateTime at})?
      _pendingReveal;
  int _revealSeq = 0;
  static const Duration _pendingRevealTtl = Duration(seconds: 20);

  /// Sequence of the newest reveal hint. A data source that mounts later seeds
  /// its consumed seq with this value, so it cannot reveal a drop it never saw.
  int get revealSeq => _revealSeq;

  /// Meta keys for cross-restart index bookkeeping (see [AppMetaDao]).
  static const _kMediaContentRevision = 'media_content_revision';

  /// Per-storage media revision. A rescan bumps only the storages it actually
  /// touched, so a scenario whose sources live elsewhere is not invalidated.
  static const _kMediaScopeRevisionPrefix = 'media_rev:scope:';

  static String _indexSigKey(String scenarioId) =>
      ScenarioQueueIndexDao.signatureKey(scenarioId);

  static String _indexUsedKey(String scenarioId) =>
      ScenarioQueueIndexDao.usedKey(scenarioId);

  /// The media revisions the index signature keys on.
  ///
  /// Read from `app_meta` on EVERY signature computation — never cached in
  /// memory. Another window shares this database (each window is its own
  /// process: see `AppInstance`) and bumps these rows when it scans, so a
  /// process-local cache would keep computing a stale signature: this window
  /// would then consider its cached generation current and never notice the
  /// scan. The reads are single-row probes and the signature is only computed
  /// on a page read / build, not per frame.
  Future<int> _mediaGlobalRevision() async {
    return int.tryParse(
            await DbModule.appMetaDao.read(_kMediaContentRevision) ?? '') ??
        0;
  }

  Future<int> _mediaScopeRevision(String storageId) async {
    return int.tryParse(
            await DbModule.appMetaDao
                    .read('$_kMediaScopeRevisionPrefix$storageId') ??
                '') ??
        0;
  }

  /// How many materialized generations are kept on disk at once.
  ///
  /// Derived storage is `#materialized × per-scenario`, so with whole-library
  /// sources a user with hundreds of scenarios would otherwise accumulate one
  /// full copy each. Keeping only the most-recently-used few bounds the total;
  /// an evicted scenario rebuilds lazily the next time it is opened.
  static const int kQueueIndexRetention = 8;

  /// In-memory most-recently-resolved scenario ids (most recent first), capped
  /// at [kQueueIndexRetention]. Protects what the UI is actually viewing — the
  /// queue can page a NON-active scenario (`resolvePageFor`), so protecting
  /// only [state.activeScenarioId] would evict the visible one and force a
  /// whole-library rebuild on the UI isolate.
  final List<String> _recentIndexUse = [];

  void _touchRecentIndexUse(String scenarioId) {
    _recentIndexUse
      ..remove(scenarioId)
      ..insert(0, scenarioId);
    if (_recentIndexUse.length > kQueueIndexRetention) {
      _recentIndexUse.removeRange(kQueueIndexRetention, _recentIndexUse.length);
    }
  }

  /// Stamps [scenarioId] as recently used (best-effort, best-value LRU key).
  Future<void> _recordIndexUse(String scenarioId) async {
    _touchRecentIndexUse(scenarioId);
    try {
      await DbModule.appMetaDao.write(
        _indexUsedKey(scenarioId),
        '${DateTime.now().millisecondsSinceEpoch}',
      );
    } catch (_) {
      // Best-effort: a missing stamp only makes the scenario look older.
    }
  }

  /// Evicts the least-recently-used materialized generations beyond
  /// [kQueueIndexRetention]. Runs after a build/reuse, never on the read hot
  /// path. Recency is the in-memory view order first (covers this session's
  /// reads), then the persisted stamp (covers earlier sessions).
  Future<void> _enforceIndexRetention() async {
    try {
      final ids = await DbModule.scenarioQueueIndexDao.materializedScenarioIds();
      if (ids.length <= kQueueIndexRetention) return;
      final used = <String, int>{};
      for (final id in ids) {
        used[id] = int.tryParse(
                await DbModule.appMetaDao.read(_indexUsedKey(id)) ?? '') ??
            0;
      }
      int memRank(String id) {
        final r = _recentIndexUse.indexOf(id);
        return r < 0 ? 1 << 30 : r;
      }

      ids.sort((a, b) {
        final ra = memRank(a), rb = memRank(b);
        if (ra != rb) return ra.compareTo(rb);
        return (used[b] ?? 0).compareTo(used[a] ?? 0);
      });
      final keep = <String>{
        ...ids.take(kQueueIndexRetention),
        if (state.activeScenarioId != null) state.activeScenarioId!,
      };
      for (final id in ids) {
        if (keep.contains(id)) continue;
        // clearScenario also drops the app_meta bookkeeping keys.
        await DbModule.scenarioQueueIndexDao.clearScenario(id);
        _queueIndexBuilds.remove(id);
        _queueIndexBuildsInFlight.remove(id);
        _recentIndexUse.remove(id);
      }
      await DbModule.scenarioSharedIndexDao.gcStaleGenerations();
    } catch (_) {
      // Best-effort: failing to evict only costs disk, never correctness.
    }
  }

  /// Signature of the content a build reflects, used for IN-SESSION comparison.
  /// The persistent parts (scenario definition rows, enabled VM rules, the
  /// media revisions) let a fresh process match the stored generation; the
  /// session-relative VM revision is stripped before persisting (see
  /// [_persistableSignature]) so a restart does not force a rebuild.
  Future<String> _indexSignature(String scenarioId) async {
    // The digest already reads the source/item rows, so it hands back the
    // storages they reference — the read hot path must not query them again.
    final definition =
        await _resolver.definitionSignatureWithStorages(scenarioId);
    var mediaRev = 0;
    final parts = <String>[];
    try {
      mediaRev = await _mediaGlobalRevision();
      final ids = definition.storages.toList()..sort();
      for (final id in ids) {
        parts.add('$id=${await _mediaScopeRevision(id)}');
      }
    } catch (_) {
      // Meta unavailable (test env without DbModule): the definition digest
      // alone still detects the common edits.
    }
    final vmEnabled = await _vmEnabledForScenario(scenarioId);
    return '${definition.signature}|media:$mediaRev|scopes:${parts.join(',')}'
        '${vmEnabled ? '|vmrev:${VirtualMediaService.instance.revision}' : ''}';
  }

  /// Drops the session-relative tail of [_indexSignature] before it is stored,
  /// so the persisted value is comparable after a restart (where the in-memory
  /// VM revision is 0 again).
  String _persistableSignature(String signature) {
    final i = signature.indexOf('|vmrev:');
    return i < 0 ? signature : signature.substring(0, i);
  }

  /// Reuses the persisted generation when its stored signature matches the
  /// persistable part of [signature] (cold-start fast path). Returns 0 when
  /// there is nothing to reuse, so the caller builds.
  Future<int> _reusePersistedIndex(String scenarioId, String signature) async {
    try {
      final persisted =
          await DbModule.appMetaDao.read(_indexSigKey(scenarioId));
      if (persisted != _persistableSignature(signature)) return 0;
      final buildId =
          await DbModule.scenarioQueueIndexDao.currentBuildId(scenarioId);
      if (buildId <= 0) return 0;
      _queueIndexBuilds[scenarioId] = (buildId: buildId, signature: signature);
      await _recordIndexUse(scenarioId);
      // Cold-start reuse is a good moment to converge on the retention cap.
      await _enforceIndexRetention();
      return buildId;
    } catch (_) {
      return 0;
    }
  }

  /// Trigger point (a): ensures [scenarioId]'s persisted derived index is
  /// current before the first page fetch, rebuilding it only when its content
  /// signature changed. Returns the build id in effect, or 0 when indexing is
  /// unavailable.
  Future<int> ensureQueueIndex(String scenarioId) async {
    // Mark what the UI is viewing even on the in-memory fast path, so the
    // retention pass never evicts the scenario being paged (it need not be the
    // active one). In-memory only — no DB write on the read path.
    _touchRecentIndexUse(scenarioId);
    final signature = await _indexSignature(scenarioId);
    final existing = _queueIndexBuilds[scenarioId];
    if (existing != null && existing.signature == signature) {
      // The database is SHARED with the other windows, so the generation this
      // window cached may have moved on since: another window rebuilds the same
      // scenario (a newer build id) or its retention pass evicts it. Every
      // content read resolves `currentBuildId` itself, so hand out THAT id —
      // returning the cached one hands a dead/duplicate id to the count paths
      // (`indexedTotalCount`, `_resolveTotal`) and, after an eviction, would
      // keep this window on the legacy walk for the rest of the session because
      // the cached signature still matched.
      final live =
          await DbModule.scenarioQueueIndexDao.currentBuildId(scenarioId);
      if (live > 0) {
        if (live != existing.buildId) {
          _queueIndexBuilds[scenarioId] =
              (buildId: live, signature: existing.signature);
        }
        return live;
      }
      // A build that legitimately produced no index (custom order, or an empty
      // stream) must stay cached: re-building on every page read would walk the
      // library again. A real content change moves the signature, and a window
      // that builds one is caught by the `live` check above.
      if (existing.buildId == 0) return 0;
      _queueIndexBuilds.remove(scenarioId);
    }
    // Cold start: the in-memory map is empty, but the persisted generation may
    // still be current — reuse it instead of re-walking the library.
    if (existing == null) {
      final reused = await _reusePersistedIndex(scenarioId, signature);
      if (reused > 0) return reused;
    }
    final inFlight = _queueIndexBuildsInFlight[scenarioId];
    if (inFlight != null && inFlight.signature == signature) {
      return inFlight.build;
    }
    final Future<int> build;
    build = _resolver.buildQueueIndex(scenarioId).then((id) async {
      _queueIndexBuilds[scenarioId] = (buildId: id, signature: signature);
      if (id > 0) {
        try {
          await DbModule.appMetaDao.write(
              _indexSigKey(scenarioId), _persistableSignature(signature));
          await _recordIndexUse(scenarioId);
        } catch (_) {
          // Persisting the signature is best-effort: a failure only costs one
          // rebuild on the next cold start.
        }
        await _enforceIndexRetention();
      }
      return id;
    });
    _queueIndexBuildsInFlight[scenarioId] =
        (signature: signature, build: build);
    build.whenComplete(() {
      if (identical(_queueIndexBuildsInFlight[scenarioId]?.build, build)) {
        _queueIndexBuildsInFlight.remove(scenarioId);
      }
    });
    return build;
  }

  /// Index-backed single-item read for the active scenario (O(1)-ish seek).
  /// Returns null when the index is unavailable, so the caller falls back.
  Future<EffectivePlaybackItem?> resolveItemAtIndex(int ordinal) async {
    final id = state.activeScenarioId;
    if (id == null) return null;
    return resolveItemAtIndexFor(id, ordinal);
  }

  /// Id-explicit [resolveItemAtIndex]: the 副音 provider resolves ITS
  /// workspace's rows while a foreground scenario stays active.
  Future<EffectivePlaybackItem?> resolveItemAtIndexFor(
      String scenarioId, int ordinal) async {
    // Keep the persisted index current with the definition (rebuilds on a
    // version bump), so a locate/hint never reads a stale generation.
    final buildId = await ensureQueueIndex(scenarioId);
    if (buildId <= 0) return null;
    return _resolver.resolveItemAtIndex(scenarioId, ordinal);
  }

  /// Index-backed total (`totalItems` = base file count) for the active
  /// scenario, or null when the index is unavailable.
  ///
  /// Ensures the derived index is current FIRST (same as [_resolveTotal]): the
  /// in-memory `_queueIndexBuilds` entry is only refreshed by [ensureQueueIndex],
  /// so reading it directly would serve the PRE-edit count whenever a caller
  /// resolves right after a definition change and before any other read
  /// refreshed the index — the player chrome then lagged one change behind.
  Future<int?> indexedTotalCount() async {
    final id = state.activeScenarioId;
    if (id == null) return null;
    return indexedTotalCountFor(id);
  }

  /// Id-explicit [indexedTotalCount] for a scenario that need not be active.
  Future<int?> indexedTotalCountFor(String scenarioId) async {
    final buildId = await ensureQueueIndex(scenarioId);
    if (buildId <= 0) return null;
    return _resolver.indexedTotalCount(buildId);
  }

  /// In-memory monotonic revision of the SystemPlaying workspace's DEFINITION
  /// (v6-D1): bumped only when the workspace scope is replaced (an override) —
  /// never by append / active-scenario switch / save commands. A parked search
  /// session records this value at creation and is considered stale on resume
  /// when it no longer matches (see `MediaSearchDataSource.isStaleByWorkspaceOverride`).
  int _workspaceOverrideRevision = 0;

  int get workspaceOverrideRevision => _workspaceOverrideRevision;

  void bumpWorkspaceOverrideRevision() {
    _workspaceOverrideRevision++;
  }

  /// v6-D34: stay-mode flag for the storagedb popup. In-memory only (default
  /// false = close on play) so no schema/freezed/build_runner change is needed
  /// (NFR-003). Independent from the preview's persisted
  /// `scenarioPreviewStayOnTap`.
  bool _storagesDbStayOnPlay = false;

  bool get storagesDbStayOnPlay => _storagesDbStayOnPlay;

  void setStoragesDbStayOnPlay(bool value) {
    _storagesDbStayOnPlay = value;
  }

  Scenario? get activeScenario {
    final id = state.activeScenarioId;
    if (id == null) return null;
    for (final c in state.scenarios) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// The playing workspace row THIS window owns, if loaded.
  ///
  /// Primary (slot 1) keeps the historical single `ScenarioKind.systemPlaying`
  /// row. An extra window (slot > 1) owns a private row of the same kind whose
  /// id is remembered in [PlaybackScenarioStoreState.instanceWorkspaceId];
  /// foreign playing workspaces are filtered out of
  /// [PlaybackScenarioStoreState.scenarios] by [refreshScenarios], so this never
  /// resolves to another window's queue.
  Scenario? get systemPlayingScenario => systemPlayingScenarioOf(state);

  /// Pure form of [systemPlayingScenario] for `store.select(...)` callers
  /// (a widget that subscribes to the state must not read the live getter).
  Scenario? systemPlayingScenarioOf(PlaybackScenarioStoreState s) {
    if (!AppInstance.isPrimary) {
      final id = s.instanceWorkspaceId;
      if (id == null) return null;
      for (final c in s.scenarios) {
        if (c.id == id && c.type == ScenarioKind.systemPlaying) return c;
      }
      return null;
    }
    for (final c in s.scenarios) {
      if (c.type == ScenarioKind.systemPlaying) return c;
    }
    return null;
  }

  /// The default 副音 workspace row ([ScenarioKind.background]), if loaded.
  /// The per-entry background workspaces ([ScenarioKind.entryBackground]) are
  /// intentionally not matched here — they are addressed by the owning entry's
  /// stored id.
  Scenario? get backgroundWorkspace {
    for (final c in state.scenarios) {
      if (c.type == ScenarioKind.background) return c;
    }
    return null;
  }

  // ── Lifecycle ──

  /// Completion of the initial [refreshScenarios] started by [onReady].
  /// Null only in the window before `_init` reaches [onReady].
  Future<void>? _scenariosReady;

  @override
  void onReady() {
    _scenariosReady = _bootstrapScenarios();
  }

  /// Ensures this window's playing workspace exists (extra windows only), then
  /// loads the list. The row is created eagerly so the scenario tab, the resume
  /// path and the play gate all see a workspace from the first frame — a
  /// missing one would make a second window look like a fresh install.
  Future<void> _bootstrapScenarios() async {
    if (!AppInstance.isPrimary) {
      try {
        await ensureSystemPlayingScenario();
      } catch (e) {
        areaKeyLog.e('instance playing workspace bootstrap failed: $e');
      }
    }
    await refreshScenarios();
  }

  /// Completes when the scenario list AND the active selection are resolved.
  ///
  /// [initialized] does NOT cover [onReady]'s refresh: the base class
  /// completes the completer BEFORE calling onReady, so awaiting only
  /// `initialized` races the activeScenarioId restore and the cold-start
  /// resume finds no active scenario on slow IO. Every startup consumer of
  /// the active selection must await this instead.
  Future<void> ensureReady() async {
    await initialized;
    await _scenariosReady;
  }

  /// Loads all scenarios and restores the active selection.
  Future<void> refreshScenarios() async {
    final raw = await _repo.getAllScenarios();
    // Multi-instance: another window's playing workspace is a FOREIGN context.
    // Keeping it in the mirror would let this window's scenario tab and active
    // selection borrow a queue it does not own (and `systemPlayingScenario`
    // could pick it up). Every window therefore sees exactly ONE playing
    // workspace: the primary the historical shared row, an extra window its own.
    final mineId = _ownPlayingWorkspaceId(raw);
    final scenarios = _sortScenarios(raw
        .where((c) => c.type != ScenarioKind.systemPlaying || c.id == mineId)
        .toList());

    String? active = state.activeScenarioId;
    if (active == null || !scenarios.any((c) => c.id == active)) {
      active = await _pickInitialActiveScenario();
    }

    set(state.copyWith(
        scenarios: scenarios, activeScenarioId: active, isLoading: false));
    await _syncActiveScenarioShuffled();
  }

  /// Which playing-workspace row this process treats as its own.
  ///
  /// - primary (slot 1): the OLDEST `systemPlaying` row — the historical shared
  ///   one. Private rows minted by extra windows are always newer, so the first
  ///   window keeps its row (and its queue) no matter how many windows ran.
  /// - extra window: the row id remembered in the session blob.
  ///
  /// The oldest-row rule lives in `oldestOfType` so this pick and the
  /// repository's `getByType` (used by `ensureSystemPlayingScenario`) can never
  /// disagree about which row is "the" primary workspace.
  String? _ownPlayingWorkspaceId(List<Scenario> raw) {
    if (!AppInstance.isPrimary) return state.instanceWorkspaceId;
    return oldestOfType(raw, ScenarioKind.systemPlaying)?.id;
  }

  /// Sorts the scenario list for the Playback Scenario tab.
  List<Scenario> _sortScenarios(List<Scenario> scenarios) {
    final sorted = [...scenarios];

    int cmpDate(DateTime? a, DateTime? b) {
      final av = a ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bv = b ?? DateTime.fromMillisecondsSinceEpoch(0);
      return av.compareTo(bv);
    }

    int compare(Scenario a, Scenario b) {
      switch (state.scenarioSortBy) {
        case ScenarioListSortBy.name:
          return naturalCompare(a.name, b.name);
        case ScenarioListSortBy.createdAt:
          return cmpDate(a.createdAt, b.createdAt);
        case ScenarioListSortBy.updatedAt:
          return cmpDate(a.updatedAt, b.updatedAt);
      }
    }

    sorted.sort((a, b) {
      final result = compare(a, b);
      return state.scenarioSortDirection == SortDirection.asc
          ? result
          : -result;
    });

    // The SystemPlaying scenario always stays on top.
    sorted.sort((a, b) =>
        (b.type == ScenarioKind.systemPlaying ? 1 : 0) -
        (a.type == ScenarioKind.systemPlaying ? 1 : 0));
    return sorted;
  }

  Future<void> updateScenarioSort(
    ScenarioListSortBy sortBy,
    SortDirection sortDirection,
  ) async {
    set(state.copyWith(
        scenarioSortBy: sortBy, scenarioSortDirection: sortDirection));
    await refreshScenarios();
  }

  /// Sets the global manage-list container-first preference (D7): when true
  /// the Sources (Manage) list groups entries by their container (directory /
  /// storage) before sorting by name. Persisted via the store's secure-storage
  /// load/save; does NOT touch the database (no refreshScenarios).
  Future<void> setManageContainerFirst(bool value) async {
    set(state.copyWith(manageContainerFirst: value));
    await save(state);
  }

  /// Sets the global manage-list sort field and direction (D3/D5). Persisted
  /// via secure storage; does NOT touch the database.
  Future<void> setManageSort(
    ScenarioManageSortBy field,
    SortDirection direction,
  ) async {
    set(state.copyWith(manageSortBy: field, manageSortDirection: direction));
    await save(state);
  }

  /// Sets the global manage-list 组内排序 preference (D7): when true the list
  /// sorts within the Filter group order (group order is primary); when false
  /// the selected field sorts the whole list globally. Persisted via secure
  /// storage; does NOT touch the database.
  Future<void> setManageSortWithinGroup(bool value) async {
    set(state.copyWith(manageSortWithinGroup: value));
    await save(state);
  }

  /// Sets the playing-scenario queue pagination page size. Persisted via
  /// secure storage; does NOT touch the database.
  Future<void> updatePlayingScenarioQueuePageSize(int value) async {
    set(state.copyWith(playingScenarioQueuePageSize: value));
    await save(state);
  }

  /// Sets the Scenario preview pagination page size. Persisted via secure
  /// storage; does NOT touch the database.
  Future<void> updateScenarioPreviewQueuePageSize(int value) async {
    set(state.copyWith(scenarioPreviewQueuePageSize: value));
    await save(state);
  }

  /// Sets the Scenario preview stay-on-tap flag. Persisted via secure
  /// storage; does NOT touch the database.
  Future<void> updateScenarioPreviewStayOnTap(bool value) async {
    set(state.copyWith(scenarioPreviewStayOnTap: value));
    await save(state);
  }

  /// Sets the Sources (Manage) / browse pagination page size. Persisted via
  /// secure storage; does NOT touch the database.
  Future<void> updateScenarioManagePageSize(int value) async {
    set(state.copyWith(scenarioManagePageSize: value));
    await save(state);
  }

  Future<String?> _pickInitialActiveScenario() async {
    final scenarios = await _repo.getAllScenarios();
    if (scenarios.isEmpty) return null;

    // Prefer THIS window's playing workspace. The primary keeps the shared
    // SystemPlaying row; an extra window only accepts its own private row —
    // never another window's workspace, which would make it resume someone
    // else's queue on launch.
    if (AppInstance.isPrimary) {
      final shared = _ownPlayingWorkspaceId(scenarios);
      if (shared != null) return shared;
    } else {
      final mineId = state.instanceWorkspaceId;
      if (mineId != null && scenarios.any((c) => c.id == mineId)) {
        return mineId;
      }
      // No own workspace (bootstrap failure, or the row was purged while the
      // session still named it). A SHARED saved scenario is NOT a fallback
      // here: its state row (current occurrence / virtual position) belongs to
      // the primary, so adopting it would let two windows overwrite one queue.
      // "Nothing selected" is a valid state — the first play mints this
      // window's own workspace (see [ensureSystemPlayingScenario]).
      areaKeyLog.w(
        'extra window has no playing workspace; leaving no scenario selected',
      );
      return null;
    }

    // Otherwise fall back to the most recently active SAVED scenario — the
    // unified workspace is an internal context and is never auto-selected.
    // Primary only: an extra window reached this point without a workspace of
    // its own and must not adopt a shared queue (see above).
    final withTimes = <(String, DateTime?)>[];
    for (final c in scenarios) {
      if (c.type != ScenarioKind.userSaved) continue;
      final s = await _repo.getState(c.id);
      withTimes.add((c.id, s?.lastActiveAt));
    }
    // No saved scenario is a VALID state (fresh install, or a window whose
    // playing workspace vanished while the mirror still holds other kinds):
    // report "nothing selected" instead of throwing, or the whole
    // `ensureReady()` chain (startup resume included) aborts.
    if (withTimes.isEmpty) return null;
    withTimes.sort((a, b) {
      final at = a.$2 ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bt = b.$2 ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bt.compareTo(at);
    });
    return withTimes.first.$1;
  }

  // ── Scenario CRUD ──

  Future<Scenario> createScenario(String name) async {
    final scenario = await _repo.createScenario(name: name);
    set(state.copyWith(
      scenarios: [...state.scenarios, scenario],
      activeScenarioId: scenario.id,
    ));
    await _repo.touchState(scenario.id);
    await refreshScenarios();
    return scenario;
  }

  /// Auto-generates a batch of scenarios from a name pattern.
  Future<List<Scenario>> createScenarioBatch({
    required String pattern,
    required int count,
    required int startIndex,
    int maxCount = 1000,
  }) async {
    final safeCount = count.clamp(1, maxCount);
    final maxIndex = startIndex + safeCount - 1;
    final padWidth = maxIndex.toString().length;

    final created = <Scenario>[];
    for (int offset = 0; offset < safeCount; offset++) {
      final index = startIndex + offset;
      final paddedIndex = index.toString().padLeft(padWidth, '0');
      final name = pattern.contains('{index}')
          ? pattern.replaceAll('{index}', paddedIndex)
          : '$pattern $paddedIndex';
      created.add(await _repo.createScenario(name: name));
    }

    await refreshScenarios();
    return created;
  }

  Future<void> renameScenario(String id, String name) async {
    await _repo.renameScenario(id, name);
    await refreshScenarios();
  }

  Future<void> deleteScenario(String id) async {
    final deleted = await _repo.deleteScenario(id);
    if (!deleted) return;
    // _repo.deleteScenario -> indexDao.clearScenario also drops the app_meta
    // bookkeeping keys; here we only drop this store's in-memory state.
    _queueIndexBuilds.remove(id);
    _queueIndexBuildsInFlight.remove(id);
    _recentIndexUse.remove(id);
    if (state.activeScenarioId == id) {
      // Fall back to THIS window's playing workspace (never another window's).
      final system = await ensureSystemPlayingScenario();
      set(state.copyWith(activeScenarioId: system.id));
    }
    await refreshScenarios();
  }

  Future<void> setActiveScenario(String id) async {
    // Switching scenarios changes which member set each VM rule sees, so a
    // delete-time boundary freeze seeded from the PREVIOUS scenario's stream is
    // stale: applying it would strip/misgroup the new scenario's VM rows. A
    // scenario switch is therefore a legitimate re-group trigger.
    VmMembershipPin.instance.clear();
    // Switching scenarios changes no scenario's CONTENT, so the derived index
    // stays valid: an A→B→A switch must not rebuild A.
    set(state.copyWith(activeScenarioId: id));
    await _repo.touchState(id);
    await _syncActiveScenarioShuffled();
    await _recordIndexUse(id);
  }

  /// Bumps the playback revision so listeners re-resolve the effective queue
  /// (e.g. after source/exclude mutations made outside this store).
  Future<void> bumpPlaybackVersion() async {
    set(state.copyWith(playbackVersion: state.playbackVersion + 1));
  }

  /// Bumps the media-snapshot revision after a [ScenarioSourceRefreshService]
  /// scan run. Unlike [bumpPlaybackVersion] this is NOT paired with an explicit
  /// `fetchPage` by the mutating call site, so an open queue's listener owns
  /// the single in-place re-fetch.
  ///
  /// [storages] scopes the persisted invalidation to the storages the scan
  /// actually touched. Omit it when the change cannot be attributed to specific
  /// storages — that conservatively invalidates every scenario (the old
  /// behaviour).
  ///
  /// CONTRACT (implicit, load-bearing): the derived index is only correct if
  /// EVERY path that mutates `media_nodes` (scan, rename, delete, duration
  /// heal, import…) calls this with the scope it changed. Passing `null` is
  /// always safe (it invalidates everything); passing a wrong/short scope
  /// leaves stale scenarios. Today only [ScenarioSourceRefreshService] knows
  /// the storages, so it is the only caller that passes them; new media-mutating
  /// paths must either pass their scope or accept the global bump.
  Future<void> bumpSourceScanRevision({Iterable<String>? storages}) async {
    set(state.copyWith(sourceScanRevision: state.sourceScanRevision + 1));
    // Persist a monotonic content revision so the derived-index signature stays
    // comparable across restarts (the in-memory counter resets to 0).
    try {
      final ids = storages?.where((e) => e.isNotEmpty).toSet();
      if (ids == null || ids.isEmpty) {
        await DbModule.appMetaDao.increment(_kMediaContentRevision);
      } else {
        for (final id in ids) {
          await DbModule.appMetaDao
              .increment('$_kMediaScopeRevisionPrefix$id');
        }
      }
    } catch (_) {
      // Best-effort: a failure only costs one rebuild on the next cold start.
    }
  }

  /// Signals an OPEN queue view to re-fetch in place WITHOUT invalidating any
  /// persisted generation. Definition edits (append / override) already change
  /// the edited scenario's own definition digest, so routing them through the
  /// media revision would needlessly rebuild every OTHER scenario too.
  ///
  /// [reveal] is a one-shot hint (decision 0010): a batch appended to the head or
  /// tail of a long queue can land outside the visible page, so the open view
  /// must move there once. Ordinary content refreshes pass [QueueReveal.none] and
  /// keep the viewport.
  Future<void> notifyQueueRefetch({
    QueueReveal reveal = QueueReveal.none,
    String? scenarioId,
  }) async {
    if (reveal != QueueReveal.none && scenarioId != null) {
      _pendingReveal = (
        seq: ++_revealSeq,
        reveal: reveal,
        scenarioId: scenarioId,
        at: DateTime.now(),
      );
    }
    set(state.copyWith(sourceScanRevision: state.sourceScanRevision + 1));
  }

  /// The reveal hint for [scenarioId] newer than [sinceSeq], or null.
  ///
  /// NOT self-consuming: every queue surface mounted for the same scenario
  /// records the returned [seq] and reveals once. A hint for another scenario is
  /// left in place, so the wrong surface cannot eat the other's reveal.
  ({int seq, QueueReveal reveal})? pendingQueueReveal(
    String scenarioId, {
    required int sinceSeq,
  }) {
    final pending = _pendingReveal;
    if (pending == null || pending.scenarioId != scenarioId) return null;
    if (pending.seq <= sinceSeq) return null;
    if (DateTime.now().difference(pending.at) > _pendingRevealTtl) {
      _pendingReveal = null;
      return null;
    }
    return (seq: pending.seq, reveal: pending.reveal);
  }

  /// Signals that the ACTIVE scenario's definition changed so EVERY playback
  /// surface re-resolves: the player chrome (prev/next visibility, bar title)
  /// off [bumpPlaybackVersion], and open queue lists off [notifyQueueRefetch].
  ///
  /// Definition edits made from surfaces OTHER than the queue (the Sources /
  /// Manage "Remove", the Browse add/exclude actions) used to bump neither
  /// signal, so the player chrome kept a stale prev/next visibility while an
  /// open/re-opened queue list moved on — until a full rebuild (rotation).
  ///
  /// Batch callers must invoke this ONCE after their loop, never per item.
  /// Callers that may have removed the current item additionally re-validate it
  /// (the store cannot: `ScenarioPlaybackProvider` depends on this store).
  Future<void> notifyDefinitionChanged() async {
    await bumpPlaybackVersion();
    await notifyQueueRefetch();
  }

  /// Mirrors the active scenario's shuffle/repeat flags into the in-memory
  /// state so the player buttons can render synchronously.
  Future<void> _syncActiveScenarioShuffled() async {
    final id = state.activeScenarioId;
    if (id == null) return;
    final scenario = await _repo.getScenario(id);
    set(state.copyWith(
      activeScenarioShuffled: scenario?.order == PlaybackOrder.shuffled,
      activeScenarioRepeat: scenario?.repeatMode ?? Repeat.none,
    ));
  }

  // ── Active scenario playback state (DB-backed) ──

  Future<ScenarioState?> activeState() async {
    final id = _activeIdOrNull('activeState');
    if (id == null) return null;
    return _repo.getState(id);
  }

  /// Recovers the current playing item by its [PlaybackOccurrenceId] (C7/D4).
  Future<EffectivePlaybackItem?> getCurrentItem() async {
    final id = _activeIdOrNull('getCurrentItem');
    if (id == null) return null;
    return currentItemFor(id);
  }

  /// Recovers [scenarioId]'s OWN current playing item by its persisted
  /// occurrence. Unlike [getCurrentItem] this is not tied to the active
  /// workspace, so a view of another scenario resolves that scenario's own
  /// position instead of reporting the active one's (the "open another queue
  /// and it scrolls to the wrong row" bug).
  Future<EffectivePlaybackItem?> currentItemFor(String scenarioId) async {
    // Keep the derived index current so the recovery below is index-backed.
    await ensureQueueIndex(scenarioId);
    final s = await _repo.getState(scenarioId);
    final occurrence = s?.currentPlaybackOccurrence;
    if (occurrence == null) return null;
    // CLOSE_DEBUG_LOG
    areaKeyLog.d(
        'currentItemFor scenario=$scenarioId persisted=${occurrence.occurrenceKey}');
    final resolved = await _resolver.resolveItemByOccurrenceFor(
      scenarioId: scenarioId,
      occurrence: occurrence,
    );
    // CLOSE_DEBUG_LOG
    areaKeyLog.d(
        'currentItemFor resolved=${resolved?.occurrenceId.occurrenceKey}');
    return resolved;
  }

  /// Recovers [occurrence] within [scenarioId] for any entry point (queue,
  /// search, browse, sources). Keeps the persisted index current first, so the
  /// recovery is index-backed instead of an O(N) walk; the resolver falls back
  /// internally when the index is unavailable.
  Future<EffectivePlaybackItem?> resolveItemByOccurrence({
    required String scenarioId,
    required PlaybackOccurrenceId occurrence,
  }) async {
    await ensureQueueIndex(scenarioId);
    return _resolver.resolveItemByOccurrenceFor(
      scenarioId: scenarioId,
      occurrence: occurrence,
    );
  }

  Future<void> setCurrentItem({
    required PlaybackOccurrenceId occurrence,
    int? virtualPos,
  }) async {
    final id = _activeIdOrNull('setCurrentItem');
    if (id == null) return;
    await setCurrentItemFor(id, occurrence: occurrence, virtualPos: virtualPos);
  }

  /// Id-explicit [setCurrentItem]: persists [scenarioId]'s OWN current
  /// occurrence. The active-bound [setCurrentItem] cannot serve the 副音
  /// workspaces (they are never the active fg scenario), so 副音 records its
  /// position here to resume the same file after a restart — per entry, since
  /// each entry owns its own background workspace.
  Future<void> setCurrentItemFor(
    String scenarioId, {
    required PlaybackOccurrenceId occurrence,
    int? virtualPos,
  }) async {
    // CLOSE_DEBUG_LOG
    areaKeyLog.d(
        'setCurrentItemFor scenario=$scenarioId key=${occurrence.occurrenceKey} virtualPos=$virtualPos');
    final s = await _repo.getState(scenarioId);
    await _repo.updateState(
      (s ?? ScenarioState(scenarioId: scenarioId)).copyWith(
        currentPlaybackOccurrence: occurrence,
        currentVirtualPos: virtualPos,
        lastActiveAt: DateTime.now(),
      ),
    );
    // Mirror into the in-memory state ONLY for the active scenario (a queue
    // view highlights the active occurrence). 副音 writes are inert here.
    if (scenarioId == state.activeScenarioId) {
      set(state.copyWith(
        currentOccurrenceKey: canonicalOccurrenceKey(
          occurrence.storageId,
          occurrence.path,
          occurrence.occurrenceIndex,
        ),
      ));
      // CLOSE_DEBUG_LOG
      areaKeyLog.d('setCurrentItem mirror=${state.currentOccurrenceKey}');
    }
  }

  Future<void> toggleShuffle() async {
    final id = _activeIdOrNull('toggleShuffle');
    if (id == null) return;
    await toggleShuffleFor(id);
  }

  /// Id-explicit [toggleShuffle] for [scenarioId].
  Future<void> toggleShuffleFor(String scenarioId) async {
    final scenario = await _repo.getScenario(scenarioId);
    // Gone workspace: no-op (see [shuffleRefresh] for why the old
    // `Scenario(id: id, name: '')` fallback was an INSERT, not a patch).
    if (scenario == null) return;
    final s = await _repo.getState(scenarioId);

    if (scenario.order == PlaybackOrder.shuffled) {
      await _repo
          .updateScenario(scenario.copyWith(order: PlaybackOrder.sequential));
      await _repo.updateState(
        (s ?? ScenarioState(scenarioId: scenarioId)).copyWith(shuffleSeed: null),
      );
      await refreshScenarios();
      return;
    }

    final total = await _resolveTotal(scenarioId);
    final seed = Random().nextInt(1 << 30);
    await _repo.updateScenario(
      scenario.copyWith(order: PlaybackOrder.shuffled, sortDirection: SortDirection.asc),
    );
    await _repo.updateState(
      (s ?? ScenarioState(scenarioId: scenarioId)).copyWith(
        shuffleSeed: seed,
        shuffleVersion: (s?.shuffleVersion ?? 0) + 1,
        shuffleItemCount: total,
      ),
    );
    await refreshScenarios();
  }

  /// Flips the shuffle direction while shuffled (asc = forward permutation,
  /// desc = reversed permutation). No-op when shuffle is off.
  Future<void> toggleShuffleDirection() async {
    final id = _activeIdOrNull('toggleShuffleDirection');
    if (id == null) return;
    await toggleShuffleDirectionFor(id);
  }

  /// Id-explicit [toggleShuffleDirection] for [scenarioId].
  Future<void> toggleShuffleDirectionFor(String scenarioId) async {
    final scenario = await _repo.getScenario(scenarioId);
    if (scenario?.order != PlaybackOrder.shuffled) return;
    await _repo.updateScenario(
      scenario!.copyWith(
        sortDirection: scenario.sortDirection == SortDirection.asc
            ? SortDirection.desc
            : SortDirection.asc,
      ),
    );
    await refreshScenarios();
  }

  /// Refreshes the shuffled order: if shuffle is off, enables it first; then
  /// regenerates with a fresh seed. Used by the queue's "shuffle refresh".
  Future<void> shuffleRefresh() async {
    final id = _activeIdOrNull('shuffleRefresh');
    if (id == null) return;
    await shuffleRefreshFor(id);
  }

  /// Id-explicit [shuffleRefresh] for [scenarioId].
  Future<void> shuffleRefreshFor(String scenarioId) async {
    final scenario = await _repo.getScenario(scenarioId);
    // A setter whose workspace row is gone writes NOTHING. Falling back to
    // `Scenario(id: id, name: '')` used to INSERT a nameless `userSaved` row
    // through `updateScenario`'s upsert, so a stale id produced a phantom
    // scenario in the saved list instead of a no-op.
    if (scenario == null) return;
    final s = await _repo.getState(scenarioId);
    final total = await _resolveTotal(scenarioId);
    await _repo.updateScenario(
      scenario.copyWith(order: PlaybackOrder.shuffled),
    );
    await _repo.updateState(
      (s ?? ScenarioState(scenarioId: scenarioId)).copyWith(
        shuffleSeed: Random().nextInt(1 << 30),
        shuffleVersion: (s?.shuffleVersion ?? 0) + 1,
        shuffleItemCount: total,
      ),
    );
    await refreshScenarios();
  }

  Future<void> setRepeat(Repeat repeat) async {
    final id = _activeIdOrNull('setRepeat');
    if (id == null) return;
    final scenario = await _repo.getScenario(id);
    // Gone workspace: no-op. See [shuffleRefresh] for why the old
    // `Scenario(id: id, name: '')` fallback was an INSERT, not a patch.
    if (scenario == null) return;
    await _repo.updateScenario(scenario.copyWith(repeatMode: repeat));
    await refreshScenarios();
  }

  /// Id-explicit [setRepeat] for [scenarioId]. 副音's background workspace is
  /// never the active fg scenario, so it writes its repeat through here.
  Future<void> setRepeatFor(String scenarioId, Repeat repeat) async {
    final scenario = await _repo.getScenario(scenarioId);
    if (scenario == null) return;
    await _repo.updateScenario(scenario.copyWith(repeatMode: repeat));
    await refreshScenarios();
  }

  /// Id-explicit order writer for [scenarioId] (副音's shuffle lands on its
  /// own scenario; the store's active-scenario helpers never see it).
  Future<void> setOrderFor(
    String scenarioId,
    PlaybackOrder order, {
    int? shuffleSeed,
  }) async {
    final scenario = await _repo.getScenario(scenarioId);
    if (scenario == null) return;
    await _repo.updateScenario(scenario.copyWith(order: order));
    if (shuffleSeed != null) {
      final s = await _repo.getState(scenarioId);
      await _repo.updateState(
        (s ?? ScenarioState(scenarioId: scenarioId)).copyWith(
          shuffleSeed: shuffleSeed,
          shuffleVersion: (s?.shuffleVersion ?? 0) + 1,
        ),
      );
    }
    await refreshScenarios();
  }

  /// 副音 source-maintenance mode (ADR 0033). Written on the background
  /// workspace row; NULL on non-background rows.
  Future<void> setBackgroundSourceMode(
    String scenarioId,
    BackgroundSourceMode mode,
  ) async {
    final scenario = await _repo.getScenario(scenarioId);
    if (scenario == null) return;
    await _repo.updateScenario(scenario.copyWith(backgroundSourceMode: mode));
    await refreshScenarios();
  }

  /// 副音 sync cadence (ADR 0033).
  Future<void> setBackgroundSyncMode(
    String scenarioId,
    BackgroundSyncMode mode,
  ) async {
    final scenario = await _repo.getScenario(scenarioId);
    if (scenario == null) return;
    await _repo.updateScenario(scenario.copyWith(backgroundSyncMode: mode));
    await refreshScenarios();
  }

  Future<void> setSort(
    ScenarioSortField field,
    SortDirection direction,
  ) async {
    final id = _activeIdOrNull('setSort');
    if (id == null) return;
    await setSortFor(id, field, direction);
  }

  /// Id-explicit [setSort] for [scenarioId].
  Future<void> setSortFor(
    String scenarioId,
    ScenarioSortField field,
    SortDirection direction,
  ) async {
    final scenario = await _repo.getScenario(scenarioId);
    if (scenario == null) return;
    // Choosing a concrete field is an explicit exit from shuffle AND from the
    // custom head/tail mode; the placements stay persisted but stop applying.
    final leavingMode = scenario.order != PlaybackOrder.sequential;
    await _repo.updateScenario(
      scenario.copyWith(
        sortField: field,
        sortDirection: direction,
        order: PlaybackOrder.sequential,
      ),
    );
    if (leavingMode) {
      final s = await _repo.getState(scenarioId);
      await _repo.updateState(
        (s ?? ScenarioState(scenarioId: scenarioId))
            .copyWith(shuffleSeed: null),
      );
    }
    await refreshScenarios();
    // Order-affecting definition change: signal re-resolution (and derived
    // index rebuild) like the other definition mutations.
    await bumpPlaybackVersion();
  }

  /// Switches the active scenario to the custom (head/middle/tail) order.
  ///
  /// The current field/direction becomes the custom base order. Leaving shuffle
  /// normalises the base direction to ASC, exactly the direction shuffle itself
  /// was built on ([ScenarioResolver.baseDirectionOf]).
  Future<void> setCustomOrder() async {
    final id = _activeIdOrNull('setCustomOrder');
    if (id == null) return;
    await setCustomOrderFor(id);
  }

  /// Id-explicit [setCustomOrder] for [scenarioId].
  Future<void> setCustomOrderFor(String scenarioId) async {
    final scenario = await _repo.getScenario(scenarioId);
    if (scenario == null || scenario.order == PlaybackOrder.custom) return;
    final s = await _repo.getState(scenarioId);
    await _repo.updateScenario(
      scenario.copyWith(
        order: PlaybackOrder.custom,
        sortDirection: scenario.order == PlaybackOrder.shuffled
            ? SortDirection.asc
            : scenario.sortDirection,
      ),
    );
    await _repo.updateState(
      (s ?? ScenarioState(scenarioId: scenarioId)).copyWith(shuffleSeed: null),
    );
    await refreshScenarios();
    await bumpPlaybackVersion();
  }

  /// Toggles [Scenario.keepQueueOrder]: whether an override keeps this
  /// scenario's sort/shuffle mode instead of adopting the source view's sort.
  Future<void> setKeepQueueOrder(bool value) async {
    final id = _activeIdOrNull('setKeepQueueOrder');
    if (id == null) return;
    await setKeepQueueOrderFor(id, value);
  }

  /// Id-explicit [setKeepQueueOrder] for [scenarioId].
  Future<void> setKeepQueueOrderFor(String scenarioId, bool value) async {
    final scenario = await _repo.getScenario(scenarioId);
    if (scenario == null) return;
    await _repo.updateScenario(scenario.copyWith(keepQueueOrder: value));
    await refreshScenarios();
  }

  /// Applies a queue-generation rule captured from a source view (files-paged
  /// / lib content): sets the live sort, switches to sequential and records the
  /// rule as [Scenario.originalSortField] so the order menu's "Original" can
  /// restore it. Called on override-style population (folder/lib/multi-select
  /// replace), never on append.
  ///
  /// While [Scenario.keepQueueOrder] is ON (the default) or the order is custom,
  /// only the captured rule is recorded — the live sort/shuffle mode is the
  /// user's queue choice and MUST survive a new batch.
  Future<void> applyQueueGenerationRule({
    required ScenarioSortField sortField,
    required SortDirection sortDirection,
  }) async {
    final id = _activeIdOrNull('applyQueueGenerationRule');
    if (id == null) return;
    final scenario = await _repo.getScenario(id);
    if (scenario == null) return;
    if (scenario.keepQueueOrder || scenario.order == PlaybackOrder.custom) {
      await _repo.updateScenario(scenario.copyWith(originalSortField: sortField));
      await refreshScenarios();
      return;
    }
    final s = await _repo.getState(id);
    await _repo.updateScenario(
      scenario.copyWith(
        sortField: sortField,
        sortDirection: sortDirection,
        order: PlaybackOrder.sequential,
        originalSortField: sortField,
      ),
    );
    await _repo.updateState(
      (s ?? ScenarioState(scenarioId: id)).copyWith(shuffleSeed: null),
    );
    await refreshScenarios();
  }

  /// Applies the preview's sort view [spec] to the [scenarioId] workspace ONLY
  /// when it differs from the workspace's current Definition + state
  /// (dirty-check). Returns true when a write happened; false when the spec
  /// equals the current sort view (zero write — `originalSortField`, the
  /// shuffle seed and version stay untouched).
  Future<bool> applyPreviewSortConfig(
    String scenarioId,
    ScenarioSortSpec spec,
  ) async {
    final scenario = await _repo.getScenario(scenarioId);
    if (scenario == null) return false;
    final state = await _repo.getState(scenarioId);
    final current = ScenarioSortSpec.fromScenario(scenario, state?.shuffleSeed);
    if (spec == current) return false;
    await ScenarioCommands.applySortConfig(
      workspace: scenario,
      spec: spec,
      repo: _repo,
    );
    await refreshScenarios();
    return true;
  }

  /// Toggles the active scenario's duplicate policy (E3: only DuplicatePolicy).
  Future<void> toggleDuplicatePolicy() async {
    final id = _activeIdOrNull('toggleDuplicatePolicy');
    if (id == null) return;
    await toggleDuplicatePolicyFor(id);
  }

  /// Id-explicit [toggleDuplicatePolicy] for [scenarioId].
  Future<void> toggleDuplicatePolicyFor(String scenarioId) async {
    final scenario = await _repo.getScenario(scenarioId);
    // Gone workspace: no-op (see [shuffleRefresh]).
    if (scenario == null) return;
    final next = scenario.duplicatePolicy == DuplicatePolicy.deduplicate
        ? DuplicatePolicy.allowDuplicate
        : DuplicatePolicy.deduplicate;
    await _repo.updateScenario(scenario.copyWith(duplicatePolicy: next));
    await refreshScenarios();
    // Dedup changes the accepted stream → signal re-resolution + index rebuild.
    await bumpPlaybackVersion();
  }

  /// Sets the active scenario's 同目录连续 flag (D5/D6): when true each source
  /// is ordered by (parentPath, sortField, name) so same-directory files stay
  /// contiguous; when false each source is sorted by sortField only.
  Future<void> setSourceInternalFirst(bool value) async {
    final id = _activeIdOrNull('setSourceInternalFirst');
    if (id == null) return;
    await setSourceInternalFirstFor(id, value);
  }

  /// Id-explicit [setSourceInternalFirst] for [scenarioId].
  Future<void> setSourceInternalFirstFor(String scenarioId, bool value) async {
    final scenario = await _repo.getScenario(scenarioId);
    // Gone workspace: no-op (see [shuffleRefresh]).
    if (scenario == null) return;
    await _repo.updateScenario(scenario.copyWith(sourceInternalFirst: value));
    await refreshScenarios();
    // Order-affecting definition change: signal re-resolution so playback
    // version subscribers (prev/next visibility, lists) refresh, matching the
    // other definition mutations.
    await bumpPlaybackVersion();
  }

  // ── Resolution ──

  Future<ScenarioResolvePage> resolvePage({
    required int page,
    required int pageSize,
  }) async {
    final id = _activeIdOrNull('resolvePage');
    if (id == null) {
      // No selection: an empty page, not an exception — the queue views read
      // this before the first playback has picked a workspace.
      return ScenarioResolvePage(
        items: const [],
        totalItems: 0,
        currentPage: page,
        pageSize: pageSize,
      );
    }
    return resolvePageIndexed(id, page: page, pageSize: pageSize);
  }

  /// Index-preferred page read for [scenarioId], which need not be the active
  /// scenario (the queue page may show another one).
  ///
  /// [order] / [shuffleSeed] are a VIEW override, not a definition edit: the
  /// stored rows are the base order and the shuffle is applied lazily by the
  /// indexed read, so passing them keeps the O(pageSize) path (a caller such as
  /// 副音 pages its own shuffled view without materializing the stream).
  ///
  /// Trigger point (a): ensures the persisted derived index is current before
  /// serving the page, then seeks it in O(pageSize) instead of walking the
  /// library. Falls back to the legacy walk when indexing is unavailable.
  Future<ScenarioResolvePage> resolvePageIndexed(
    String scenarioId, {
    required int page,
    required int pageSize,
    PlaybackOrder? order,
    int? shuffleSeed,
  }) async {
    final buildId = await ensureQueueIndex(scenarioId);
    if (buildId > 0) {
      return _resolver.resolvePageIndexed(
        scenarioId: scenarioId,
        page: page,
        pageSize: pageSize,
        order: order,
        shuffleSeed: shuffleSeed,
        // Both are cache keys ONLY (see `ScenarioResolver._cacheKey`); the
        // indexed read itself re-reads `media_nodes`. They still matter here
        // because the indexed read falls back to the legacy walk whenever the
        // shared index is unavailable — and that walk serves a cached
        // resolved stream that HOLDS MediaNode snapshots.
        playbackVersion: state.playbackVersion,
        mediaRevision: state.sourceScanRevision,
      );
    }
    areaKeyLog.w('scenario $scenarioId has no usable index (buildId=$buildId): '
        'serving the legacy walk');
    return _resolver.resolvePage(
      scenarioId: scenarioId,
      page: page,
      pageSize: pageSize,
      order: order,
      shuffleSeed: shuffleSeed,
      // The persisted-config stream cache keys on playbackVersion, which lives
      // only in this store's memory (definition edits / overrides / append).
      playbackVersion: state.playbackVersion,
      // A rescan/probe rewrites media_nodes without touching any definition
      // row: keying on the media generation is what makes those writes visible
      // to an open queue.
      mediaRevision: state.sourceScanRevision,
    );
  }

  Future<ScenarioResolvePage> resolvePageFor(
    String scenarioId, {
    required int page,
    required int pageSize,
    ScenarioSortField? sortField,
    SortDirection? sortDirection,
    bool? sourceInternalFirst,
    PlaybackOrder? order,
    int? shuffleSeed,
    DuplicatePolicy? duplicatePolicy,
  }) {
    debugResolvePageForCalls++;
    // ORDER / SEED are applied lazily by the indexed read too (the stored rows
    // are the BASE order), so they keep the O(pageSize) path. A sort or dedup
    // override is a temporary view the index cannot represent: only that case
    // pays the legacy walk.
    if (sortField == null &&
        sortDirection == null &&
        sourceInternalFirst == null &&
        duplicatePolicy == null) {
      return resolvePageIndexed(
        scenarioId,
        page: page,
        pageSize: pageSize,
        order: order,
        shuffleSeed: shuffleSeed,
      );
    }
    return _resolver.resolvePage(
      scenarioId: scenarioId,
      page: page,
      pageSize: pageSize,
      sortField: sortField,
      sortDirection: sortDirection,
      sourceInternalFirst: sourceInternalFirst,
      order: order,
      shuffleSeed: shuffleSeed,
      duplicatePolicy: duplicatePolicy,
      playbackVersion: state.playbackVersion,
      mediaRevision: state.sourceScanRevision,
    );
  }

  Future<int> _resolveTotal(String scenarioId) async {
    // The index's accepted-stream count IS the shuffle space the indexed page
    // read permutes, unlike the legacy estimate, which spans filtered-out files.
    final buildId = await ensureQueueIndex(scenarioId);
    if (buildId > 0) {
      final indexed = await _resolver.indexedTotalCount(buildId);
      if (indexed != null) return indexed;
    }
    final result = await _resolver.resolvePage(
        scenarioId: scenarioId,
        page: 0,
        pageSize: 1,
        playbackVersion: state.playbackVersion,
        mediaRevision: state.sourceScanRevision);
    return result.totalItems;
  }

  // ── Scenario content management (delegated to repo) ──

  Future<void> addSource({
    required String storageId,
    required String path,
    bool recursive = false,
    ScenarioSourceKind kind = ScenarioSourceKind.folder,
  }) async {
    final id = _activeIdOrNull('addSource');
    if (id == null) return;
    await _repo.addSource(
      scenarioId: id,
      storageId: storageId,
      path: path,
      recursive: recursive,
      kind: kind,
    );
    await _notifySourceRowsChanged(id);
  }

  /// [addSource] targeting an explicit [scenarioId] instead of the active one.
  ///
  /// The open queue can page a NON-active scenario, and a row action must edit
  /// the scenario it belongs to — never whichever workspace happens to be
  /// active.
  Future<void> addSourceFor(
    String scenarioId, {
    required String storageId,
    required String path,
    bool recursive = false,
    ScenarioSourceKind kind = ScenarioSourceKind.folder,
  }) async {
    await _repo.addSource(
      scenarioId: scenarioId,
      storageId: storageId,
      path: path,
      recursive: recursive,
      kind: kind,
    );
    await _notifySourceRowsChanged(scenarioId);
  }

  Future<void> removeSource(int sourceId) async {
    final scenarioId = await _repo.removeSource(sourceId);
    if (scenarioId != null) await _notifySourceRowsChanged(scenarioId);
  }

  /// Adds a tag's active members as a scenario source (whole tag).
  ///
  /// The persisted row carries only the tag identity: the membership stays in
  /// `tag_play`, so later tag edits are reflected the next time the queue is
  /// resolved.
  Future<void> addTagSource({
    required int tagId,
    String? tagUuid,
  }) async {
    final id = _activeIdOrNull('addTagSource');
    if (id == null) return;
    await addTagSourceFor(id, tagId: tagId, tagUuid: tagUuid);
  }

  Future<void> addTagSourceFor(
    String scenarioId, {
    required int tagId,
    String? tagUuid,
  }) async {
    await _repo.addSource(
      scenarioId: scenarioId,
      storageId: '',
      path: '',
      recursive: true,
      kind: ScenarioSourceKind.tagMembers,
      tagId: tagId,
      tagUuid: tagUuid,
    );
    await _notifySourceRowsChanged(scenarioId);
    await bumpPlaybackVersion();
    await notifyQueueRefetch();
  }

  /// Batch form of [addSource] for the drag-drop append/override paths: one
  /// transaction for the whole list instead of one per folder.
  ///
  /// Each [ScenarioSourceSpec] carries its OWN [ScenarioSourceKind] ([folder] /
  /// [file]), so a batch may mix whole directories with individually picked
  /// files without either shape being silently coerced into the other.
  Future<void> addSources({
    required List<ScenarioSourceSpec> specs,
    ScenarioPlacement? placement,
    bool updatePlacement = false,
  }) async {
    final id = _activeIdOrNull('addSources');
    if (id == null) return;
    await _repo.addSources(
      scenarioId: id,
      specs: specs,
      placement: placement,
      updatePlacement: updatePlacement,
    );
    if (specs.isNotEmpty) await _notifySourceRowsChanged(id);
  }

  Future<void> addExplicitInclude({
    required String storageId,
    required String path,
  }) async {
    final id = _activeIdOrNull('addExplicitInclude');
    if (id == null) return;
    await _repo.addExplicitItem(
      scenarioId: id,
      storageId: storageId,
      path: path,
    );
  }

  Future<void> removeExplicitInclude(int includeId) =>
      _repo.removeExplicitItem(includeId);

  /// Batch form of [removeExplicitInclude] for the redundant-addition cleanup.
  Future<void> removeExplicitIncludes(Iterable<int> includeIds) =>
      _repo.removeExplicitItems(includeIds);

  /// Adds an explicit item to an arbitrary scenario (not necessarily active).
  Future<void> addExplicitItemFor({
    required String scenarioId,
    required String storageId,
    required String path,
  }) =>
      _repo.addExplicitItem(
        scenarioId: scenarioId,
        storageId: storageId,
        path: path,
      );

  /// Batch form of [addExplicitItemFor] for the drag-drop append/override
  /// paths: one transaction and one read for the whole list.
  Future<void> addExplicitItemsFor({
    required String scenarioId,
    required List<({String storageId, String path})> items,
    ScenarioPlacement? placement,
    bool updatePlacement = false,
  }) {
    // A head/tail drop is ONE append action and must stay one block even when
    // the insert loop crosses a clock second (the legacy fallback keyed on
    // `created_at` seconds split a large drop and could rotate the head
    // batch). Middle drops keep the null batch so their global addOrder
    // timeline is unchanged.
    final String? batchId =
        placement == null ? null : const Uuid().v4();
    return _repo.addExplicitItems(
      scenarioId: scenarioId,
      updatePlacement: updatePlacement,
      items: [
        for (final i in items)
          (
            storageId: i.storageId,
            path: i.path,
            batchId: batchId,
            mediaId: null,
            uiSortKey: null,
            placement: placement,
          ),
      ],
    );
  }

  Future<void> addExcludeRule(ScenarioExcludeRule rule) async {
    final id = _activeIdOrNull('addExcludeRule');
    if (id == null) return;
    await addExcludeRuleFor(id, rule);
  }

  /// Id-explicit [addExcludeRule] for [scenarioId]: the rule is written to
  /// [scenarioId]'s workspace, not the foreground's active one.
  Future<void> addExcludeRuleFor(
    String scenarioId,
    ScenarioExcludeRule rule,
  ) async {
    await _repo.addExcludeRule(scenarioId: scenarioId, rule: rule);
  }

  Future<void> removeExcludeRule(int ruleId) => _repo.removeExcludeRule(ruleId);

  // ── Source-of-truth facade (keep all DB access centralized here) ──

  Future<Scenario?> getScenario(String id) => _repo.getScenario(id);

  Future<List<ScenarioSource>> getSources(String id) async {
    final sources = await _repo.getSources(id);
    if (!sources.any((s) => s.sourceKind == ScenarioSourceKind.tagMembers)) {
      return sources;
    }
    // The persisted tag row carries only identity; hydrate the display name
    // once for every surface that lists sources.
    final tags = await DbModule.tagPlayRepo.tags();
    final byId = {for (final t in tags) t.id: t};
    final byUuid = {
      for (final t in tags)
        if (t.uuid != null) t.uuid!: t,
    };
    return [
      for (final s in sources)
        if (s.sourceKind == ScenarioSourceKind.tagMembers)
          s.copyWith(
            tagName: (s.tagUuid == null ? null : byUuid[s.tagUuid])?.name ??
                (s.tagId == null ? null : byId[s.tagId])?.name,
          )
        else
          s,
    ];
  }

  Future<List<ScenarioExplicitItem>> getExplicitItems(String id) =>
      _repo.getExplicitItems(id);

  Future<List<ScenarioExcludeRule>> getExcludeRules(String id) =>
      _repo.getExcludeRules(id);

  Future<ScenarioState?> getState(String id) => _repo.getState(id);

  Future<void> updateState(ScenarioState state) => _repo.updateState(state);

  /// Ensures THIS window's playing workspace row exists.
  ///
  /// Primary (slot 1) → the historical single shared SystemPlaying row.
  /// Extra windows → their own private row (id in the session blob), created
  /// lazily on first use and reused afterwards. See [systemPlayingScenario].
  Future<Scenario> ensureSystemPlayingScenario() async {
    if (AppInstance.isPrimary) return _repo.ensureSystemPlayingScenario();

    final existingId = state.instanceWorkspaceId;
    if (existingId != null) {
      final existing = await _repo.getScenario(existingId);
      if (existing != null && existing.type == ScenarioKind.systemPlaying) {
        if (!state.scenarios.any((c) => c.id == existing.id)) {
          await refreshScenarios();
        }
        return existing;
      }
    }

    final created = await _repo.createSystemPlayingWorkspace(
      name: '${ScenarioRepository.systemPlayingScenarioName} #${AppInstance.slotLabel}',
    );
    _trackEphemeralWorkspace(created.id);
    set(state.copyWith(instanceWorkspaceId: created.id));
    await save(state);
    await refreshScenarios();
    return created;
  }

  /// The single 副音 (background) workspace, if it already exists.
  Future<Scenario?> getBackgroundWorkspace() => _repo.getBackgroundWorkspace();

  /// Ensures the single 副音 (background) workspace exists. It is a second,
  /// independent instance of the scenario mechanism: its definition (sources /
  /// sort / shuffle / dedup / excludes) drives 副音's queue exactly like
  /// SystemPlaying drives the foreground's, without touching the foreground
  /// player.
  Future<Scenario> ensureBackgroundWorkspace() async {
    final existing = await _repo.getBackgroundWorkspace();
    if (existing != null) {
      return existing;
    }
    final created = await _repo.ensureBackgroundWorkspace();
    await refreshScenarios();
    return created;
  }

  /// Resolves an independent entry's 副音 workspace: reuses [existingId] when
  /// it still points at a live [ScenarioKind.entryBackground] row, otherwise
  /// lazily creates a fresh one. Mirrors [ensureEntryWorkspace], so every
  /// entry has its own fg/bg PAIR.
  Future<Scenario> ensureEntryBackgroundWorkspace(String? existingId) async {
    if (existingId != null) {
      final existing = await _repo.getScenario(existingId);
      if (existing != null &&
          existing.type == ScenarioKind.entryBackground) {
        return existing;
      }
    }
    final created = await _repo.createEntryBackgroundWorkspace();
    // NOT tracked as ephemeral: this is the entry's CANONICAL row (shared by
    // every window and the desktop shortcut), not a row this window owns.
    // Purging it on a throwaway window's exit would leave the entry pointing
    // at a deleted id and lose the definition.
    await refreshScenarios();
    return created;
  }

  Future<void> deleteEntryBackgroundWorkspace(String id) async {
    await _repo.deleteEntryBackgroundWorkspace(id);
    await refreshScenarios();
  }

  /// The id THIS window claims for [entryId]'s workspace, or null.
  ///
  /// Synchronous on purpose: the context resolvers ([currentPlaybackWorkspace]
  /// and friends) are pure reads over the already-loaded mirror.
  String? claimedEntryWorkspaceId(String entryId, {bool background = false}) =>
      _entryClaims[_entryClaimKey(entryId, background: background)];

  static String _entryClaimKey(String entryId, {required bool background}) =>
      'entry:$entryId:${background ? 'bg' : 'fg'}';

  /// Resolves the workspace THIS WINDOW plays an independent entry in.
  ///
  /// Primary (slot 1) → the entry's canonical row ([sharedId]), i.e. the
  /// historical behavior. Extra window → its own claimed row, minted on first
  /// use and seeded with the canonical row's DEFINITION (sources / sort /
  /// excludes) but NOT its playback state: sources are shared intent, while the
  /// queue and current item belong to the window that is playing.
  ///
  /// Editing an entry's sources from an extra window therefore only changes that
  /// window's copy — the accepted trade-off of never letting two windows write
  /// one queue.
  Future<Scenario> ensureWindowEntryWorkspace({
    required String entryId,
    String? sharedId,
    bool background = false,
  }) async {
    if (AppInstance.isPrimary) {
      return background
          ? ensureEntryBackgroundWorkspace(sharedId)
          : ensureEntryWorkspace(sharedId);
    }

    final ScenarioKind kind = background
        ? ScenarioKind.entryBackground
        : ScenarioKind.entryWorkspace;

    final String? claimed =
        claimedEntryWorkspaceId(entryId, background: background);
    if (claimed != null) {
      final existing = await _repo.getScenario(claimed);
      if (existing != null && existing.type == kind) {
        if (!state.scenarios.any((c) => c.id == existing.id)) {
          await refreshScenarios();
        }
        return existing;
      }
    }

    final created = background
        ? await _repo.createEntryBackgroundWorkspace()
        : await _repo.createEntryWorkspace();
    await _rememberEntryClaim(entryId, created.id, background: background);
    _trackEphemeralWorkspace(created.id);

    // Seed the definition from the canonical row when one exists. Re-read it:
    // the caller may have just applied a first-launch seed through `override`.
    final source = sharedId == null ? null : await _repo.getScenario(sharedId);
    if (source != null && source.type == kind) {
      await ScenarioCommands.override(
        workspace: created,
        source: source,
        copyState: false,
        repo: _repo,
      );
    }
    await refreshScenarios();
    return created;
  }

  Future<void> _rememberEntryClaim(
    String entryId,
    String scenarioId, {
    required bool background,
  }) async {
    _entryClaims = {
      ..._entryClaims,
      _entryClaimKey(entryId, background: background): scenarioId,
    };
    try {
      await getSessionKvStore().write(
        key: _claimsKey,
        value: json.encode(_entryClaims),
      );
    } catch (e) {
      // Best-effort: a lost claim only mints a fresh private row next launch.
      areaKeyLog.w('entry workspace claim write failed: $e');
    }
  }

  Future<void> _loadEntryClaims() async {
    try {
      final raw = await getSessionKvStore().read(key: _claimsKey);
      if (raw == null) return;
      final decoded = json.decode(raw) as Map<String, dynamic>;
      _entryClaims = {for (final e in decoded.entries) e.key: '${e.value}'};
    } catch (e) {
      areaKeyLog.w('entry workspace claim read failed: $e');
    }
  }

  /// Registers a row an EPHEMERAL window minted for deletion on window close.
  ///
  /// An ephemeral window has no persistent slot, so nothing could ever claim its
  /// rows again; leaving them for the 30-day sweep would be pure litter.
  ///
  /// ONLY per-window rows belong here (the private SystemPlaying instance and
  /// the entry claim rows). Canonical entry rows are shared state owned by the
  /// entry — see [ensureEntryWorkspace].
  void _trackEphemeralWorkspace(String id) {
    if (!AppInstance.isEphemeral) return;
    if (!_ephemeralCreated.contains(id)) _ephemeralCreated.add(id);
    if (_ephemeralCleanupRegistered) return;
    _ephemeralCleanupRegistered = true;
    AppShutdown.registerSave(_purgeEphemeralWorkspaces);
  }

  static Future<void> _purgeEphemeralWorkspaces() async {
    if (_ephemeralCreated.isEmpty) return;
    final ids = List<String>.from(_ephemeralCreated);
    _ephemeralCreated.clear();
    if (!DbModule.isReady) return;
    for (final id in ids) {
      try {
        await DbModule.scenarioRepo.purgeInternalWorkspace(id);
      } catch (e) {
        areaKeyLog.w('ephemeral workspace purge failed for $id: $e');
      }
    }
  }

  /// Test seam for the window-exit purge (normally registered on shutdown).
  @visibleForTesting
  static Future<void> debugPurgeEphemeralWorkspaces() =>
      _purgeEphemeralWorkspaces();

  /// Resolves the entry workspace for a custom desktop entry: reuses
  /// [existingId] when it still points at a live [ScenarioKind.entryWorkspace]
  /// row, otherwise lazily creates a fresh one (and refreshes the mirror).
  ///
  /// This is the entry's CANONICAL row (the one its desktop shortcut and the
  /// primary window play). An extra window must call
  /// [ensureWindowEntryWorkspace] to get its own private queue.
  Future<Scenario> ensureEntryWorkspace(String? existingId) async {
    if (existingId != null) {
      final existing = await _repo.getScenario(existingId);
      if (existing != null &&
          existing.type == ScenarioKind.entryWorkspace) {
        return existing;
      }
    }
    final created = await _repo.createEntryWorkspace();
    // Canonical row, NOT ephemeral-owned: see ensureEntryBackgroundWorkspace.
    await refreshScenarios();
    return created;
  }

  Future<void> deleteEntryWorkspace(String id) async {
    await _repo.deleteEntryWorkspace(id);
    await refreshScenarios();
  }

  Future<void> clearSources(String id) async {
    await _repo.clearSources(id);
    await _notifySourceRowsChanged(id);
  }

  Future<void> clearExplicitItems(String id) => _repo.clearExplicitItems(id);

  Future<void> clearExcludes(String id) => _repo.clearExcludes(id);

  Future<void> clearTemporaryExcludes(String id) =>
      _repo.clearTemporaryExcludes(id);

  Future<void> updateScenario(Scenario scenario) =>
      _repo.updateScenario(scenario);

  /// Override the SystemPlaying workspace from [source]'s Definition + State,
  /// then refresh the in-memory scenario mirror (source of truth).
  Future<void> overrideWorkspace({
    required Scenario workspace,
    Scenario? source,
    bool importPersistentExcludes = true,
    bool importTemporaryExcludes = false,
  }) async {
    await ScenarioCommands.override(
      workspace: workspace,
      source: source,
      importPersistentExcludes: importPersistentExcludes,
      importTemporaryExcludes: importTemporaryExcludes,
      repo: _repo,
    );
    // v6-D1: replacing the SystemPlaying scope invalidates any parked search
    // session bound to the pre-override workspace.
    bumpWorkspaceOverrideRevision();
    await refreshScenarios();
    await _notifySourceRowsChanged(workspace.id);
  }

  /// Append [source]'s Definition into the workspace, then refresh the mirror.
  Future<void> appendWorkspace({
    required Scenario workspace,
    required Scenario source,
    bool importPersistentExcludes = true,
  }) async {
    await ScenarioCommands.append(
      workspace: workspace,
      source: source,
      importPersistentExcludes: importPersistentExcludes,
      repo: _repo,
    );
    await refreshScenarios();
  }

  /// Override the [targetScenarioId] userSaved scenario from the workspace
  /// (save-dialog "Override it", D5), then refresh the mirror.
  Future<void> overrideOther({
    required Scenario workspace,
    required String targetScenarioId,
    String? description,
  }) async {
    await ScenarioCommands.overrideTarget(
      workspace: workspace,
      targetScenarioId: targetScenarioId,
      description: description,
      repo: _repo,
    );
    await refreshScenarios();
  }

  /// Append the workspace's content into the [targetScenarioId] userSaved
  /// scenario with source dedup (save-dialog "Append to it", D6/D7), then
  /// refresh the mirror.
  Future<void> appendOther({
    required Scenario workspace,
    required String targetScenarioId,
    String? description,
  }) async {
    await ScenarioCommands.appendTarget(
      workspace: workspace,
      targetScenarioId: targetScenarioId,
      description: description,
      repo: _repo,
    );
    await refreshScenarios();
  }

  /// Save the workspace as a new userSaved scenario, then refresh the mirror.
  ///
  /// Only this path increments [PlaybackScenarioStoreState.saveCounter] (D2)
  /// and persists it explicitly — the store otherwise only saves on dispose.
  Future<Scenario> saveWorkspaceAs(
    Scenario workspace, {
    String? name,
    String? description,
  }) async {
    final created = await ScenarioCommands.saveAs(
      workspace: workspace,
      name: name,
      description: description,
      repo: _repo,
    );
    set(state.copyWith(saveCounter: state.saveCounter + 1));
    await save(state);
    await refreshScenarios();
    return created;
  }

  /// Default name for the next save-as-new: `Scenario N` where N starts from
  /// counter+1 and skips any occupied name (D1).
  String nextDefaultScenarioName() {
    final taken = state.scenarios
        .where((s) => s.type == ScenarioKind.userSaved)
        .map((s) => s.name)
        .toSet();
    var n = state.saveCounter + 1;
    while (taken.contains('Scenario $n')) {
      n++;
    }
    return 'Scenario $n';
  }

  /// True when the workspace has no sources AND no explicit items (O1/D17:
  /// persistent-only excludes still count as empty).
  Future<bool> isWorkspaceEmpty(String scenarioId) async {
    final sources = await _repo.getSources(scenarioId);
    if (sources.isNotEmpty) return false;
    final items = await _repo.getExplicitItems(scenarioId);
    return items.isEmpty;
  }

  /// Sync the workspace back to its origin (E2), then refresh the mirror.
  Future<bool> syncWorkspaceBack(Scenario workspace) async {
    final ok = await ScenarioCommands.syncBack(
      workspace: workspace,
      repo: _repo,
    );
    await refreshScenarios();
    return ok;
  }

  /// Reloads the scenario list mirror from the DB after any write that changes
  /// scenario definition (sort/order/duplicate/repeat/original rule) so
  /// `state.scenarios` stays the source of truth for `select`-driven UI.
  Future<void> refreshScenarioMirror() => refreshScenarios();

  /// The active scenario id, or null when this window has NO selection.
  ///
  /// "Nothing selected" is a legal state: a fresh install, and an extra
  /// window whose own playing workspace could not be created (or whose row
  /// was reclaimed). The active-bound operations below degrade to a no-op in
  /// that state instead of throwing: most of them are reached from unawaited
  /// UI / keyboard callbacks, where a StateError becomes an unhandled zone
  /// error, and in the resume chain it would abort the whole startup routing
  /// and leave an empty window.
  ///
  /// [op] names the caller for the log line.
  String? _activeIdOrNull(String op) {
    final id = state.activeScenarioId;
    if (id == null) {
      areaKeyLog.d('$op: no active scenario; no-op');
    }
    return id;
  }

  // ── Persistence (active scenario selection only) ──

  @override
  Future<PlaybackScenarioStoreState?> load() async {
    // Claims come from their own session key and are read BEFORE the state blob
    // (which may be absent): a missing blob must not lose this window's claim.
    await _loadEntryClaims();
    try {
      final storage = getSessionKvStore();
      final raw = await storage.read(key: _activeScenarioKey);
      if (raw == null) return null;
      // Clamp the per-surface page sizes ON READ: a size persisted by an older
      // build (the prompt used to allow 100000) would otherwise materialize a
      // huge page on upgrade.
      final loaded = PlaybackScenarioStoreState.fromJson(json.decode(raw));
      return loaded.copyWith(
        playingScenarioQueuePageSize:
            clampPageSize(loaded.playingScenarioQueuePageSize),
        scenarioPreviewQueuePageSize:
            clampPageSize(loaded.scenarioPreviewQueuePageSize),
        scenarioManagePageSize: clampPageSize(loaded.scenarioManagePageSize),
      );
    } catch (e) {
      areaKeyLog.e('Error loading PlaybackScenarioStore: $e');
    }
    return null;
  }

  @override
  Future<void> save(PlaybackScenarioStoreState s) async {
    try {
      final storage = getSessionKvStore();
      await storage.write(
        key: _activeScenarioKey,
        value: json.encode(s.toJson()),
      );
    } catch (e) {
      areaKeyLog.e('Error saving PlaybackScenarioStore: $e');
    }
  }
}

PlaybackScenarioStore usePlaybackScenarioStore() =>
    create(() => PlaybackScenarioStore());

/// The membership cutoff for a tag: the STRICTER of the caller's [addedAfter]
/// window and the tag's own [retention].
///
/// A tag with a retention window used to REPLACE the caller's window with
/// `now - retention`, silently widening an incremental read back to the whole
/// retention span (the caller's constraint was the more recent one). Taking the
/// later of the two keeps both constraints: nothing older than `now - retention`
/// is active, and nothing older than the caller asked for is returned either.
///
/// Pure so the policy is unit-testable without a database.
DateTime? tagMembershipCutoff({
  required DateTime? addedAfter,
  required Duration? retention,
  required DateTime now,
}) {
  if (retention == null) return addedAfter;
  final retentionCutoff = now.subtract(retention);
  if (addedAfter == null) return retentionCutoff;
  return addedAfter.isAfter(retentionCutoff) ? addedAfter : retentionCutoff;
}
