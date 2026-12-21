import 'dart:convert';
import 'dart:typed_data';

import 'package:iris/features/media_library/model/db/repositories/sub/media_node_repository.dart';
import 'package:iris/features/media_library/model/enum/basic_enum.dart';
import 'package:iris/features/media_library/model/media_lib/media_node.dart';
import 'package:iris/features/media_library/services/media_progress_claim.dart';
import 'package:iris/features/meta_settings/engine/browse_scope_snapshot.dart'
    show currentBrowseScopeMediaTypes;
import 'package:iris/features/media_library/play_queue/engine/shuffle_engine.dart';
import 'package:iris/features/scenario_playback/model/db/dao/media_order_dao.dart';
import 'package:iris/features/scenario_playback/model/db/dao/scenario_queue_index_dao.dart';
import 'package:iris/features/scenario_playback/model/db/dao/scenario_shared_index_dao.dart';
import 'package:iris/features/scenario_playback/model/db/repositories/scenario_repository.dart';
import 'package:iris/features/scenario_playback/model/domain/effective_playback_item.dart';
import 'package:iris/features/scenario_playback/model/domain/origin_reference.dart';
import 'package:iris/features/scenario_playback/model/domain/playback_occurrence_id.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_exclude_rule.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_explicit_item.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_source.dart';
import 'package:iris/features/scenario_playback/model/domain/virtual_child_entry.dart';
import 'package:iris/features/scenario_playback/model/enum/duplicate_policy.dart';
import 'package:iris/features/scenario_playback/model/enum/exclude_scope.dart';
import 'package:iris/features/scenario_playback/model/enum/exclude_rule_kind.dart';
import 'package:iris/features/scenario_playback/model/enum/playback_order.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_placement.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_sort_field.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_source_kind.dart';
import 'package:iris/features/scenario_playback/resolver/scenario_queue_builder.dart';
import 'package:iris/features/scenario_playback/resolver/scenario_source_provider.dart';
import 'package:iris/features/scenario_playback/resolver/bit_vector.dart';
import 'package:iris/features/scenario_playback/resolver/base_order_view.dart';
import 'package:iris/features/scenario_playback/resolver/merged_order_codec.dart';
import 'package:iris/features/scenario_playback/resolver/scenario_order_comparator.dart';
import 'package:iris/features/scenario_playback/resolver/shared_base_order.dart';
import 'package:iris/features/scenario_playback/resolver/shared_index_codec.dart';
import 'package:iris/features/scenario_playback/resolver/shared_media_order.dart';
import 'package:iris/features/scenario_playback/resolver/shared_row_overlay.dart';
import 'package:iris/features/tag_play/services/tag_expiry_bucket.dart';
import 'package:iris/features/virtual_media/model/domain/vm_rule.dart';
import 'package:iris/features/virtual_media/model/enum/vm_enums.dart';
import 'package:iris/features/virtual_media/resolver/vm_fake_cut_exclusions.dart';
import 'package:iris/features/virtual_media/resolver/vm_overlay.dart';
import 'package:iris/features/virtual_media/resolver/vm_resolver.dart';
import 'package:iris/features/virtual_media/resolver/vm_stream_merge.dart';
import 'package:iris/features/virtual_media/rule/vm_title_composer.dart';
import 'package:iris/features/virtual_media/service/vm_overlay_service.dart';
import 'package:iris/features/virtual_media/vm_l10n.dart';
import 'package:iris/utils/logger.dart';
import 'package:iris/utils/natural_sort_key.dart';
import 'package:iris/utils/path_conv.dart';

/// Whether the index-backed read paths serve from the SHARED-ORDER index (v44).
///
/// ON: EVERY index-backed read path — page window, single-item seek, occurrence
/// recovery, total count, tag view, tag counts, VM search — is served from the
/// shared index. The semantics were pinned item-for-item against the v43 rows by
/// the three-way parity harness (`test/scenario_shared_index_read_test.dart`,
/// plain / VM-group / exclude+dedup / overlapping-source / shuffled / file-source
/// scenarios, gate-is-an-ORDER-invariant, stale order refused) while those rows
/// still existed, and are frozen as goldens
/// (`test/scenario_shared_index_golden_test.dart`) — the regression net now that
/// v45 dropped the tables.
///
/// The shared index is the ONLY persisted representation, so a build it cannot
/// express (a node the storage's shared order does not contain, a provider whose
/// order disagrees with the shared order — see `_finishSharedIndex`) has nothing
/// to serve and degrades to the LEGACY walk, never to a stale or empty read.
/// Explicit items and placeholder rows ARE expressible (merged base order +
/// placeholder tail). Turning this off is the rollback: every read path then
/// takes the legacy walk, and no migration is needed.
const bool kUseSharedIndexRead = true;

final _log = AreaKeyLog(LogKeys.mediaProbe);

/// Upper bound on a cached materialized VM stream, sized for a low-end
/// (~1000 CNY) phone.
///
/// Memory math: one merged `EffectivePlaybackItem` holds a `MediaFile`
/// (~0.8-1.2 KB: id + storageId + path list + name + uri + numeric fields)
/// plus occurrence/origins (~0.3-0.5 KB); a `VirtualSegment` in the groups map
/// adds ~0.4-0.6 KB per covered item. Budget ~3-4 KB per item, so 5000 items
/// caps the retained cache at roughly:
///   resident  merged + groups + representative  ~= 5000 x 3 KB  ~= 15 MB
///   transient full-walk segment nodes (freed after the walk) ~= a few MB more
/// i.e. a ~15-20 MB peak inside the resolver.
///
/// Why that is safe on a 1000 CNY Android phone: such devices ship 3-4 GB RAM
/// (2 GB floor), but a 32-bit Flutter process is limited to a ~1.5-2 GB
/// address space and Android kills backgrounded apps well before that. This
/// cache is NOT a new permanent allocation — it only retimes an item graph the
/// resolve path already built per call; the win is keeping ONE copy instead of
/// rebuilding it per page. 15 MB is ~1% of the 1.5 GB budget and ~5% of a
/// conservative 300 MB app ceiling, so it never becomes the OOM trigger.
///
/// Above this bound the resolver degrades to the lazy, memory-safe (slower)
/// walk: no stream is retained, and (O3b) source segments fall back to the
/// rolling-window LRU instead of a full materialization. That path is the
/// pre-existing behavior, so a huge library is never made worse than today.
const int kResolveCacheMaxItems = 5000;

/// A paginated resolution result for a Scenario (C9: real-time pagination).
class ScenarioResolvePage {
  final List<EffectivePlaybackItem> items;
  final int totalItems;
  final int currentPage;
  final int pageSize;
  final int totalPages;

  ScenarioResolvePage({
    required this.items,
    required this.totalItems,
    required this.currentPage,
    required this.pageSize,
  }) : totalPages = ((totalItems / pageSize).ceil()).clamp(1, 99999).toInt();

  bool get isEmpty => items.isEmpty;
}

/// One index-backed Virtual Merge search hit: a group row of a scenario's
/// current generation, with its display title rebuilt from the owning rule and
/// the identity of its representative (first visible) member, so a search
/// result can be opened exactly like the queue's merged row.
class VmSearchGroupHit {
  /// Group identity (`ruleId|root|#seq`) — the persisted `group_id`.
  final String scopeKey;

  /// Composed title WITHOUT the `[vm] ` prefix (the search segment adds it).
  final String title;
  final int segmentCount;
  final int totalDurationMs;
  final String storageId;
  final String path;
  final String? uri;
  final int occurrenceIndex;

  const VmSearchGroupHit({
    required this.scopeKey,
    required this.title,
    required this.segmentCount,
    required this.totalDurationMs,
    required this.storageId,
    required this.path,
    required this.uri,
    required this.occurrenceIndex,
  });
}

/// Resolves a Scenario into paginated [EffectivePlaybackItem]s (A2).
///
/// Execution order (v6):
///
/// 1. Load scenario Definition (sources by sortOrder, explicit items by
///    batchId/addOrder, excludes) + state (shuffle seed).
/// 2. Build segments (folder/file source segments + explicit segment).
/// 3. Merge into one virtual index space; each item gets a PlaybackOccurrenceId.
/// 4. Conditional dedup by mediaRef (NEVER mediaId):
///    deduplicate → keep first; allowDuplicate → keep all, mark duplicated.
/// 5. Apply exclusions: scenario-scope + source-scope.
/// 6. Attach metadata → EffectivePlaybackItem.
/// 7. Sort (folder segments by Scenario.sortField) / shuffle (Feistel).
/// 8. Return paginated result.
///
/// The resolved queue is runtime data only and never fully materialized.
class ScenarioResolver {
  final ScenarioRepository repo;
  final MediaNodeRepository nodeRepo;
  final Map<ScenarioSourceKind, ScenarioSourceProvider> providers;

  /// [scopedMediaTypes] feeds the default folder provider's browse-scope
  /// snapshot (defaults to the global funnel). Store-free environments pin
  /// the legacy semantics by passing `() => null`.
  ScenarioResolver({
    required this.repo,
    required this.nodeRepo,
    List<MediaType>? Function()? scopedMediaTypes,
    Map<ScenarioSourceKind, ScenarioSourceProvider>? providers,
    Future<List<VirtualMediaRule>> Function()? vmRulesProvider,
    /// Optional per-scenario VM gate: returns false to make [scenarioId]'s
    /// resolution ignore virtual-merge rules entirely. 副音 workspaces opt out
    /// (their list is a plain real-single-file list), while the foreground
    /// scenarios keep merging — and ONE resolver serves both, so the switch
    /// must be per-scenario. Null = VM enabled for every scenario.
    Future<bool> Function(String scenarioId)? vmEnabledFor,
    int maxCachedItems = kResolveCacheMaxItems,
    ScenarioQueueIndexDao? queueIndexDao,
    MediaOrderDao? mediaOrderDao,
    ScenarioSharedIndexDao? sharedIndexDao,
    Future<int> Function(String storageId)? mediaRevisionProvider,
    Future<List<int>> Function(int tagId, DateTime? addedAfter)?
        tagMemberNodeIds,
    Future<List<({int tagId, int nodeId})>> Function(DateTime? addedAfter)?
        tagMembersByTag,
    /// Resolves a `tagMembers` source. Null keeps tag sources unavailable
    /// (store-free tests that only exercise path sources).
    ScenarioSourceProvider? tagMembersProvider,
    /// Monotonic tag membership counter (part of the definition signature).
    Future<int> Function(int tagId)? tagMembershipRevision,
    /// Storages currently contributing members to a tag; the resolver expands
    /// one tag source into one segment per storage.
    Future<Set<String>> Function(int tagId)? tagMemberStorages,
    bool useSharedIndexRead = kUseSharedIndexRead,
    DateTime Function()? clock,
  })  : providers = providers ??
            _defaultProviders(
              scopedMediaTypes: scopedMediaTypes ?? currentBrowseScopeMediaTypes,
              tagMembersProvider: tagMembersProvider,
            ),
        _vmRulesProvider =
            vmRulesProvider ?? VirtualMediaService.instance.enabledRules,
        _vmEnabledFor = vmEnabledFor,
        _maxCachedItems = maxCachedItems,
        _queueIndexDao = queueIndexDao,
        _mediaOrderDao = mediaOrderDao,
        _sharedIndexDao = sharedIndexDao,
        _mediaRevisionProvider = mediaRevisionProvider,
        _tagMemberNodeIds = tagMemberNodeIds,
        _tagMembersByTag = tagMembersByTag,
        _tagMembershipRevision =
            tagMembershipRevision ?? ((_) async => 0),
        _tagMemberStorages =
            tagMemberStorages ?? ((_) async => const <String>{}),
        _clock = clock ?? DateTime.now,
        _useSharedIndexRead = useSharedIndexRead,
        // Same filter the folder provider uses, so the shared order's positions
        // and the provider's listing cannot disagree on media types.
        _scopedMediaTypes = scopedMediaTypes ?? currentBrowseScopeMediaTypes;

  static Map<ScenarioSourceKind, ScenarioSourceProvider> _defaultProviders({
    required List<MediaType>? Function() scopedMediaTypes,
    ScenarioSourceProvider? tagMembersProvider,
  }) {
    return <ScenarioSourceKind, ScenarioSourceProvider>{
      ScenarioSourceKind.folder:
          FolderSourceProvider(scopedMediaTypes: scopedMediaTypes),
      ScenarioSourceKind.file: const FileSourceProvider(),
      if (tagMembersProvider != null)
        ScenarioSourceKind.tagMembers: tagMembersProvider,
    };
  }

  /// Enabled VM rules, injectable for store-free tests. Production reads the
  /// cached [VirtualMediaService] snapshot.
  final Future<List<VirtualMediaRule>> Function() _vmRulesProvider;

  /// Per-scenario VM gate (see the constructor). Null = enabled everywhere.
  final Future<bool> Function(String scenarioId)? _vmEnabledFor;

  /// Effective VM rules for [scenarioId]: the global set, or empty when the
  /// scenario opts out (see [_vmEnabledFor]). Every VM read funnels through
  /// here so a single per-scenario opt-out is enough — the merged page, the
  /// derived queue index and the definition signature all agree.
  Future<List<VirtualMediaRule>> _vmRulesFor(String scenarioId) async {
    if (await _vmEnabledFor?.call(scenarioId) == false) {
      return const <VirtualMediaRule>[];
    }
    return _vmRulesProvider();
  }

  /// Item cap governing both the full-walk materialization and the retained
  /// merged-stream cache (see [kResolveCacheMaxItems]).
  final int _maxCachedItems;

  /// Persisted derived queue index meta: the current build id per scenario and
  /// its accepted count. Its ROW tables (v43 entries/groups) are retired — the
  /// shared index below is the only representation — but the meta row stays: the
  /// shared index's GC and the read paths' `currentBuildId` need it.
  ///
  /// Null disables index building so store-free tests keep the pure in-memory
  /// resolver behavior.
  final ScenarioQueueIndexDao? _queueIndexDao;

  /// Shared-order index (v44): the shared media orders and the per-scenario
  /// bitmaps. Either null disables it, in which case no index is written and the
  /// read paths take the legacy walk.
  final MediaOrderDao? _mediaOrderDao;
  final ScenarioSharedIndexDao? _sharedIndexDao;

  /// Scoped media revision per storage (the store's `media_rev:scope:<id>`),
  /// used to stamp/validate the shared orders. A shared order built against a
  /// stale revision would map ranks to the wrong nodes, so both sides must key
  /// on ONE revision source; the store is that source.
  final Future<int> Function(String storageId)? _mediaRevisionProvider;

  /// The browse-scope media-type filter the providers use; the shared order must
  /// be built with the SAME set or its positions would not match the providers.
  final List<MediaType>? Function() _scopedMediaTypes;

  /// Tag membership as MEDIA NODE IDS (`video_tag_members` joined to
  /// `media_nodes`), with the optional added-at cutoff. Injected because the
  /// resolver has no tag repository.
  ///
  /// Only the SHARED tag read needs it, and only the caller can resolve it; when
  /// it is absent a tag read DECLINES (null) instead of guessing — the other
  /// reads are unaffected.
  final Future<List<int>> Function(int tagId, DateTime? addedAfter)?
      _tagMemberNodeIds;

  /// Every tag's member node ids as `(tagId, nodeId)` pairs, for the shared
  /// intersection count. Injected alongside [_tagMemberNodeIds] (same tag DAO).
  final Future<List<({int tagId, int nodeId})>> Function(DateTime? addedAfter)?
      _tagMembersByTag;

  /// Tag membership counter (see `video_tags.membership_revision`).
  final Future<int> Function(int tagId) _tagMembershipRevision;

  /// Wall clock for the retention bucket (injectable in tests).
  final DateTime Function() _clock;

  /// Storages with active members of a tag.
  final Future<Set<String>> Function(int tagId) _tagMemberStorages;

  /// Whether the read path serves from the shared-order index. OFF is the
  /// rollback: every read then takes the legacy walk, which needs no migration.
  final bool _useSharedIndexRead;

  /// Decoded shared indexes, most-recently-used last (a small LRU). One entry is
  /// the base order (4 B per node) plus bitmaps, so at 500k a handful is tens of
  /// MB; cap it rather than following the 8 materialized scenarios.
  static const int _sharedIndexCacheMax = 2;
  final Map<int, _SharedIndex> _sharedIndexCache = {};

  /// Format version of the derived queue index, mixed into
  /// [definitionSignatureWithStorages] so a code-level change that alters the
  /// persisted generation (row encoding, group numbering, overlay semantics)
  /// rebuilds it even when no definition/media row changed.
  /// v2 = chunk numbers scoped per directory / per rule.
  /// v3 = ORDER BY semantics (deterministic name/path tail, NULLs last on both
  /// query paths, millisecond `modified_at`).
  /// v4 = global base order (cross-source/cross-storage/explicit-item merge)
  /// plus the VM element-axis permutation, and `0` treated as unknown for
  /// size/duration in the ORDER BY.
  /// v5 = merged base order v2: a stream carries its ORDER LENGTH, so a sparse
  /// (sub-range) contribution is representable instead of being refused.
  /// v6 = the custom order is persisted as a sequence of append blocks
  /// (decision 0011), and the signature covers a row's placement and its append
  /// batch/`created_at` (both now shape the queue).
  static const int indexFormatVersion = 6;

  /// The decoded shared index for [buildId], or null when it is absent,
  /// unreadable, or was built against a revision whose order is gone.
  ///
  /// Never throws into the read path: a corrupt or mismatched blob must fall
  /// back to the legacy walk, never fail the page.
  Future<_SharedIndex?> _loadSharedIndex(int buildId) async {
    final cached = _sharedIndexCache.remove(buildId);
    if (cached != null) {
      _sharedIndexCache[buildId] = cached; // refresh LRU position
      return cached;
    }
    final sharedDao = _sharedIndexDao;
    final orderDao = _mediaOrderDao;
    if (sharedDao == null || orderDao == null) return null;
    try {
      final blobs = await sharedDao.read(buildId);
      if (blobs == null) {
        _log.w('shared index absent for build=$buildId: no persisted blob '
            '(the build refused it, or the generation was evicted)');
        return null;
      }
      final stored = SharedIndexCodec.decodeSlices(blobs.slices);
      final accepted = SharedIndexCodec.decodeBitmap(blobs.accepted);
      final BaseOrderView base;
      if (stored is BlocksBaseOrder) {
        // Custom order: concatenated append blocks (decision 0011). Orders are
        // read once per (key, revision); two blocks may share a storage's order.
        final orders = <String, Int32List?>{};
        Future<Int32List?> readOrder(String key, int rev) async {
          final cacheKey = '$key@$rev';
          if (orders.containsKey(cacheKey)) return orders[cacheKey];
          final order = await orderDao.read(key, mediaRev: rev);
          orders[cacheKey] = order;
          return order;
        }

        final blocks = <BaseOrderBlock>[];
        var entries = 0;
        for (final block in stored.blocks) {
          switch (block) {
            case StoredSliceBlock():
              final order = await readOrder(block.orderKey, block.mediaRev);
              // A bitmap is positions in THIS sequence: a different length
              // means the blob does not describe the order the store holds.
              if (order == null || order.length != block.bits.length) {
                _log.w('shared index unusable for build=$buildId: slice order '
                    '"${block.orderKey}" missing or its length changed');
                return null;
              }
              blocks.add(SliceOrderBlock(order: order, bits: block.bits));
              entries += block.bits.count;
            case StoredInlineBlock():
              blocks.add(InlineOrderBlock(block.nodeIds));
              entries += block.nodeIds.length;
            case StoredMergedBlock():
              final mergedOrders = <Int32List>[];
              for (final stream in block.order.streams) {
                final order = await readOrder(stream.orderKey, stream.mediaRev);
                // A missing or length-mismatched order would map ranks to the
                // wrong nodes; refuse the whole generation instead.
                if (order == null || order.length != stream.orderLength) {
                  _log.w('shared index unusable for build=$buildId: merged '
                      'block order "${stream.orderKey}" missing or its length '
                      'changed');
                  return null;
                }
                mergedOrders.add(order);
              }
              blocks.add(
                  MergedOrderBlock(order: block.order, orders: mergedOrders));
              entries += block.order.length;
          }
        }
        final placeholderCount = accepted.length - entries;
        if (placeholderCount < 0) {
          _log.w('shared index unusable for build=$buildId: block entries '
              '$entries exceed the accepted space ${accepted.length}');
          return null;
        }
        base = BlockSequenceBaseOrder(
          blocks: blocks,
          accepted: accepted,
          placeholderCount: placeholderCount,
        );
      } else if (stored is MultiBaseOrder) {
        final merged = stored.order;
        final orders = <Int32List>[];
        for (final stream in merged.streams) {
          final order =
              await orderDao.read(stream.orderKey, mediaRev: stream.mediaRev);
          // Without its order the interleave is meaningless: treat the whole
          // index as absent rather than serve ranks against a wrong sequence.
          if (order == null) {
            _log.w('shared index unusable for build=$buildId: order '
                '"${stream.orderKey}" missing at mediaRev=${stream.mediaRev} '
                '(a revision mismatch orphans every scenario on that order)');
            return null;
          }
          // A rank is a position in this order, so the two lengths are the same
          // invariant the build validated. A mismatch means the blob does not
          // describe the sequence the store now holds.
          if (order.length != stream.orderLength) {
            _log.w('shared index unusable for build=$buildId: order '
                '"${stream.orderKey}" holds ${order.length} nodes, the blob '
                'was built against ${stream.orderLength}');
            return null;
          }
          orders.add(order);
        }
        // The merged segment covers every REAL entry; anything after it is the
        // placeholder tail the build appended (D5).
        final placeholderCount = accepted.length - merged.length;
        if (placeholderCount < 0) {
          _log.w('shared index unusable for build=$buildId: accepted space '
              '${accepted.length} is shorter than the merged order '
              '${merged.length}');
          return null;
        }
        base = MergedBaseOrder(
          order: merged,
          orders: orders,
          accepted: accepted,
          placeholderCount: placeholderCount,
        );
      } else {
        final slices = <SharedOrderSlice>[];
        for (final s in (stored as SingleBaseOrder).slices) {
          final order = await orderDao.read(s.orderKey, mediaRev: s.mediaRev);
          // Without its order the bitmap is meaningless: treat the whole index as
          // absent rather than serve positions against a wrong sequence.
          if (order == null) {
            _log.w('shared index unusable for build=$buildId: order '
                '"${s.orderKey}" missing at mediaRev=${s.mediaRev} '
                '(a revision mismatch orphans every scenario on that order)');
            return null;
          }
          slices.add(SharedOrderSlice(
              orderKey: s.orderKey, order: order, bits: s.bits));
        }
        base = SharedBaseOrder(slices: slices, accepted: accepted);
      }
      final absorbed = SharedIndexCodec.decodeBitmap(blobs.absorbed);
      // The element permutation must describe exactly the visible rows; a
      // mismatch means the blob is stale/corrupt, so ignore it (the identity
      // axis is still correct, just not VM-total-sorted).
      Int32List? elementOrder;
      final rawElementOrder = blobs.elementOrder;
      if (rawElementOrder != null) {
        try {
          final decoded = SharedIndexCodec.decodeElementOrder(rawElementOrder);
          final visible = blobs.baseCount - absorbed.count;
          final inRange = decoded.every((rank) =>
              rank >= 0 &&
              rank < blobs.baseCount &&
              !absorbed[rank]);
          if (decoded.length == visible && inRange) {
            elementOrder = decoded;
          } else {
            _log.w('shared index element order ignored for build=$buildId: '
                '${decoded.length} ordinals for $visible visible rows '
                '(in range: $inRange)');
          }
        } catch (e) {
          _log.w('shared index element order unreadable for build=$buildId: $e');
        }
      }
      final index = _SharedIndex(
        base: base,
        elementOrder: elementOrder,
        overlay: SharedRowOverlay(
          baseCount: blobs.baseCount,
          absorbed: absorbed,
          groupRows: SharedIndexCodec.decodeGroups(blobs.groupRows),
          placeholders: SharedIndexCodec.decodePlaceholders(blobs.placeholders),
          occurrence: SharedIndexCodec.decodeIntMap(blobs.occurrence),
          flags: SharedIndexCodec.decodeIntMap(blobs.flags),
        ),
      );
      // The decoded shape must agree with the stored base count, or the row
      // space and the rank space would disagree.
      if (index.base.count != blobs.baseCount) {
        _log.w('shared index unusable for build=$buildId: decoded base count '
            '${index.base.count} != stored ${blobs.baseCount}');
        return null;
      }
      _sharedIndexCache[buildId] = index;
      while (_sharedIndexCache.length > _sharedIndexCacheMax) {
        _sharedIndexCache.remove(_sharedIndexCache.keys.first);
      }
      return index;
    } catch (e) {
      _log.w('shared index unreadable (build=$buildId): $e');
      return null;
    }
  }

  /// The row source for [buildId]: the shared-order index when the switch is on
  /// and it is readable, otherwise NULL — the caller then falls back to the
  /// legacy walk.
  ///
  /// Picking it in ONE place keeps every index-backed read — page window,
  /// single-item seek, occurrence recovery, total count, tag view, tag counts,
  /// VM search — consistent about which representation serves it, and keeps the
  /// fallback in a single spot.
  ///
  /// Null is the ONLY fallback: with the v43 rows retired (not written any more)
  /// a scenario the representation cannot express has no persisted rows at all,
  /// so serving them would be a silent wrong page. Null therefore means
  /// "degrade to the walk".
  ///
  /// The tag read ABILITIES are declared separately on purpose: the tag view only
  /// needs [tagViewReads], the intersection count only [tagCountReads]. Coupling
  /// them (one "tagReads" flag requiring both callbacks) would push the VIEW back
  /// to the walk merely because the COUNT was left unwired — an unrelated
  /// regression.
  Future<_IndexRowSource?> _rowSource({
    required int buildId,
    bool tagViewReads = false,
    bool tagCountReads = false,
  }) async {
    if (!_useSharedIndexRead) {
      _log.w('shared index read is DISABLED (kUseSharedIndexRead=false): '
          'every scenario serves the legacy walk');
      return null;
    }
    final index = await _loadSharedIndex(buildId);
    final hasTagAbility =
        (!tagViewReads || _tagMemberNodeIds != null) &&
            (!tagCountReads || _tagMembersByTag != null);
    if (index == null || !hasTagAbility) return null;
    return _SharedRowSource(index, nodeRepo);
  }

  /// The direction that shapes the PERSISTED BASE order.
  ///
  /// Shuffling is a READ-TIME view: the base order is fixed at ASC so the
  /// permutation is stable and `desc` is its exact reverse (see
  /// [_resolvePageIndexed]). Only a real, non-shuffled sort direction changes
  /// the base order — so only that may invalidate the persisted index, and a
  /// shuffle refresh (new seed) or a direction flip must cost zero writes.
  static SortDirection baseDirectionOf(Scenario? scenario) =>
      scenario?.order == PlaybackOrder.shuffled
          ? SortDirection.asc
          : (scenario?.sortDirection ?? SortDirection.asc);

  /// Content signature of the DEFINITION [scenarioId]'s index is derived from:
  /// its base-order knobs (see [baseDirectionOf]) plus its sources, explicit
  /// items and exclude rules. Shuffle state is deliberately NOT part of it.
  ///
  /// The store compares this before serving a page, so an edit made anywhere
  /// (queue page, sources page, browse page, import) invalidates the persisted
  /// generation without every call site having to announce it. Rows are ordered
  /// semantically first, so a different DB row order is not a content change.
  ///
  /// Also returns the storages the definition references, so a caller that keys
  /// on per-storage media revisions can reuse the source/item rows this already
  /// read instead of querying them again on the read hot path.
  Future<({String signature, Set<String> storages})>
      definitionSignatureWithStorages(String scenarioId) async {
    final scenario = await repo.getScenario(scenarioId);
    final sources = [...await repo.getSources(scenarioId)]
      ..sort((a, b) => a.sortOrder != b.sortOrder
          ? a.sortOrder.compareTo(b.sortOrder)
          : a.id.compareTo(b.id));
    final items = [...await repo.getExplicitItems(scenarioId)]
      ..sort((a, b) => a.addOrder != b.addOrder
          ? a.addOrder.compareTo(b.addOrder)
          : a.id.compareTo(b.id));
    final excludes = [...await repo.getExcludeRules(scenarioId)]
      ..sort((a, b) => a.id.compareTo(b.id));

    var hash = 17;
    void mix(Object? value) {
      hash = 0x7fffffff & (hash * 31 + (value?.hashCode ?? 0));
    }

    // Bump this whenever the DERIVED index FORMAT changes (row encoding, group
    // numbering, overlay semantics): the persisted generation has to rebuild
    // even though no definition row and no media revision moved. v2 = chunk
    // numbers scoped to the directory (sameDirOnly) / to the rule (cross-dir),
    // replacing the single counter that ran across rules.
    mix('indexfmt:$indexFormatVersion');

    mix(scenario?.sortField.name);
    // Only the direction that shapes the PERSISTED BASE order belongs here.
    // Shuffling forces the base order to ASC and its direction is a read-time
    // view, so neither `order` nor the shuffle direction may invalidate the
    // index — a shuffle refresh has to reuse the stored generation. The custom
    // mode does change the persisted shape (a block sequence, decision 0011)
    // and its block order depends on each row's placement and append batch, so
    // all of those terms must invalidate a generation built before them.
    mix(scenario?.order == PlaybackOrder.custom ? 'custom' : 'ordered');
    mix(baseDirectionOf(scenario).name);
    mix(scenario?.duplicatePolicy.name);
    mix(scenario?.sourceInternalFirst);
    mix('sources');
    for (final s in sources) {
      mix(s.id);
      mix(s.storageId);
      mix(s.path);
      mix(s.recursive);
      mix(s.sourceKind.name);
      mix(s.tagId);
      mix(s.tagUuid);
      mix(s.sortOrder);
      mix(s.placement?.name);
      mix(s.createdAt?.millisecondsSinceEpoch);
      if (s.sourceKind == ScenarioSourceKind.tagMembers && s.tagId != null) {
        // Membership edits must invalidate a persisted generation even when
        // the source row itself did not change.
        mix('tagrev:${await _tagMembershipRevision(s.tagId!)}');
        // Members can also EXPIRE by retention with no membership write: the
        // coarse bucket rolls the generation so the queue re-resolves.
        mix('tagexp:${tagExpiryBucketOf(_clock())}');
      }
    }
    mix('items');
    for (final i in items) {
      mix(i.id);
      mix(i.storageId);
      mix(i.path);
      mix(i.addOrder);
      mix(i.placement?.name);
      mix(i.batchId);
      mix(i.createdAt?.millisecondsSinceEpoch);
    }
    mix('excludes');
    for (final e in excludes) {
      mix(e.id);
      mix(e.kind.name);
      mix(e.scope.name);
      mix(e.storageId);
      mix(e.path);
      mix(e.recursive);
      mix(e.lifetime.name);
    }
    // VM rules are persisted rows: hashing their JSON keeps the signature
    // comparable across restarts, unlike the in-memory VM revision counter.
    mix('vmrules');
    final vmRules = [...await _vmRulesFor(scenarioId)]
      ..sort((a, b) => a.id.compareTo(b.id));
    for (final r in vmRules) {
      mix(jsonEncode(r.toJson()));
    }
    final storages = <String>{
      for (final s in sources) s.storageId,
      for (final i in items) i.storageId,
    }..removeWhere((e) => e.isEmpty);
    // A tag source's row has an empty storageId; the queue index is built
    // against the MEMBER storages, so the caller's media-revision keying must
    // see them too.
    for (final s in sources) {
      if (s.sourceKind == ScenarioSourceKind.tagMembers && s.tagId != null) {
        storages.addAll(await _tagMemberStorages(s.tagId!));
      }
    }
    return (signature: hash.toRadixString(16), storages: storages);
  }

  /// [definitionSignatureWithStorages] digest only — for callers that do not
  /// also key on media revisions.
  Future<String> definitionSignature(String scenarioId) async =>
      (await definitionSignatureWithStorages(scenarioId)).signature;

  /// Builds (or refreshes) the persisted derived queue index for [scenarioId].
  ///
  /// Lazy trigger point (a): the playback store calls this before serving the
  /// first page of a scenario view. The build materializes the scenario's
  /// ACCEPTED effective stream once, derives rule-dimension groups, and writes
  /// a generation that is flipped atomically. Returns the build id, or 0 when
  /// nothing is published: the index is disabled, the stream is empty, or the
  /// representation cannot express the walk (the reads then use the legacy
  /// walk).
  ///
  /// Heavy work is data-dependent and must run off the hot path; callers gate
  /// it behind a progress mask.
  /// The shared index's GC replaces the v43 group sweeps: the meta row is the
  /// only thing a generation owes the index now, so dropping a stale meta row
  /// (see [evictOtherBuilds]) is what lets its blob go.
  Future<int> buildQueueIndex(String scenarioId) async {
    final dao = _queueIndexDao;
    if (dao == null) return 0;

    final scenario = await repo.getScenario(scenarioId);
    // The custom order IS representable since decision 0011: its queue is a
    // sequence of append blocks, so the persisted shape stores the blocks
    // instead of a single global interleave. A generation built for a different
    // order must not be served: the definition signature carries the custom
    // flag, so switching order rebuilds.
    final customOrder = scenario?.order == PlaybackOrder.custom;
    final sources = await repo.getSources(scenarioId);
    final items = await repo.getExplicitItems(scenarioId);
    final exclusions = await repo.getExcludeRules(scenarioId);

    final sortField = scenario?.sortField ?? ScenarioSortField.name;
    final sourceInternalFirst = scenario?.sourceInternalFirst ?? false;
    final dedup =
        (scenario?.duplicatePolicy ?? DuplicatePolicy.deduplicate) ==
            DuplicatePolicy.deduplicate;
    // The persisted index is SEED-INDEPENDENT: it stores the BASE order, and the
    // read side applies the Feistel permutation lazily. So only the base
    // direction shapes it — a shuffle refresh or a direction flip costs zero
    // writes (see [baseDirectionOf]).
    final segmentDirection = baseDirectionOf(scenario);

    final segments = await _buildSegments(
      scenarioId: scenarioId,
      sources: sources,
      items: items,
      sortField: sortField,
      segmentDirection: segmentDirection,
      sourceInternalFirst: sourceInternalFirst,
      order: scenario?.order ?? PlaybackOrder.sequential,
    );
    final exclusionSet = await _buildExclusionSet(exclusions);
    final total = _estimateTotal(segments);

    // ONE collection pass decides this generation's BASE order: every real item
    // (source + explicit) sorted by the global comparator, placeholders last.
    // A scenario with a single source skips the sort entirely — its provider
    // already enumerates the storage's shared order, which keeps the persisted
    // index byte-for-byte identical to the v44 one.
    final collection = await _collectBaseItems(
      segments: segments,
      sortField: sortField,
      direction: segmentDirection,
      grouped: sourceInternalFirst,
      groupByAppend: customOrder,
    );
    final singleSource =
        segments.length == 1 && segments.single is _SourceSegment;

    // Prepare the shared orders BEFORE the walk. Null when the tables are not
    // wired: the build then has no persisted representation at all and every
    // read falls back to the legacy walk.
    final scope = _sharedIndexDao != null && _mediaOrderDao != null
        ? await _prepareSharedScope(
            scenarioId: scenarioId,
            segments: segments,
            sortField: sortField,
            sortDirection: segmentDirection,
            sourceInternalFirst: sourceInternalFirst,
          )
        : null;

    // Materialize the ACCEPTED BASE stream in base order. The shuffle is
    // deliberately NOT applied here: the persisted representation is the base
    // order (seed-independent) and the read side permutes it lazily, which is
    // what makes a shuffle refresh free instead of a full rebuild.
    final occurrenceCounts = <String, int>{};
    EffectivePlaybackItem? accept(EffectivePlaybackItem raw) {
      if (exclusionSet.isExcluded(raw)) return null;
      final key = raw.occurrenceId.mediaKey;
      if (dedup && occurrenceCounts.containsKey(key)) return null;
      final occurrence = occurrenceCounts.update(key, (v) => v + 1,
          ifAbsent: () => 0);
      return raw.copyWith(
        occurrenceId: raw.occurrenceId.copyWith(occurrenceIndex: occurrence),
        duplicated: occurrence > 0,
      );
    }

    final stream = <EffectivePlaybackItem>[];
    final acceptedReal = List<bool>.filled(collection.real.length, false);
    final acceptedPlaceholders =
        List<bool>.filled(collection.placeholders.length, false);
    // Accepted stream rank of each real item (-1 when exclusion/dedup dropped
    // it). Only the custom (block) build needs it: the block sequence partitions
    // `collection.real`, and a dropped row must not shift a block boundary.
    final blocks = collection.blocks;
    final realRank =
        blocks == null ? null : List<int>.filled(collection.real.length, -1);
    for (var i = 0; i < collection.real.length; i++) {
      final accepted = accept(collection.real[i]);
      if (accepted == null) continue;
      acceptedReal[i] = true;
      if (realRank != null) realRank[i] = stream.length;
      stream.add(accepted);
    }
    // Placeholders are appended AFTER the sorted entries (D5), so an empty
    // source or a vanished explicit file never interleaves with real media.
    for (var i = 0; i < collection.placeholders.length; i++) {
      final accepted = accept(collection.placeholders[i]);
      if (accepted == null) continue;
      acceptedPlaceholders[i] = true;
      stream.add(accepted);
    }

    // The append block each stream rank belongs to (custom order only). The
    // element permutation may re-sort INSIDE a block but never move a row out
    // of it (decision 0013), or a head append would fall back into the middle.
    final blockOfRank = blocks == null
        ? null
        : _blockOfRankFor(blocks, realRank!, stream.length);

    final vmRules = await _vmRulesFor(scenarioId);
    // 虚拟剪播: the ACTIVE plan's kept ranges become the member's timeline (any
    // number of ranges — ADR 0037). Resolved ONCE per build (directory-cached)
    // and injected into the pure builder.
    final VmCutMergeInfo fakeCut = vmRules.isEmpty
        ? VmCutMergeInfo.empty
        : await vmCutMergeInfoForStream(
            stream,
            preferredPlanPaths: activeCutPlanPaths(),
          );
    final plan = ScenarioQueueBuilder.build(
      stream: stream,
      rules: vmRules,
      mediaNodeIdOf: (rank, item) => _nodeIdOf(item),
      cutRanges: fakeCut.rangesByKey,
    );

    // VM rows sort by the totals they DISPLAY, but only INSIDE the append block
    // they already belong to (decision 0013): a custom queue's head/middle/tail
    // shape is not a sort, so a global permutation would re-order the pinned
    // batches back into the middle.
    // The permutation only exists when the scenario actually merged something;
    // it is encoded beside the base order so the read side can page/number on
    // the element axis without a walk.
    final elementOrder = _elementOrderFor(
      stream: stream,
      plan: plan,
      sortField: sortField,
      direction: segmentDirection,
      grouped: sourceInternalFirst,
      blockOfRank: blockOfRank,
    );

    // The persisted shape, or a refusal reason. The gate still holds the same
    // contract as before: an index is written only when the base order it
    // encodes is EXACTLY the walk's, otherwise the reads use the legacy walk.
    ({_SharedIndexBlobs? blobs, String? reason}) encoded =
        (blobs: null, reason: null);
    if (scope != null) {
      encoded = _finishSharedIndex(
        scope: scope,
        singleSource: singleSource,
        singleStorageId: singleSource
            ? (segments.single as _SourceSegment).source.storageId
            : null,
        total: total,
        real: collection.real,
        placeholders: collection.placeholders,
        acceptedReal: acceptedReal,
        acceptedPlaceholders: acceptedPlaceholders,
        plan: plan,
        elementOrder: elementOrder == null
            ? null
            : SharedIndexCodec.encodeElementOrder(elementOrder),
        blocks: collection.blocks,
      );
    }

    // NO REPRESENTATION → publish NO generation.
    //
    // A generation is its blob AND the meta row every read resolves
    // (`currentBuildId`). Writing the meta row alone is what left the real
    // machine on `currentBuildId = <id>` with no blob: every page read then
    // logged "shared index absent" and walked, forever, until the next rebuild.
    // Dropping the stale generation instead makes the answer a plain "no index"
    // (build id 0), which the store caches without rebuilding on every page.
    if (encoded.blobs == null) {
      _logUnrepresentable(scenarioId, plan,
          refused: scope != null, reason: encoded.reason);
      await _dropGeneration(scenarioId);
      return 0;
    }
    final blobs = encoded.blobs!;

    // PUBLISH the generation in ONE transaction.
    //
    // The meta row is what every read resolves, so it must never become visible
    // before the blob it points at is committed: a page read in that window
    // found `currentBuildId` set and no blob, fell back to the legacy walk and
    // logged "shared index absent" while the build was still in flight (and a
    // crash in between left that state behind for good). Blob first, then the
    // meta row, then the eviction of the previous generations — all or nothing.
    //
    // The v43 row tables are no longer written: the shared index is the ONLY
    // persisted representation. The meta row stays (the shared index's GC and
    // every read path's `currentBuildId` need it).
    //
    // The build id is allocated inside the same transaction: it is globally
    // unique and is the key the reads resolve, so two scenarios building at once
    // must not read the same MAX(build_id).
    late int buildId;
    try {
      await dao.transaction(() async {
        buildId = await dao.nextBuildId();
        await _writeSharedIndex(buildId, blobs);
        await dao.writeBuildMeta(
          scenarioId: scenarioId,
          buildId: buildId,
          baseCount: plan.totalRanks,
          entryCount: plan.entries.length,
        );
        await dao.evictOtherBuilds(scenarioId, buildId);
      });
    } catch (e) {
      // Nothing was published (the transaction rolled back): the previous
      // generation still describes the PREVIOUS definition, so it must go with
      // its stored signature or a cold start would reuse it. The reads then walk.
      _log.w('shared index write failed (scenario=$scenarioId): $e');
      await _dropGeneration(scenarioId);
      return 0;
    }
    // Drop every shared generation no live build owns — the meta eviction above
    // is exactly what makes the previous generation stale. Safe against an
    // in-flight build elsewhere: a blob and its meta row commit together, so no
    // live generation is ever seen without one.
    await _sharedIndexDao?.gcStaleGenerations();
    return buildId;
  }

  /// Drops [scenarioId]'s generation and its stored signature.
  ///
  /// Used when a build could not publish one: the old generation belongs to the
  /// old definition, and leaving its signature behind would let the cold-start
  /// fast path reuse it.
  Future<void> _dropGeneration(String scenarioId) async {
    try {
      await _queueIndexDao?.clearScenario(scenarioId);
      await _sharedIndexDao?.gcStaleGenerations();
    } catch (e) {
      _log.w('queue index drop failed (scenario=$scenarioId): $e');
    }
  }

  /// Prepares the shared ORDERS for one build, or null when they cannot be
  /// built (the build then persists no representation and the reads use the
  /// legacy walk).
  ///
  /// Never throws into the build: a shared-order failure only costs the
  /// optimization, never the generation itself.
  Future<_SharedOrderScope?> _prepareSharedScope({
    required String scenarioId,
    required List<_Segment> segments,
    required ScenarioSortField sortField,
    required SortDirection sortDirection,
    required bool sourceInternalFirst,
  }) async {
    final orderDao = _mediaOrderDao;
    if (orderDao == null) return null;
    try {
      return await _SharedOrderScope.prepare(
        segments: segments,
        nodeRepo: nodeRepo,
        mediaTypes:
            _scopedMediaTypes() ?? const [MediaType.video, MediaType.audio],
        sortField: sortField,
        sortDirection: sortDirection,
        sourceInternalFirst: sourceInternalFirst,
        orderDao: orderDao,
        revisionOf: _mediaRevisionOf,
      );
    } catch (e) {
      // ALWAYS logged, carrying the scenario id: this failure class is usually
      // per-STORAGE (an id that does not fit int32, a shared order that cannot be
      // written, a decode bug), so it can take out EVERY scenario on that storage
      // at once. Gating it on the scenario's size the way the shape signal does
      // would silence exactly that outage — and on a 100+ scenario library an
      // anonymous line is not actionable.
      _log.w('shared index unavailable for scenario $scenarioId: $e');
      return null;
    }
  }

  /// Collects the scenario's VIRTUAL base items in their final BASE order.
  ///
  /// Real items (a source element or an explicit file that still resolves) are
  /// sorted by the global comparator; placeholders (an empty/missing source, or
  /// an explicit file whose node is gone) are collected separately and appended
  /// after them. A single-source scenario is NOT sorted: its provider already
  /// enumerates the storage's shared order, so sorting would only risk changing
  /// the persisted bytes.
  Future<_BaseCollection> _collectBaseItems({
    required List<_Segment> segments,
    required ScenarioSortField sortField,
    required SortDirection direction,
    required bool grouped,
    bool groupByAppend = false,
  }) async {
    // The custom order is head block + ordinary middle + tail block. The pinned
    // blocks stack by APPEND RECENCY (newest first at the head, newest last at
    // the tail, decision 0009) and each block keeps the base comparator inside;
    // the middle stays one globally sorted block (decision 0002). Outside the
    // custom order every segment reports a null placement, so all three buckets
    // collapse into `middle`.
    final head = <(_Segment, EffectivePlaybackItem)>[];
    final middle = <(_Segment, EffectivePlaybackItem)>[];
    final tail = <(_Segment, EffectivePlaybackItem)>[];
    final placeholders = <EffectivePlaybackItem>[];
    for (final segment in segments) {
      final bucket = switch (segment.scenarioPlacement) {
        ScenarioPlacement.head => head,
        ScenarioPlacement.tail => tail,
        null => middle,
      };
      for (var local = 0; local < segment.count; local++) {
        final item = await segment.resolve(local);
        if (item == null) continue;
        // `available: false` (or a synthetic id) is the placeholder shape used
        // by both an empty source and a vanished explicit file.
        if (!item.available || _nodeIdOf(item) < 0) {
          placeholders.add(item);
        } else {
          bucket.add((segment, item));
        }
      }
    }

    final comparator = ScenarioOrderComparator(
      field: sortField,
      direction: direction,
      grouped: grouped,
    );

    /// Orders one pinned block as a sequence of APPEND BLOCKS (decision 0009):
    /// the head takes the newest block first, the tail the newest last, and the
    /// rows inside one block keep the base comparator. [newestFirst] is null for
    /// the middle block, which stays one globally sorted block (decision 0002).
    final blocks = <_BaseBlock>[];
    void appendBlock(
      List<(_Segment, EffectivePlaybackItem)> block,
      List<EffectivePlaybackItem> out, {
      bool? newestFirst,
    }) {
      if (block.isEmpty) return;
      if (newestFirst == null) {
        final onlySegment = block.first.$1;
        final singleSource = onlySegment is _SourceSegment &&
            block.every((e) => identical(e.$1, onlySegment));
        if (!singleSource && block.length > 1) {
          block.sort((a, b) => comparator.compare(a.$2.media, b.$2.media));
        }
        final rows = [for (final e in block) e.$2];
        out.addAll(rows);
        if (groupByAppend) {
          blocks.add(_BaseBlock(singleSource ? onlySegment : null, rows));
        }
        return;
      }
      // One entry per append action, in first-seen order (the stable tie-break
      // for two appends inside the same clock second).
      final groups = <_Segment, List<EffectivePlaybackItem>>{};
      for (final entry in block) {
        (groups[entry.$1] ??= <EffectivePlaybackItem>[]).add(entry.$2);
      }
      final segments = groups.keys.toList(growable: false);
      final firstSeen = {
        for (var i = 0; i < segments.length; i++) segments[i]: i,
      };
      segments.sort((a, b) {
        final byRecency = _compareAppendAt(a.appendAt, b.appendAt);
        final ordered = newestFirst ? -byRecency : byRecency;
        return ordered != 0 ? ordered : firstSeen[a]!.compareTo(firstSeen[b]!);
      });
      for (final segment in segments) {
        final rows = groups[segment]!;
        // A source block already enumerates the storage's own order.
        if (segment is! _SourceSegment && rows.length > 1) {
          rows.sort((a, b) => comparator.compare(a.media, b.media));
        }
        out.addAll(rows);
        if (groupByAppend) blocks.add(_BaseBlock(segment, rows));
      }
    }

    final real = <EffectivePlaybackItem>[];
    appendBlock(head, real, newestFirst: true);
    appendBlock(middle, real);
    appendBlock(tail, real, newestFirst: false);
    return _BaseCollection(
      real: real,
      placeholders: placeholders,
      blocks: groupByAppend ? blocks : null,
    );
  }

  /// Encodes the persisted representation of the base order built by this walk.
  ///
  /// Three shapes, selected by the scenario's structure:
  ///
  ///  - `SingleBaseOrder` (kind 0) for the one-source case: one storage's shared
  ///    order plus a membership bitmap. Byte-identical to the pre-change index.
  ///  - `MultiBaseOrder` (kind 1) otherwise: the global interleave of the
  ///    storages' shared orders, as `(stream, rank)` varints.
  ///  - `BlocksBaseOrder` (kind 2) for the custom order: the append blocks in
  ///    queue order (decision 0011).
  ///
  /// Returns a null blob plus a reason when an invariant does not hold; the
  /// caller then logs the refusal and persists nothing.
  ({_SharedIndexBlobs? blobs, String? reason}) _finishSharedIndex({
    required _SharedOrderScope scope,
    required bool singleSource,
    required String? singleStorageId,
    required int total,
    required List<EffectivePlaybackItem> real,
    required List<EffectivePlaybackItem> placeholders,
    required List<bool> acceptedReal,
    required List<bool> acceptedPlaceholders,
    required ScenarioQueuePlan plan,
    required Uint8List? elementOrder,
    List<_BaseBlock>? blocks,
  }) {
    final overlay = SharedRowOverlay.fromPlan(
      baseCount: plan.totalRanks,
      entries: plan.entries,
      groupsById: {for (final g in plan.groups) g.groupId: g},
    );

    if (blocks != null) {
      return _finishBlockIndex(
        scope: scope,
        blocks: blocks,
        overlay: overlay,
        total: total,
        real: real,
        placeholders: placeholders,
        acceptedReal: acceptedReal,
        acceptedPlaceholders: acceptedPlaceholders,
        plan: plan,
        elementOrder: elementOrder,
      );
    }

    if (singleSource) {
      final storageId = singleStorageId;
      final order = storageId == null ? null : scope.orderOf[storageId];
      if (storageId == null || order == null) {
        return (blobs: null, reason: 'no shared order for $storageId');
      }
      final bitsBuilder = BitVectorBuilder(order.length);
      var lastPosition = -1;
      for (final item in real) {
        final position = scope.positionOfNode(storageId, _nodeIdOf(item));
        if (position == null) {
          return (
            blobs: null,
            reason: 'node ${_nodeIdOf(item)} is absent from the shared order '
                'of $storageId',
          );
        }
        // The slice enumerates positions ASCENDING, so a provider whose element
        // order differs from the shared order restricted would silently REORDER
        // the base order. Keep the v44 order invariant.
        if (position <= lastPosition) {
          return (
            blobs: null,
            reason: 'provider order != shared order at position $position '
                '(last $lastPosition)',
          );
        }
        lastPosition = position;
        bitsBuilder.set(position);
      }
      final bits = bitsBuilder.build();
      if (bits.count != total) {
        return (
          blobs: null,
          reason: 'slice count ${bits.count} != virtual space $total',
        );
      }
      final accepted = _acceptedBitmap(
        real: real.length,
        placeholders: placeholders.length,
        acceptedReal: acceptedReal,
        acceptedPlaceholders: acceptedPlaceholders,
      );
      // The accepted set must be exactly the walk's, or the reader would serve a
      // different queue than the one the build walked.
      if (accepted.length != total || accepted.count != plan.totalRanks) {
        return (
          blobs: null,
          reason: 'accepted set mismatch (virtualSize ${accepted.length} vs '
              '$total, count ${accepted.count} vs ${plan.totalRanks})',
        );
      }
      return (
        blobs: _SharedIndexBlobs(
          baseCount: plan.totalRanks,
          slices: SharedIndexCodec.encodeSlices(SingleBaseOrder([
            (
              orderKey: scope.orderKeyOf[storageId]!,
              mediaRev: scope.mediaRevOf[storageId]!,
              bits: bits,
            ),
          ])),
          accepted: SharedIndexCodec.encodeBitmap(accepted),
          absorbed: SharedIndexCodec.encodeBitmap(overlay.absorbed),
          groupRows: SharedIndexCodec.encodeGroups(overlay.groupRows),
          placeholders:
              SharedIndexCodec.encodePlaceholders(overlay.placeholders),
          occurrence: SharedIndexCodec.encodeIntMap(overlay.occurrence),
          flags: SharedIndexCodec.encodeIntMap(overlay.flags),
          elementOrder: elementOrder,
        ),
        reason: null,
      );
    }

    // Merged shape: one stream per contributing storage, in a stable order.
    final merged = _mergedOrderFor(real, scope);
    if (merged.order == null) {
      return (blobs: null, reason: merged.reason);
    }
    final accepted = _acceptedBitmap(
      real: real.length,
      placeholders: placeholders.length,
      acceptedReal: acceptedReal,
      acceptedPlaceholders: acceptedPlaceholders,
    );
    if (accepted.count != plan.totalRanks) {
      return (
        blobs: null,
        reason: 'accepted count ${accepted.count} != plan ${plan.totalRanks}',
      );
    }
    return (
      blobs: _SharedIndexBlobs(
        baseCount: plan.totalRanks,
        slices: SharedIndexCodec.encodeSlices(MultiBaseOrder(merged.order!)),
        accepted: SharedIndexCodec.encodeBitmap(accepted),
        absorbed: SharedIndexCodec.encodeBitmap(overlay.absorbed),
        groupRows: SharedIndexCodec.encodeGroups(overlay.groupRows),
        placeholders: SharedIndexCodec.encodePlaceholders(overlay.placeholders),
        occurrence: SharedIndexCodec.encodeIntMap(overlay.occurrence),
        flags: SharedIndexCodec.encodeIntMap(overlay.flags),
        elementOrder: elementOrder,
      ),
      reason: null,
    );
  }

  /// A global interleave of [items] over the scope's shared orders, or a reason
  /// it cannot be expressed (a node absent from its order, or a rank that does
  /// not increase — the comparator and the shared ORDER BY disagree).
  ({MergedOrder? order, String? reason}) _mergedOrderFor(
    List<EffectivePlaybackItem> items,
    _SharedOrderScope scope,
  ) {
    final storages = scope.streamStorages;
    if (storages.isEmpty) {
      return (order: null, reason: 'no storage contributes to the base order');
    }
    final counts = List<int>.filled(storages.length, 0);
    final entries = <({int stream, int rank})>[];
    for (final item in items) {
      final storageId = item.media.storageId;
      final stream = scope.streamIndexOf(storageId);
      final position = scope.positionOfNode(storageId, _nodeIdOf(item));
      if (stream == null || position == null) {
        return (
          order: null,
          reason: 'node ${_nodeIdOf(item)} of storage $storageId is absent '
              'from the shared order',
        );
      }
      counts[stream]++;
      entries.add((stream: stream, rank: position));
    }
    try {
      final order = MergedOrder.decode(MergedOrder.encodeEntries(
        streams: [
          for (var i = 0; i < storages.length; i++)
            MergedOrderStream(
              orderKey: scope.orderKeyOf[storages[i]]!,
              mediaRev: scope.mediaRevOf[storages[i]]!,
              count: counts[i],
              orderLength: scope.orderOf[storages[i]]!.length,
            ),
        ],
        entries: entries,
      ));
      if (order == null) {
        return (order: null, reason: 'merged base order did not decode');
      }
      return (order: order, reason: null);
    } catch (e) {
      return (order: null, reason: 'merged base order is not a valid merge: $e');
    }
  }

  /// The custom order as a sequence of append blocks (decision 0011).
  ///
  /// Each block is stored in the cheapest shape that keeps its EXACT row order:
  /// a source block as a membership bitmap over that storage's shared order (the
  /// provider enumerates it, so its positions ascend), an explicit batch inline,
  /// and the ordinary middle as a merged interleave. Concatenating them is the
  /// virtual space the `accepted` bitmap indexes.
  ({_SharedIndexBlobs? blobs, String? reason}) _finishBlockIndex({
    required _SharedOrderScope scope,
    required List<_BaseBlock> blocks,
    required SharedRowOverlay overlay,
    required int total,
    required List<EffectivePlaybackItem> real,
    required List<EffectivePlaybackItem> placeholders,
    required List<bool> acceptedReal,
    required List<bool> acceptedPlaceholders,
    required ScenarioQueuePlan plan,
    required Uint8List? elementOrder,
  }) {
    final stored = <StoredBlock>[];
    var blockEntries = 0;
    for (final block in blocks) {
      if (block.items.isEmpty) continue;
      blockEntries += block.items.length;
      final segment = block.segment;
      if (segment is _SourceSegment) {
        final storageId = segment.source.storageId;
        final order = scope.orderOf[storageId];
        final orderKey = scope.orderKeyOf[storageId];
        final mediaRev = scope.mediaRevOf[storageId];
        if (order == null || orderKey == null || mediaRev == null) {
          return (blobs: null, reason: 'no shared order for $storageId');
        }
        final builder = BitVectorBuilder(order.length);
        var lastPosition = -1;
        for (final item in block.items) {
          final position = scope.positionOfNode(storageId, _nodeIdOf(item));
          if (position == null) {
            return (
              blobs: null,
              reason: 'block node ${_nodeIdOf(item)} is absent from the shared '
                  'order of $storageId',
            );
          }
          // The block enumerates the storage's own order; a decreasing position
          // would silently reorder the rows the walk produced.
          if (position <= lastPosition) {
            return (
              blobs: null,
              reason: 'block order != shared order at position $position '
                  '(last $lastPosition)',
            );
          }
          lastPosition = position;
          builder.set(position);
        }
        stored.add(StoredSliceBlock(
          orderKey: orderKey,
          mediaRev: mediaRev,
          bits: builder.build(),
        ));
      } else if (segment is _ExplicitSegment) {
        stored.add(StoredInlineBlock(
          Int32List.fromList([
            for (final item in block.items) _nodeIdOf(item),
          ]),
        ));
      } else {
        final merged = _mergedOrderFor(block.items, scope);
        if (merged.order == null) {
          return (blobs: null, reason: merged.reason);
        }
        stored.add(StoredMergedBlock(merged.order!));
      }
    }
    if (blockEntries != real.length) {
      return (
        blobs: null,
        reason: 'block entries $blockEntries != real rows ${real.length}',
      );
    }
    final accepted = _acceptedBitmap(
      real: real.length,
      placeholders: placeholders.length,
      acceptedReal: acceptedReal,
      acceptedPlaceholders: acceptedPlaceholders,
    );
    if (accepted.length != total || accepted.count != plan.totalRanks) {
      return (
        blobs: null,
        reason: 'accepted set mismatch (virtualSize ${accepted.length} vs '
            '$total, count ${accepted.count} vs ${plan.totalRanks})',
      );
    }
    return (
      blobs: _SharedIndexBlobs(
        baseCount: plan.totalRanks,
        slices: SharedIndexCodec.encodeSlices(BlocksBaseOrder(stored)),
        accepted: SharedIndexCodec.encodeBitmap(accepted),
        absorbed: SharedIndexCodec.encodeBitmap(overlay.absorbed),
        groupRows: SharedIndexCodec.encodeGroups(overlay.groupRows),
        placeholders: SharedIndexCodec.encodePlaceholders(overlay.placeholders),
        occurrence: SharedIndexCodec.encodeIntMap(overlay.occurrence),
        flags: SharedIndexCodec.encodeIntMap(overlay.flags),
        elementOrder: elementOrder,
      ),
      reason: null,
    );
  }

  /// Membership over the base virtual space: the sorted real entries followed
  /// by the placeholder tail.
  static BitVector _acceptedBitmap({
    required int real,
    required int placeholders,
    required List<bool> acceptedReal,
    required List<bool> acceptedPlaceholders,
  }) {
    final builder = BitVectorBuilder(real + placeholders);
    for (var i = 0; i < acceptedReal.length; i++) {
      if (acceptedReal[i]) builder.set(i);
    }
    for (var i = 0; i < acceptedPlaceholders.length; i++) {
      if (acceptedPlaceholders[i]) builder.set(real + i);
    }
    return builder.build();
  }

  /// Maps every ACCEPTED stream rank to its append-block index (decision 0013).
  ///
  /// [blocks] partitions the real items of the walk; `realRank[i]` is the stream
  /// rank real item `i` landed on, or -1 when exclusion/dedup dropped it. Ranks
  /// after the last block are placeholders and get `blocks.length`, a bucket of
  /// their own, so the element permutation can never lift one above real media.
  ///
  /// Returns null for a non-custom build (no block sequence), which keeps the
  /// historical whole-queue totals order — a no-op on an already sorted view.
  static List<int>? _blockOfRankFor(
    List<_BaseBlock>? blocks,
    List<int> realRank,
    int streamLength,
  ) {
    if (blocks == null) return null;
    final out = List<int>.filled(streamLength, blocks.length);
    var real = 0;
    for (var b = 0; b < blocks.length; b++) {
      final count = blocks[b].items.length;
      for (var k = 0; k < count && real < realRank.length; k++, real++) {
        final rank = realRank[real];
        if (rank >= 0) out[rank] = b;
      }
    }
    return out;
  }

  /// Element-axis permutation for a VM view: the queue's base rows (a file or a
  /// whole merged group) sorted by the key the row DISPLAYS, so a group sits
  /// where its totals belong instead of at its first member's rank.
  ///
  /// Only the element axis moves: the base order (and therefore every rank in
  /// the persisted blob) stays the file order, which is what keeps the index
  /// rebuildable and the member ranks valid.
  ///
  /// [blockOfRank] (custom order only) pins the permutation to the append blocks:
  /// a row may sort by its totals INSIDE its block, never across one, so the
  /// head/tail batches keep their place (decision 0013). Null keeps the
  /// historical whole-queue order, which is a no-op on a globally sorted view.
  ///
  /// Returns null unless at least one group exists — a scenario without VM
  /// rules never pays for a permutation.
  static Int32List? _elementOrderFor({
    required List<EffectivePlaybackItem> stream,
    required ScenarioQueuePlan plan,
    required ScenarioSortField sortField,
    required SortDirection direction,
    required bool grouped,
    List<int>? blockOfRank,
  }) {
    if (plan.groups.isEmpty) return null;
    final groupById = {for (final g in plan.groups) g.groupId: g};
    // Group members are files of THIS stream, so their nodes are already in
    // memory — no extra query, and no second source of truth for the totals.
    final rankByNodeId = <int, int>{};
    for (var rank = 0; rank < stream.length; rank++) {
      rankByNodeId[_nodeIdOf(stream[rank])] = rank;
    }

    final elements = <({int rank, MediaNode key})>[];
    for (final entry in plan.entries) {
      final anchor = stream[entry.anchorRank].media;
      if (!entry.isGroup) {
        elements.add((rank: entry.anchorRank, key: anchor));
        continue;
      }
      final group = groupById[entry.groupId];
      if (group == null) {
        elements.add((rank: entry.anchorRank, key: anchor));
        continue;
      }
      DateTime? lastModified = anchor.modifiedAt;
      for (final member in group.members) {
        final memberRank = rankByNodeId[member.mediaNodeId];
        if (memberRank == null) continue;
        final time = stream[memberRank].media.modifiedAt;
        if (time != null &&
            (lastModified == null || time.isAfter(lastModified))) {
          lastModified = time;
        }
      }
      // A synthetic node carrying the group's DISPLAYED facts. Name / path /
      // parent come from the anchor member (D6), so the grouped block and the
      // tie tail stay meaningful while size/duration are the group's totals.
      elements.add((
        rank: entry.anchorRank,
        key: MediaNode.file(
          id: '-1',
          storageId: anchor.storageId,
          path: anchor.path,
          parentPath: anchor.parentPath,
          name: anchor.name,
          normalizedName: anchor.normalizedName,
          mediaType: MediaType.video,
          sizeInBytes: group.totalSizeBytes,
          durationMs: group.totalDurationMs,
          modifiedAt: lastModified,
        ),
      ));
    }

    final comparator = ScenarioOrderComparator(
      field: sortField,
      direction: direction,
      grouped: grouped,
    );
    elements.sort((a, b) {
      if (blockOfRank != null) {
        final ba = a.rank < blockOfRank.length
            ? blockOfRank[a.rank]
            : blockOfRank.length;
        final bb = b.rank < blockOfRank.length
            ? blockOfRank[b.rank]
            : blockOfRank.length;
        // Blocks are ABSOLUTE: the head/middle/tail shape is the user's order,
        // and no totals comparison may move a row across that boundary.
        if (ba != bb) return ba.compareTo(bb);
      }
      final byKey = comparator.compare(a.key, b.key);
      // Base rank closes the order: two rows keyed identically must still land
      // deterministically (and the permutation must stay a permutation).
      return byKey != 0 ? byKey : a.rank.compareTo(b.rank);
    });
    return Int32List.fromList([for (final e in elements) e.rank]);
  }

  /// Logs a REFUSED shared-index build (the scenario falls back to the legacy
  /// walk: the page window is the raw slot space and occurrence numbering is
  /// page-local).
  ///
  /// The only representability gaps left are genuine invariant breaks — a node
  /// that is not in its storage's shared order (a media-type/storage mismatch)
  /// or a provider whose element order disagrees with the shared order. Those
  /// always carry a [reason] and always log, however small the scenario is: an
  /// invariant break is a bug, not a shape limit.
  ///
  /// A refusal WITHOUT a reason is only possible for the degenerate "no shared
  /// order at all" case; a tiny, flat scenario is then allowed to stay quiet
  /// (the auto-created 1-item `entryWorkspace` would otherwise flood the log).
  void _logUnrepresentable(
    String scenarioId,
    ScenarioQueuePlan plan, {
    required bool refused,
    String? reason,
  }) {
    // `refused` = the gate turned this build down (a scenario-shape problem).
    // Otherwise the shared tables were unavailable (a wiring problem), which says
    // nothing about representability.
    if (!refused) return;
    final duplicates = plan.entries.where((e) => e.occurrenceIndex > 0).length;
    // A gate REFUSAL that carries a reason means an internal invariant broke
    // (order mismatch, count mismatch) — never a benign "shape not expressible".
    // That is always worth a line regardless of size: it is a bug, not a limit.
    if (reason == null &&
        plan.totalRanks <= 50 &&
        plan.groups.isEmpty &&
        duplicates == 0) {
      return;
    }
    _log.w(
      'scenario unrepresentable by the shared index, falling back to the '
      'legacy walk: scenario=$scenarioId base=${plan.totalRanks} '
      'rows=${plan.entries.length} groups=${plan.groups.length} '
      'duplicates=$duplicates${reason == null ? '' : ' reason=$reason'}',
    );
  }

  /// Persists the shared index for [buildId].
  ///
  /// Runs INSIDE the publish transaction (see [buildQueueIndex]) and therefore
  /// throws on failure: a generation's meta row and its blob must become visible
  /// together, so the caller rolls the whole publication back rather than leave
  /// a `currentBuildId` without a blob.
  Future<void> _writeSharedIndex(int buildId, _SharedIndexBlobs blobs) async {
    final shared = _sharedIndexDao;
    if (shared == null) return;
    await shared.write(
      buildId,
      baseCount: blobs.baseCount,
      slices: blobs.slices,
      accepted: blobs.accepted,
      absorbed: blobs.absorbed,
      groupRows: blobs.groupRows,
      placeholders: blobs.placeholders,
      occurrence: blobs.occurrence,
      flags: blobs.flags,
      elementOrder: blobs.elementOrder,
    );
  }

  /// The scoped media revision the shared orders are stamped with. One source
  /// only (the store's `media_rev:scope:<id>`): a reader that keyed on a
  /// different revision would serve a stale order against fresh bitmaps.
  Future<int> _mediaRevisionOf(String storageId) async {
    final provider = _mediaRevisionProvider;
    if (provider == null) return 0;
    try {
      return await provider(storageId);
    } catch (_) {
      return 0;
    }
  }

  static int _nodeIdOf(EffectivePlaybackItem item) {
    final id = item.media.maybeMap(file: (f) => f.id, orElse: () => '');
    return int.tryParse(id) ?? -1;
  }

  /// Re-derives the contributing source for an index-backed row.
  ///
  /// The derived index stores only the media node id, so a read-back row would
  /// carry no [OriginReference] and the queue's "Skip from source" action would
  /// silently disappear. The sources are re-read once per page and matched with
  /// the same containment rule the legacy segments used; the first containing
  /// source in source order mirrors the legacy segment order.
  ///
  /// A tag source's parent row carries neither storage nor path, so a
  /// path match can never find it: [tagMemberIdsByTag] (the tag's active
  /// member node ids, read once per page) is its containment rule.
  static List<OriginReference> _originsForRow(
    List<ScenarioSource> sources,
    String storageId,
    List<String> segments, {
    int nodeId = -1,
    Map<int, Set<int>> tagMemberIdsByTag = const {},
  }) {
    for (final s in sources) {
      if (s.sourceKind == ScenarioSourceKind.tagMembers) {
        final tagId = s.tagId;
        if (tagId != null &&
            (tagMemberIdsByTag[tagId]?.contains(nodeId) ?? false)) {
          return [OriginReference(sourceId: s.id, sourceKind: s.sourceKind)];
        }
        continue;
      }
      if (s.storageId != storageId) continue;
      if (_ExclusionSet._isUnder(segments, pathConv(s.path), s.recursive)) {
        return [OriginReference(sourceId: s.id, sourceKind: s.sourceKind)];
      }
    }
    return const [];
  }

  /// Active member node ids of every tag source in [sources], by tag id.
  ///
  /// Empty when the resolver was built without the tag membership reader
  /// (store-free tests that only exercise path sources).
  Future<Map<int, Set<int>>> _tagMemberIdsByTag(
      List<ScenarioSource> sources) async {
    final provider = _tagMemberNodeIds;
    if (provider == null) return const {};
    final out = <int, Set<int>>{};
    for (final s in sources) {
      final tagId = s.tagId;
      if (s.sourceKind != ScenarioSourceKind.tagMembers || tagId == null) {
        continue;
      }
      try {
        out[tagId] = (await provider(tagId, null)).toSet();
      } catch (_) {}
    }
    return out;
  }

  /// Resolves a paginated effective queue for [scenarioId].
  ///
  /// All sort/order/dedup knobs are read from the persisted scenario
  /// definition + state by default. The optional overrides let callers apply a
  /// TEMPORARY, non-persisted view (e.g. the read-only Preview page): when a
  /// non-null value is passed it wins over the persisted one, and nothing is
  /// written back. Local shuffle requires BOTH [order] == shuffled AND a
  /// [shuffleSeed]; otherwise the persisted order/seed is used.
  ///
  /// [playbackVersion] / [mediaRevision] only ever SELECT the cached resolved
  /// stream (see [_cacheKey]); they never change the result itself.
  Future<ScenarioResolvePage> resolvePage({
    required String scenarioId,
    required int page,
    required int pageSize,
    ScenarioSortField? sortField,
    SortDirection? sortDirection,
    bool? sourceInternalFirst,
    PlaybackOrder? order,
    int? shuffleSeed,
    DuplicatePolicy? duplicatePolicy,
    int playbackVersion = 0,
    int mediaRevision = 0,
  }) async {
    assert(page >= 0 && pageSize > 0, 'page must be >= 0 and pageSize > 0');

    final scenario = await repo.getScenario(scenarioId);
    final sources = await repo.getSources(scenarioId);
    final items = await repo.getExplicitItems(scenarioId);
    final exclusions = await repo.getExcludeRules(scenarioId);
    final state = await repo.getState(scenarioId);

    final effectiveSortField =
        sortField ?? scenario?.sortField ?? ScenarioSortField.name;
    final effectiveSortDirection =
        sortDirection ?? scenario?.sortDirection ?? SortDirection.asc;
    final effectiveSourceInternalFirst =
        sourceInternalFirst ?? scenario?.sourceInternalFirst ?? false;
    final effectiveOrder = order ?? scenario?.order ?? PlaybackOrder.sequential;
    final effectiveDedup =
        (duplicatePolicy ?? scenario?.duplicatePolicy) ==
            DuplicatePolicy.deduplicate;

    // When shuffled, the underlying segment base order is FIXED (asc) and the
    // chosen direction only reverses the shuffled walk (desc = exact reverse of
    // asc). Otherwise the direction applies to the segments as usual.
    final seed = shuffleSeed ?? state?.shuffleSeed;
    final shuffled = effectiveOrder == PlaybackOrder.shuffled && seed != null;
    final segmentDirection =
        shuffled ? SortDirection.asc : effectiveSortDirection;

    final startIndex = page * pageSize;

    // Virtual Merge merge layer (orthogonal, scenario-first). The scenario's
    // OWN effective stream is materialized once and the enabled rules' merge
    // groups are derived FROM that stream ("根据源实时计算") — no library-wide
    // snapshot exists anywhere. Rules activate/change → notifyRulesChanged →
    // playbackVersion bump re-resolves the open lists immediately.
    final vmRules = await _vmRulesFor(scenarioId);

    // A temporary override view is never cached (it must not evict the
    // persisted view's entry); the persisted-config key carries every
    // order-affecting knob plus playbackVersion / shuffleVersion / VM
    // revision, so any of them changing naturally misses.
    //
    // Only a MERGED view is cached: its signature already governs everything
    // that can change the list, while an unmerged view's sources/excludes are
    // invalidated elsewhere — caching it here would freeze edits behind a key
    // that never moves.
    final String? cacheKey =
        vmRules.isNotEmpty && !_hasOverrides(
      sortField: sortField,
      sortDirection: sortDirection,
      sourceInternalFirst: sourceInternalFirst,
      order: order,
      shuffleSeed: shuffleSeed,
      duplicatePolicy: duplicatePolicy,
    )
            ? _cacheKey(
                scenarioId,
                sortField: effectiveSortField,
                sortDirection: effectiveSortDirection,
                sourceInternalFirst: effectiveSourceInternalFirst,
                order: effectiveOrder,
                shuffleSeed: seed,
                dedup: effectiveDedup,
                playbackVersion: playbackVersion,
                mediaRevision: mediaRevision,
                shuffleVersion: state?.shuffleVersion ?? 0,
              )
            : null;

    final cached = _streamCache;
    if (cacheKey != null &&
        cached != null &&
        cached.scenarioId == scenarioId &&
        cached.signature == cacheKey) {
      _vmRepresentativeOccurrence = cached.representative;
      return _pageOf(cached.merged, startIndex, pageSize, page);
    }

    final segments = await _buildSegments(
      scenarioId: scenarioId,
      sources: sources,
      items: items,
      sortField: effectiveSortField,
      segmentDirection: segmentDirection,
      sourceInternalFirst: effectiveSourceInternalFirst,
      order: effectiveOrder,
    );
    final total = _estimateTotal(segments);
    await _prepareSegments(segments, total);

    // The BASE order this view walks: the same globally sorted collection the
    // persisted index is built from, so the walk and the indexed read can never
    // disagree about the queue.
    final base = await _collectBaseItems(
      segments: segments,
      sortField: effectiveSortField,
      direction: segmentDirection,
      grouped: effectiveSourceInternalFirst,
    );

    // ONE element list per view — merged or not. It is built from the accepted
    // stream in BASE order (groups folded to one element each) and only then
    // put through the view's permutation, so the walk, the indexed read and the
    // tap path all page/number on the same element axis. This is also why the
    // walk is unbounded: a shuffled view needs the element count to define its
    // permutation, and a merged view needs the whole stream to derive its
    // groups. The index-backed read is the O(pageSize) path.
    final mat = await _materializeVm(
      baseItems: [...base.real, ...base.placeholders],
      exclusionSet: await _buildExclusionSet(exclusions),
      dedup: effectiveDedup,
      shuffled: shuffled,
      seed: seed,
      sortDirection: effectiveSortDirection,
      vmRules: vmRules,
    );
    if (vmRules.isNotEmpty) {
      // Publish preflight failures so list tiles can yellow-mark degraded
      // members (they stay ordinary single items via the overlay).
      VirtualMediaService.instance.setLastFail(
        mat.groups.failByKey,
        failedGroups: mat.groups.failedGroups,
      );
      _logVmMerge(scenarioId, mat, vmRules.length);
    }
    _vmRepresentativeOccurrence = mat.representative;
    if (cacheKey != null && total <= _maxCachedItems) {
      _streamCache = _ResolvedStreamCache(
        scenarioId: scenarioId,
        signature: cacheKey,
        merged: mat.merged,
        groups: mat.groups,
        representative: mat.representative,
      );
    }
    return _pageOf(mat.merged, startIndex, pageSize, page);
  }

  // ── Indexed (v39 derived index) page read ──

  /// Index-backed page read: O(pageSize) seek over the persisted rows, plus
  /// one bulk `media_nodes` fetch (and group-member reads) to rebuild items.
  ///
  /// The stored rows are the scenario's BASE order (exclusion/dedup applied);
  /// shuffle is applied lazily here, so a seed change costs zero writes.
  ///
  /// Paging runs on the ELEMENT axis: one ordinary file is one element, one
  /// merged group is one element (its members' ranks are absorbed and never
  /// get a row). Page p therefore covers display positions
  /// `[p*pageSize, (p+1)*pageSize)` of a dense, fully visible list, and each
  /// returned item carries that position as its `virtualIndex`.
  ///
  /// [playbackVersion] and [mediaRevision] are forwarded to the legacy-walk
  /// fallback, where they are the ONLY thing that can invalidate the cached
  /// resolved stream. Dropping them there (the two `resolvePage` calls below)
  /// froze the queue on the pre-rescan snapshot: the fallback cached under a
  /// constant key 0, so a `media_nodes` rewrite was invisible until restart.
  Future<ScenarioResolvePage> resolvePageIndexed({
    required String scenarioId,
    required int page,
    required int pageSize,
    PlaybackOrder? order,
    int? shuffleSeed,
    SortDirection? sortDirection,
    int playbackVersion = 0,
    int mediaRevision = 0,
  }) async {
    final dao = _queueIndexDao;
    // The fallbacks pass the requested VIEW through: the caller asked for this
    // order/seed/direction, so answering with the scenario's own defaults would
    // be a different queue (the legacy walk is the fallback, not a different
    // request).
    if (dao == null) {
      return resolvePage(
        scenarioId: scenarioId,
        page: page,
        pageSize: pageSize,
        order: order,
        shuffleSeed: shuffleSeed,
        sortDirection: sortDirection,
        playbackVersion: playbackVersion,
        mediaRevision: mediaRevision,
      );
    }
    final buildId = await dao.currentBuildId(scenarioId);
    // No generation yet, or one the shared representation cannot express: fall
    // back to the legacy walk (the v43 rows are no longer written).
    final source =
        buildId == 0 ? null : await _rowSource(buildId: buildId);
    if (source == null) {
      return resolvePage(
        scenarioId: scenarioId,
        page: page,
        pageSize: pageSize,
        order: order,
        shuffleSeed: shuffleSeed,
        sortDirection: sortDirection,
        playbackVersion: playbackVersion,
        mediaRevision: mediaRevision,
      );
    }

    final scenario = await repo.getScenario(scenarioId);
    final state = await repo.getState(scenarioId);
    final effectiveOrder = order ?? scenario?.order ?? PlaybackOrder.sequential;
    final seed = shuffleSeed ?? state?.shuffleSeed;
    final effectiveSortDirection =
        sortDirection ?? scenario?.sortDirection ?? SortDirection.asc;

    return _resolvePageIndexed(
      source: source,
      scenarioId: scenarioId,
      page: page,
      pageSize: pageSize,
      order: effectiveOrder,
      seed: seed,
      sortDirection: effectiveSortDirection,
    );
  }

  /// Index-backed page read: O(pageSize) rank seeks over the persisted rows,
  /// plus one bulk `media_nodes` fetch (and group-member reads) to rebuild
  /// items. See [resolvePageIndexed] for the element-axis paging contract.
  Future<ScenarioResolvePage> _resolvePageIndexed({
    required _IndexRowSource source,
    required String scenarioId,
    required int page,
    required int pageSize,
    required PlaybackOrder order,
    required int? seed,
    required SortDirection sortDirection,
  }) async {
    final baseTotal = await source.totalCount();
    if (baseTotal <= 0) {
      return ScenarioResolvePage(
        items: const [],
        totalItems: 0,
        currentPage: page,
        pageSize: pageSize,
      );
    }

    // Page/number space: elements, not ranks. A group is one element, so a
    // page is dense (no absorbed slots punching holes in it) and `totalItems`
    // counts rows the user can actually see.
    final count = await source.elementCount();
    if (count <= 0) {
      return ScenarioResolvePage(
        items: const [],
        totalItems: 0,
        currentPage: page,
        pageSize: pageSize,
      );
    }

    final shuffled = order == PlaybackOrder.shuffled && seed != null;
    final axis = _ElementAxis(
      count: count,
      shuffled: shuffled,
      reverse: shuffled && sortDirection == SortDirection.desc,
      seed: seed,
    );

    final start = page * pageSize;
    // Map each DISPLAY position to its rank, keeping display order: a shuffled
    // page must list its items in the order the user reads them.
    final ranks = <int>[];
    final displayOfRank = <int, int>{};
    final seenRanks = <int>{};
    for (var i = 0; i < pageSize; i++) {
      final display = start + i;
      if (display >= count) break;
      final rank = await source.rankAtOrdinal(axis.elementAt(display));
      if (rank == null || !seenRanks.add(rank)) continue;
      ranks.add(rank);
      displayOfRank[rank] = display;
    }

    final rowByRank = await source.rowsAtRanks(ranks);
    final orderedRows = <QueueEntryRow>[
      for (final r in ranks) if (rowByRank.containsKey(r)) rowByRank[r]!,
    ];

    // Bulk fetch the nodes needed by this page's file rows + group members.
    final nodeIds = <int>{};
    final groupIds = <String>{};
    for (final row in orderedRows) {
      if (row.isGroup) {
        if (row.groupId != null) groupIds.add(row.groupId!);
      } else if (row.mediaNodeId != null && row.mediaNodeId! >= 0) {
        nodeIds.add(row.mediaNodeId!);
      }
    }
    final groupMemberCache = <String, List<GroupMemberRow>>{};
    for (final gid in groupIds) {
      final members = await source.membersOf(gid);
      groupMemberCache[gid] = members;
      for (final m in members) {
        if (m.mediaNodeId >= 0) nodeIds.add(m.mediaNodeId);
      }
    }
    final rulesById = await _rulesById(needed: groupIds.isNotEmpty);
    final nodes = await nodeRepo.nodesByIds(nodeIds);

    // Reconstruct display-merged items in page order. `virtualIndex` is the
    // row's DISPLAY position (the element axis the paging windows and the
    // leading column use), which the window above resolved per rank.
    final sources = await repo.getSources(scenarioId);
    final tagMemberIds = await _tagMemberIdsByTag(sources);
    final items = <EffectivePlaybackItem>[];
    for (final row in orderedRows) {
      final display = displayOfRank[row.anchorRank] ?? row.anchorRank;
      if (row.isGroup) {
        final identity = await source.identityOf(row.groupId!);
        final item = _groupRowToItem(
          scenarioId: scenarioId,
          row: row,
          members: groupMemberCache[row.groupId] ?? const [],
          nodes: nodes,
          rulesById: rulesById,
          sources: sources,
          virtualIndex: display,
          ruleId: identity.ruleId,
          anchorRoot: identity.anchorRoot,
          displaySeq: identity.displaySeq,
        );
        if (item != null) items.add(item);
      } else {
        final node = row.mediaNodeId == null ? null : nodes[row.mediaNodeId!];
        if (node == null) {
          final placeholder = _placeholderRowToItem(scenarioId, row,
              virtualIndex: display);
          if (placeholder != null) items.add(placeholder);
          continue;
        }
        items.add(EffectivePlaybackItem(
          media: node,
          scenarioId: scenarioId,
          origins: _originsForRow(sources, node.storageId, node.path,
              nodeId: int.tryParse(node.id) ?? -1,
              tagMemberIdsByTag: tagMemberIds),
          explicit: (row.flags & QueueRowFlags.explicit) != 0,
          duplicated: row.occurrenceIndex > 0,
          available: true,
          virtualIndex: display,
          occurrenceId: PlaybackOccurrenceId(
            storageId: node.storageId,
            path: node.occurrencePath,
            occurrenceIndex: row.occurrenceIndex,
          ),
        ));
      }
    }

    return ScenarioResolvePage(
      items: items,
      totalItems: count,
      currentPage: page,
      pageSize: pageSize,
    );
  }

  /// Index-backed `totalItems` (the ELEMENT count: file rows + group rows) for
  /// [buildId], or null when the shared index is unavailable, so the caller
  /// falls back to the walk.
  Future<int?> indexedTotalCount(int buildId) async {
    if (!_useSharedIndexRead) return null;
    final shared = await _loadSharedIndex(buildId);
    final overlay = shared?.overlay;
    if (overlay == null) return null;
    return overlay.baseCount - overlay.absorbed.count;
  }

  /// The persisted generation a DIRECT reader may use, or 0.
  ///
  /// The page reads go through `ensureQueueIndex`, but the tag view, VM search
  /// and occurrence recovery resolve `currentBuildId` themselves. They must not
  /// serve a row set built for the OTHER order: switching to/from custom changes
  /// the queue's shape, and before the next `ensureQueueIndex` rebuilds it the
  /// stored generation still describes the previous mode. A custom generation is a
  /// block sequence (decision 0011), so the shape itself tells which mode built
  /// it — no extra signature read and no schema column.
  Future<int> _usableBuildId(String scenarioId) async {
    final dao = _queueIndexDao;
    if (dao == null) return 0;
    final scenario = await repo.getScenario(scenarioId);
    final custom = scenario?.order == PlaybackOrder.custom;
    final buildId = await dao.currentBuildId(scenarioId);
    if (buildId == 0) return 0;
    final index = await _loadSharedIndex(buildId);
    if (index == null) return 0;
    final builtAsBlocks = index.base is BlockSequenceBaseOrder;
    if (builtAsBlocks != custom) {
      _log.w('shared index ignored for build=$buildId: '
          '${builtAsBlocks ? 'custom blocks' : 'ordered'} shape does not match '
          'the ${custom ? 'custom' : 'ordered'} scenario');
      return 0;
    }
    return buildId;
  }

  /// Index-backed mode-1 tag view stream: the scenario index rows whose file is
  /// a member of [tagId], rebuilt as [EffectivePlaybackItem]s in anchor order.
  /// Replaces the O(N) `collectEffectiveItems(mediaKeyFilter)` walk. Returns
  /// null when the index is unavailable, so the caller falls back.
  Future<List<EffectivePlaybackItem>?> resolveTagViewIndexed({
    required String scenarioId,
    required int tagId,
    DateTime? addedAfter,
  }) async {
    final buildId = await _usableBuildId(scenarioId);
    if (buildId == 0) return null;
    final source = await _rowSource(buildId: buildId, tagViewReads: true);
    if (source == null) return null;
    final rows = await source.tagMemberRows(
      tagId: tagId,
      addedAfter: addedAfter,
      memberNodeIds: () async {
        final provider = _tagMemberNodeIds;
        if (provider == null) return const <int>[];
        return provider(tagId, addedAfter);
      },
    );
    return _rowsToItems(scenarioId, source, rows);
  }

  /// Index-backed per-tag intersection counts for [scenarioId]'s current
  /// generation — how many of each tag's members are NON-GROUP rows of the queue
  /// — or null when the index or the tag data is unavailable, so the caller keeps
  /// its own fallback.
  ///
  /// The counts are OCCURRENCES, not distinct nodes: the v43 query is a
  /// `COUNT(*)` over the member × entry join.
  Future<Map<int, int>?> tagIntersectionCountsFor(String scenarioId) async {
    final buildId = await _usableBuildId(scenarioId);
    if (buildId == 0) return null;
    final source =
        await _rowSource(buildId: buildId, tagCountReads: true);
    if (source == null) return null;
    return source.tagIntersectionCounts(
      membersByTag: () async {
        final provider = _tagMembersByTag;
        if (provider == null) return const <({int tagId, int nodeId})>[];
        return provider(null);
      },
    );
  }

  /// Rebuilds display items from persisted rows (file rows + group rows) in
  /// row order. Unlike the queue read, each item keeps its row's BASE slot
  /// (`anchor_rank`) as `virtualIndex`: the tag view is its own dense list and
  /// numbers rows by their ordinal IN IT, so a scenario-wide display position
  /// would be meaningless there.
  Future<List<EffectivePlaybackItem>> _rowsToItems(
    String scenarioId,
    _IndexRowSource source,
    List<QueueEntryRow> rows,
  ) async {
    final nodeIds = <int>{};
    final groupIds = <String>{};
    for (final row in rows) {
      if (row.isGroup) {
        if (row.groupId != null) groupIds.add(row.groupId!);
      } else if (row.mediaNodeId != null && row.mediaNodeId! >= 0) {
        nodeIds.add(row.mediaNodeId!);
      }
    }
    final memberCache = <String, List<GroupMemberRow>>{};
    for (final gid in groupIds) {
      final members = await source.membersOf(gid);
      memberCache[gid] = members;
      for (final m in members) {
        if (m.mediaNodeId >= 0) nodeIds.add(m.mediaNodeId);
      }
    }
    final nodes = await nodeRepo.nodesByIds(nodeIds);
    final rulesById = await _rulesById(needed: groupIds.isNotEmpty);
    final sources = await repo.getSources(scenarioId);
    final tagMemberIds = await _tagMemberIdsByTag(sources);
    final items = <EffectivePlaybackItem>[];
    for (final row in rows) {
      if (row.isGroup) {
        final identity = await source.identityOf(row.groupId!);
        final item = _groupRowToItem(
          scenarioId: scenarioId,
          row: row,
          members: memberCache[row.groupId] ?? const [],
          nodes: nodes,
          rulesById: rulesById,
          sources: sources,
          virtualIndex: row.anchorRank,
          ruleId: identity.ruleId,
          anchorRoot: identity.anchorRoot,
          displaySeq: identity.displaySeq,
        );
        if (item != null) items.add(item);
      } else {
        final node = row.mediaNodeId == null ? null : nodes[row.mediaNodeId!];
        if (node == null) {
          final placeholder = _placeholderRowToItem(scenarioId, row,
              virtualIndex: row.anchorRank);
          if (placeholder != null) items.add(placeholder);
          continue;
        }
        items.add(EffectivePlaybackItem(
          media: node,
          scenarioId: scenarioId,
          origins: _originsForRow(sources, node.storageId, node.path,
              nodeId: int.tryParse(node.id) ?? -1,
              tagMemberIdsByTag: tagMemberIds),
          explicit: (row.flags & QueueRowFlags.explicit) != 0,
          duplicated: row.occurrenceIndex > 0,
          available: true,
          virtualIndex: row.anchorRank,
          occurrenceId: PlaybackOccurrenceId(
            storageId: node.storageId,
            path: node.occurrencePath,
            occurrenceIndex: row.occurrenceIndex,
          ),
        ));
      }
    }
    return items;
  }

  /// In-memory cache of [searchVmGroupsIndexed]'s result, keyed by
  /// (scenario, build) so a per-keystroke search only re-runs its token filter.
  ({String scenarioId, int buildId, List<VmSearchGroupHit> hits})?
      _vmSearchCache;

  /// Index-backed VM search hits for [scenarioId]'s current generation.
  ///
  /// Replaces the O(N) `resolveVmGroupsFor` walk: the groups, their titles and
  /// their representative members all come from the persisted index. Returns
  /// null when the index is unavailable, so the caller keeps its full-walk
  /// fallback. Cached per generation (rebuilt when the index is rebuilt).
  Future<List<VmSearchGroupHit>?> searchVmGroupsIndexed(
      String scenarioId) async {
    final buildId = await _usableBuildId(scenarioId);
    if (buildId == 0) return null;
    final cached = _vmSearchCache;
    if (cached != null &&
        cached.scenarioId == scenarioId &&
        cached.buildId == buildId) {
      return cached.hits;
    }

    final source = await _rowSource(buildId: buildId);
    if (source == null) return null;
    final headers = await source.groupHeaders();
    final rulesById = await _rulesById(needed: headers.isNotEmpty);
    final l10n = vmLocalizations();
    final hits = <VmSearchGroupHit>[];
    for (final g in headers) {
      final rule = rulesById[g.ruleId];
      // The rule is gone (deleted since the build): degrade to the default
      // tags rather than dropping the group from search.
      final title = rule != null
          ? composeRuleGroupTitle(
              rule: rule,
              anchorRoot: g.anchorRoot,
              firstFile: g.firstName ?? '',
              lastFile: g.lastName ?? '',
              seq: g.displaySeq,
              totalDurationMs: g.totalDurationMs,
              width: g.firstWidth,
              height: g.firstHeight,
              l10n: l10n,
            )
          : composeVmTitle(
              tags: const [VmTitleTag.dirName, VmTitleTag.seq],
              ruleName: '',
              dirName: vmDirTitleLabel(g.anchorRoot, l10n),
              firstFile: g.firstName ?? '',
              lastFile: g.lastName ?? '',
              seq: g.displaySeq,
              totalDurationMs: g.totalDurationMs,
              width: g.firstWidth,
              height: g.firstHeight,
            );
      hits.add(VmSearchGroupHit(
        scopeKey: g.groupId,
        title: title,
        segmentCount: g.segmentCount,
        totalDurationMs: g.totalDurationMs,
        storageId: g.firstStorageId,
        path: g.firstPath,
        uri: g.firstUri,
        occurrenceIndex: g.firstOccurrenceIndex,
      ));
    }
    _vmSearchCache = (scenarioId: scenarioId, buildId: buildId, hits: hits);
    return hits;
  }

  /// Index-backed single-item read by VISIBLE row ordinal (0-based). Backs
  /// `itemAt`/locate without materializing the prefix. Returns null when the
  /// index is unavailable or the ordinal is out of range.
  Future<EffectivePlaybackItem?> resolveItemAtIndex(
    String scenarioId,
    int ordinal, {
    PlaybackOrder? order,
    int? shuffleSeed,
    SortDirection? sortDirection,
  }) async {
    if (ordinal < 0) return null;
    final buildId = await _usableBuildId(scenarioId);
    if (buildId == 0) return null;
    final source = await _rowSource(buildId: buildId);
    if (source == null) return null;

    final scenario = await repo.getScenario(scenarioId);
    final state = await repo.getState(scenarioId);
    final effectiveOrder = order ?? scenario?.order ?? PlaybackOrder.sequential;
    final seed = shuffleSeed ?? state?.shuffleSeed;
    final shuffled = effectiveOrder == PlaybackOrder.shuffled && seed != null;

    final count = await source.elementCount();
    if (ordinal < 0 || ordinal >= count) return null;
    final reverse =
        (sortDirection ?? scenario?.sortDirection) == SortDirection.desc;
    final axis = _ElementAxis(
      count: count,
      shuffled: shuffled,
      reverse: shuffled && reverse,
      seed: seed,
    );
    // `ordinal` IS the display position the caller asked about (it came from
    // `establishCurrentPosition`, a dense prefix index). Map it to the element
    // it reads under this view, then to that element's rank — and answer with
    // the position itself, so the result can never disagree with the page read.
    final rank = await source.rankAtOrdinal(axis.elementAt(ordinal));
    if (rank == null) return null;

    final rows = await source.rowsAtRanks([rank]);
    final row = rows[rank];
    if (row == null) return null;

    if (row.isGroup) {
      final members = await source.membersOf(row.groupId!);
      final ids = <int>{
        for (final m in members)
          if (m.mediaNodeId >= 0) m.mediaNodeId,
      };
      final nodes = await nodeRepo.nodesByIds(ids);
      final identity = await source.identityOf(row.groupId!);
      return _groupRowToItem(
        scenarioId: scenarioId,
        row: row,
        members: members,
        nodes: nodes,
        rulesById: await _rulesById(needed: true),
        virtualIndex: ordinal,
        ruleId: identity.ruleId,
        anchorRoot: identity.anchorRoot,
        displaySeq: identity.displaySeq,
      );
    }
    if (row.mediaNodeId == null || row.mediaNodeId! < 0) {
      return _placeholderRowToItem(scenarioId, row, virtualIndex: ordinal);
    }
    final nodes = await nodeRepo.nodesByIds([row.mediaNodeId!]);
    final node = nodes[row.mediaNodeId!];
    if (node == null) {
      return _placeholderRowToItem(scenarioId, row, virtualIndex: ordinal);
    }
    return EffectivePlaybackItem(
      media: node,
      scenarioId: scenarioId,
      origins: const [],
      explicit: (row.flags & QueueRowFlags.explicit) != 0,
      duplicated: row.occurrenceIndex > 0,
      available: true,
      virtualIndex: ordinal,
      occurrenceId: PlaybackOccurrenceId(
        storageId: node.storageId,
        path: node.occurrencePath,
        occurrenceIndex: row.occurrenceIndex,
      ),
    );
  }

  /// Enabled VM rules keyed by id, or an empty map when [needed] is false.
  ///
  /// A group's title tags live on its RULE, not in the persisted index, so a
  /// read that reconstructs a group row looks its rule up again. Callers skip
  /// the lookup entirely when the read has no group row.
  Future<Map<String, VirtualMediaRule>> _rulesById({
    required bool needed,
  }) async {
    if (!needed) return const {};
    return {
      for (final r in await _vmRulesProvider()) r.id: r,
    };
  }

  /// Rebuilds an UNAVAILABLE placeholder row (empty folder source, missing
  /// file-kind source, missing explicit item) from the identity the builder
  /// persisted with it — the indexed equivalent of `_SourcePlaceholderSegment`
  /// and `_ExplicitSlot`'s no-node fallbacks. Returns null for a file row that
  /// carries no such identity (its node vanished for another reason).
  ///
  /// [virtualIndex] is supplied by the caller because a placeholder is just
  /// another element: it carries the position the view shows it at, not the
  /// rank it happens to be stored under.
  EffectivePlaybackItem? _placeholderRowToItem(
    String scenarioId,
    QueueEntryRow row, {
    List<ScenarioSource> sources = const [],
    required int virtualIndex,
  }) {
    final storageId = row.placeholderStorageId;
    final path = row.placeholderPath;
    if (storageId == null || path == null) return null;
    final explicit = (row.flags & QueueRowFlags.explicit) != 0;
    final segments = pathConv(path);
    return EffectivePlaybackItem(
      media: MediaNode.file(
        id: '-1',
        storageId: storageId,
        path: segments,
        name: segments.isNotEmpty
            ? segments.last
            : (explicit ? path : vmLocalizations().vm_title_root_dir),
        mediaType: MediaType.unknown,
        isPresent: false,
      ),
      scenarioId: scenarioId,
      origins: _originsForRow(sources, storageId, segments),
      explicit: explicit,
      duplicated: row.occurrenceIndex > 0,
      available: false,
      virtualIndex: virtualIndex,
      occurrenceId: PlaybackOccurrenceId(
        storageId: storageId,
        path: path,
      ),
    );
  }

  /// Rebuilds one merged group row from its identity + members. The first
  /// member's identity is the representative (occurrence id), the display name
  /// is the rule-composed title reconstructed from the persisted group shape.
  ///
  /// The identity comes from the ROW SOURCE (the shared overlay's decomposed
  /// `SharedGroupRow`), so this reconstruction is written once against the
  /// persisted group shape.
  EffectivePlaybackItem? _groupRowToItem({
    required String scenarioId,
    required QueueEntryRow row,
    required List<GroupMemberRow> members,
    required Map<int, MediaNode> nodes,
    required Map<String, VirtualMediaRule> rulesById,
    List<ScenarioSource> sources = const [],
    required int virtualIndex,
    String? ruleId,
    String anchorRoot = '',
    int displaySeq = 0,
  }) {
    final visible = [
      for (final m in members)
        if (nodes[m.mediaNodeId] != null) m,
    ];
    if (visible.isEmpty) return null;
    final first = nodes[visible.first.mediaNodeId]!;
    final children = <VirtualChildEntry>[];
    var totalMs = 0;
    var totalBytes = 0;
    for (final m in visible) {
      final node = nodes[m.mediaNodeId]!;
      final f = node.maybeMap(file: (f) => f, orElse: () => null);
      final dur = f?.durationMs;
      totalMs += dur ?? 0;
      totalBytes += f?.sizeInBytes ?? 0;
      // A segment may be owned by another IRIS window (multi-instance): this
      // instance's own memory position must win for its group resume point.
      final int? memoryPos = MediaProgressClaim.instance.memoryPosition(
        storageId: node.storageId,
        path: node.occurrencePath,
      );
      final bool? memoryDone = MediaProgressClaim.instance.memoryCompleted(
        storageId: node.storageId,
        path: node.occurrencePath,
      );
      children.add(VirtualChildEntry(
        mediaKey: canonicalKey(node.storageId, node.occurrencePath),
        name: node.name,
        occurrenceIndex: m.occurrenceIndex,
        durationMs: dur,
        sizeInBytes: f?.sizeInBytes,
        positionMs: memoryPos ?? f?.playbackPositionMs,
        completed: memoryDone ?? f?.playbackCompleted ?? false,
      ));
    }
    final firstFile = first.maybeMap(file: (f) => f, orElse: () => null);
    final lastName = nodes[visible.last.mediaNodeId]!.name;
    final rule = rulesById[ruleId];
    final composed = rule != null
        ? composeRuleGroupTitle(
            rule: rule,
            anchorRoot: anchorRoot,
            firstFile: first.name,
            lastFile: lastName,
            seq: displaySeq,
            totalDurationMs: totalMs,
            width: firstFile?.width,
            height: firstFile?.height,
            l10n: vmLocalizations(),
          )
        // The rule is gone (deleted since the build): degrade to the default
        // tags rather than dropping the row.
        : composeVmTitle(
            tags: const [VmTitleTag.dirName, VmTitleTag.seq],
            ruleName: '',
            dirName: vmDirTitleLabel(anchorRoot, vmLocalizations()),
            firstFile: first.name,
            lastFile: lastName,
            seq: displaySeq,
            totalDurationMs: totalMs,
            width: firstFile?.width,
            height: firstFile?.height,
          );
    return EffectivePlaybackItem(
      media: first.copyWith(name: composed),
      scenarioId: scenarioId,
      origins: _originsForRow(sources, first.storageId, first.path),
      explicit: false,
      duplicated: false,
      virtualMerged: true,
      vmTotalSizeBytes: totalBytes,
      vmTotalDurationMs: totalMs,
      vmSegmentCount: visible.length,
      vmChildren: children,
      available: true,
      virtualIndex: virtualIndex,
      occurrenceId: PlaybackOccurrenceId(
        storageId: first.storageId,
        path: first.occurrencePath,
        occurrenceIndex: visible.first.occurrenceIndex,
      ),
    );
  }

  // ── resolvePage internals ──
  bool _hasOverrides({
    ScenarioSortField? sortField,
    SortDirection? sortDirection,
    bool? sourceInternalFirst,
    PlaybackOrder? order,
    int? shuffleSeed,
    DuplicatePolicy? duplicatePolicy,
  }) =>
      sortField != null ||
      sortDirection != null ||
      sourceInternalFirst != null ||
      order != null ||
      shuffleSeed != null ||
      duplicatePolicy != null;

  /// Cache identity of a persisted-config view: every knob that can change the
  /// effective stream order, plus the volatile revisions ([playbackVersion],
  /// `mediaRevision`, VM rule revision) that live only in memory.
  ///
  /// [mediaRevision] is the media-snapshot generation (the store's
  /// `sourceScanRevision`). The cached value is a fully materialized
  /// [EffectivePlaybackItem] list, i.e. it HOLDS `MediaNode` snapshots: without
  /// this term a rescan/probe that only rewrites `media_nodes` (duration,
  /// dimensions — no definition row) would keep serving the pre-scan durations
  /// and order. Keying on [playbackVersion] alone is not enough because callers
  /// that do not own that counter (and every legacy-walk fallback) pass 0.
  String _cacheKey(
    String scenarioId, {
    required ScenarioSortField sortField,
    required SortDirection sortDirection,
    required bool sourceInternalFirst,
    required PlaybackOrder order,
    required int? shuffleSeed,
    required bool dedup,
    required int playbackVersion,
    required int mediaRevision,
    required int shuffleVersion,
  }) =>
      [
        scenarioId,
        sortField.name,
        sortDirection.name,
        sourceInternalFirst,
        order.name,
        '${shuffleSeed ?? ''}',
        dedup,
        '$playbackVersion',
        'm$mediaRevision',
        '$shuffleVersion',
        '${VirtualMediaService.instance.revision}',
      ].join('|');

  Future<List<_Segment>> _buildSegments({
    required String scenarioId,
    required List<ScenarioSource> sources,
    required List<ScenarioExplicitItem> items,
    required ScenarioSortField sortField,
    required SortDirection segmentDirection,
    required bool sourceInternalFirst,
    required PlaybackOrder order,
  }) async {
    final custom = order == PlaybackOrder.custom;
    final segments = <_Segment>[];
    for (final source in sources) {
      if (source.sourceKind == ScenarioSourceKind.tagMembers) {
        final tagId = source.tagId;
        final tagProvider = providers[ScenarioSourceKind.tagMembers];
        if (tagId == null || tagProvider == null) continue;

        // A tag source spans storages. Expand it into one ordinary
        // single-storage segment per contributing storage so the shared-order
        // index and the folder provider contract stay untouched. The synthetic
        // rows keep the PARENT id, so origins still point at the real source.
        final storageIds = (await _tagMemberStorages(tagId)).toList()..sort();
        var added = false;
        for (final storageId in storageIds) {
          final sub = source.copyWith(
            storageId: storageId,
            path: '',
            recursive: true,
          );
          final count = await tagProvider.count(sub, nodeRepo);
          if (count <= 0) continue;
          segments.add(_SourceSegment(
            source: sub,
            provider: tagProvider,
            count: count,
            nodeRepo: nodeRepo,
            sortField: sortField,
            sortDirection: segmentDirection,
            sourceInternalFirst: sourceInternalFirst,
            scenarioPlacement: custom ? source.placement : null,
            appendAt: source.createdAt,
          ));
          added = true;
        }
        if (!added) {
          segments.add(_SourcePlaceholderSegment(
            source,
            scenarioPlacement: custom ? source.placement : null,
            appendAt: source.createdAt,
          ));
        }
        continue;
      }

      final provider = providers[source.sourceKind];
      if (provider == null) continue;
      final count = await provider.count(source, nodeRepo);
      if (count <= 0) {
        // D28: an empty/missing source still produces a greyed, un-tappable
        // `available: false` placeholder that counts into totalItems (aligned
        // with the `_ExplicitSlot` placeholder) so the queue/preview surface
        // the broken scope instead of silently hiding it.
        segments.add(_SourcePlaceholderSegment(
          source,
          scenarioPlacement: custom ? source.placement : null,
          appendAt: source.createdAt,
        ));
        continue;
      }
      segments.add(_SourceSegment(
        source: source,
        provider: provider,
        count: count,
        nodeRepo: nodeRepo,
        sortField: sortField,
        sortDirection: segmentDirection,
        sourceInternalFirst: sourceInternalFirst,
        scenarioPlacement: custom ? source.placement : null,
        appendAt: source.createdAt,
      ));
    }
    if (items.isNotEmpty) {
      // Explicit items take part in the scenario's sort like a folder source
      // does; otherwise an explicit-item queue ignores the sort menu entirely
      // (the bug this fixes). In the custom order each pinned block is its own
      // segment so the resolver can keep the head/middle/tail split.
      if (!custom) {
        segments.add(await _ExplicitSegment.build(
          items,
          nodeRepo,
          scenarioId,
          sortField: sortField,
          sortDirection: segmentDirection,
        ));
      } else {
        final head = <ScenarioExplicitItem>[];
        final middle = <ScenarioExplicitItem>[];
        final tail = <ScenarioExplicitItem>[];
        for (final item in items) {
          switch (item.placement) {
            case ScenarioPlacement.head:
              head.add(item);
            case ScenarioPlacement.tail:
              tail.add(item);
            case null:
              middle.add(item);
          }
        }
        for (final (bucket, placement) in [
          (head, ScenarioPlacement.head),
          (middle, null),
          (tail, ScenarioPlacement.tail),
        ]) {
          if (bucket.isEmpty) continue;
          // One segment per APPEND action: the head/tail blocks order these by
          // recency (decision 0009), while the rows inside one stay base-sorted.
          final groups = <String, List<ScenarioExplicitItem>>{};
          for (final item in bucket) {
            groups.putIfAbsent(_appendGroupKey(item), () => []).add(item);
          }
          for (final group in groups.values) {
            segments.add(await _ExplicitSegment.build(
              group,
              nodeRepo,
              scenarioId,
              sortField: sortField,
              sortDirection: segmentDirection,
              scenarioPlacement: placement,
              appendAt: _groupAppendAt(group),
            ));
          }
        }
      }
    }
    return segments;
  }

  /// Pre-fetches every source segment into memory when the whole stream will
  /// be walked AND fits the cache budget. Turns the shuffled random-access walk
  /// from one DB window fetch per item into one sequential fetch per window.
  /// Above the budget (total > [kResolveCacheMaxItems], e.g. a very large
  /// library on a low-end phone) the segments keep their rolling window/LRU so
  /// peak memory stays bounded — memory-safe, at the cost of speed.
  Future<void> _prepareSegments(List<_Segment> segments, int total) async {
    if (total > _maxCachedItems) return;
    for (final segment in segments) {
      if (segment is _SourceSegment) {
        await segment.materialize();
      }
    }
  }

  ScenarioResolvePage _pageOf(
    List<EffectivePlaybackItem> list,
    int startIndex,
    int pageSize,
    int page,
  ) {
    return ScenarioResolvePage(
      items: list.skip(startIndex).take(pageSize).toList(growable: false),
      totalItems: list.length,
      currentPage: page,
      pageSize: pageSize,
    );
  }

  void _logVmMerge(String scenarioId, _VmMaterialization mat, int ruleCount) {
    if (mat.groups.isNotEmpty) {
      _log.i('vm merge: scenario=$scenarioId stream=${mat.stream.length} '
          'rules=$ruleCount groups=${mat.groups.inOrder.length}');
      return;
    }
    // Include first item hint so path-shape mismatches are visible.
    final stream = mat.stream;
    final hint = stream.isEmpty
        ? 'empty stream'
        : 'firstParent=${stream.first.media.maybeMap(file: (f) => f.parentPath ?? "", orElse: () => "")} firstPath=${stream.first.media.maybeMap(file: (f) => f.path.join("/"), orElse: () => "")}';
    _log.w('vm merge no-op: scenario=$scenarioId stream=${stream.length} '
        'rules=$ruleCount groups=0 '
        '(matched=${mat.groups.resolvedGroupCount} valid=0; $hint)');
  }

  /// Walks [total] (in resolve order), applies exclusions + dedup + occurrence
  /// counting, then derives the merge groups and the display-merged list from
  /// the SAME accepted stream. Shared by [resolvePage] and [_computeVmGroups]
  /// so a queue row and a search hit can never disagree.
  /// Materializes a view's ELEMENT list: the accepted stream in BASE order
  /// (exclusions + dedup), each merge group folded into ONE element, and only
  /// then put through the view's permutation.
  ///
  /// Splitting it that way is the whole point: grouping sees the BASE stream,
  /// so a group's members and their own order never depend on the shuffle —
  /// only WHERE the merged row sits does. Permuting first (the old shape)
  /// scattered a group's members, so the run grouping disagreed with the
  /// persisted index about which files a row merges.
  ///
  /// The walk is unbounded by design: a shuffled view needs the element count
  /// to define its permutation, and a merged view needs the whole stream to
  /// derive its groups. The index-backed read is the O(pageSize) path.
  Future<_VmMaterialization> _materializeVm({
    required List<EffectivePlaybackItem> baseItems,
    required _ExclusionSet exclusionSet,
    required bool dedup,
    required bool shuffled,
    required int? seed,
    required SortDirection sortDirection,
    required List<VirtualMediaRule> vmRules,
  }) async {
    final occurrenceCounts = <String, int>{};
    EffectivePlaybackItem? accept(EffectivePlaybackItem? item) {
      if (item == null) return null;
      if (exclusionSet.isExcluded(item)) return null;
      if (dedup && occurrenceCounts.containsKey(item.occurrenceId.mediaKey)) {
        return null;
      }
      final occurrence = occurrenceCounts.update(
        item.occurrenceId.mediaKey,
        (v) => v + 1,
        ifAbsent: () => 0,
      );
      return item.copyWith(
        occurrenceId: item.occurrenceId.copyWith(occurrenceIndex: occurrence),
        duplicated: occurrence > 0,
      );
    }

    final stream = <EffectivePlaybackItem>[];
    final representative = <String, PlaybackOccurrenceId>{};
    // Only a MERGED view tracks representatives (they anchor a VM session); an
    // unmerged one would carry one map entry per file for nothing.
    final trackRepresentative = vmRules.isNotEmpty;
    // [baseItems] is already in the scenario's BASE order (the same collection
    // the persisted index is built from), so the walk is a plain sequence —
    // no per-probe segment resolution, and no chance of a different order than
    // the index-backed read serves.
    for (final item in baseItems) {
      final accepted = accept(item);
      if (accepted == null) continue;
      stream.add(accepted);
      if (trackRepresentative) {
        representative.putIfAbsent(
          canonicalKey(
            accepted.occurrenceId.storageId,
            accepted.occurrenceId.path,
          ),
          () => accepted.occurrenceId,
        );
      }
    }

    // 虚拟剪播: the ACTIVE plan joins the merge with its whole cut timeline (any
    // range count — ADR 0037). Skipped entirely when no rule can merge anything
    // — a non-VM view must never pay for a filesystem pass.
    final VmCutMergeInfo fakeCut = vmRules.isEmpty
        ? VmCutMergeInfo.empty
        : await vmCutMergeInfoForStream(
            stream,
            preferredPlanPaths: activeCutPlanPaths(),
          );
    final groups = resolveGroupsForStream(stream, vmRules,
        cutRanges: fakeCut.rangesByKey);
    final elements =
        groups.isEmpty ? stream : applyVmOverlay(stream, groups.byKey);
    return _VmMaterialization(
      stream: stream,
      merged: _displayOrder(
        elements,
        shuffled: shuffled,
        reverse: shuffled && sortDirection == SortDirection.desc,
        seed: seed,
      ),
      groups: groups,
      representative: representative,
    );
  }

  /// Orders [elements] into the view's DISPLAY order and stamps each one with
  /// that position — what `virtualIndex` means on every read path: the leading
  /// column renders `virtualIndex + 1`, and page p holds positions
  /// `[p*pageSize, (p+1)*pageSize)`.
  List<EffectivePlaybackItem> _displayOrder(
    List<EffectivePlaybackItem> elements, {
    required bool shuffled,
    required bool reverse,
    required int? seed,
  }) {
    final axis = _ElementAxis(
      count: elements.length,
      shuffled: shuffled,
      reverse: reverse,
      seed: seed,
    );
    return [
      for (var display = 0; display < elements.length; display++)
        elements[axis.elementAt(display)].copyWith(virtualIndex: display),
    ];
  }

  // ── Virtual Merge derivation (shared by search) ──

  /// Last fully materialized persisted-config view. Also serves
  /// [resolveVmGroupsFor], so a search pass and a queue page share ONE walk
  /// instead of each paying its own full resolve.
  _ResolvedStreamCache? _streamCache;

  /// Representative occurrence per merged group, keyed canonical mediaKey —
  /// the first segment's REAL [PlaybackOccurrenceId] from the stream, keeping
  /// its occurrenceIndex so a search hit can be played exactly like a queue tap.
  Map<String, PlaybackOccurrenceId> _vmRepresentativeOccurrence = const {};

  Map<String, PlaybackOccurrenceId> get vmRepresentativeOccurrence =>
      _vmRepresentativeOccurrence;

  /// Derives (and caches) [scenarioId]'s Virtual Merge merge groups from its
  /// OWN effective stream, honoring the persisted definition (sort / order /
  /// shuffle / dedup) and exclusions — the SAME derivation the queue overlay
  /// uses, so a search hit and the queue row can never disagree.
  ///
  /// Scenario-first: no library-wide snapshot exists. The cache is keyed by
  /// scenario id + a signature (definition config, shuffle, [playbackVersion],
  /// [VirtualMediaService.revision]); a rule edit bumps the VM revision and is
  /// captured automatically. [playbackVersion] is passed in because the
  /// resolver has no store access. [forceRefresh] skips a matching entry.
  Future<VmStreamGroups> resolveVmGroupsFor(
    String scenarioId, {
    int playbackVersion = 0,
    bool forceRefresh = false,
  }) async {
    final groups = await _materializePersisted(scenarioId,
        playbackVersion: playbackVersion, forceRefresh: forceRefresh);
    return groups;
  }

  /// Materializes [scenarioId]'s persisted-config view, reusing [_streamCache]
  /// when the signature matches and [forceRefresh] is false.
  Future<VmStreamGroups> _materializePersisted(
    String scenarioId, {
    required int playbackVersion,
    required bool forceRefresh,
  }) async {
    final scenario = await repo.getScenario(scenarioId);
    final state = await repo.getState(scenarioId);
    final sources = await repo.getSources(scenarioId);
    final items = await repo.getExplicitItems(scenarioId);
    final exclusions = await repo.getExcludeRules(scenarioId);

    final sortField = scenario?.sortField ?? ScenarioSortField.name;
    final sortDirection = scenario?.sortDirection ?? SortDirection.asc;
    final sourceInternalFirst = scenario?.sourceInternalFirst ?? false;
    final order = scenario?.order ?? PlaybackOrder.sequential;
    final dedup =
        (scenario?.duplicatePolicy ?? DuplicatePolicy.deduplicate) ==
            DuplicatePolicy.deduplicate;
    final seed = state?.shuffleSeed;
    final shuffled = order == PlaybackOrder.shuffled && seed != null;
    final segmentDirection = shuffled ? SortDirection.asc : sortDirection;

    final signature = _cacheKey(
      scenarioId,
      sortField: sortField,
      sortDirection: sortDirection,
      sourceInternalFirst: sourceInternalFirst,
      order: order,
      shuffleSeed: seed,
      dedup: dedup,
      playbackVersion: playbackVersion,
      // This cache is invalidated by the caller-supplied [playbackVersion]
      // (every media-mutating path bumps it), so it does not carry its own
      // media generation. `resolvePage` serves ITEM snapshots and therefore
      // needs the extra term (see its `mediaRevision`).
      mediaRevision: 0,
      shuffleVersion: state?.shuffleVersion ?? 0,
    );

    final cached = _streamCache;
    if (!forceRefresh &&
        cached != null &&
        cached.scenarioId == scenarioId &&
        cached.signature == signature) {
      _vmRepresentativeOccurrence = cached.representative;
      return cached.groups;
    }

    final segments = await _buildSegments(
      scenarioId: scenarioId,
      sources: sources,
      items: items,
      sortField: sortField,
      segmentDirection: segmentDirection,
      sourceInternalFirst: sourceInternalFirst,
      order: order,
    );
    final total = _estimateTotal(segments);

    final vmRules = await _vmRulesFor(scenarioId);
    if (vmRules.isEmpty) {
      _vmRepresentativeOccurrence = const {};
      _streamCache = null;
      return const VmStreamGroups(byKey: {}, inOrder: []);
    }

    await _prepareSegments(segments, total);
    final base = await _collectBaseItems(
      segments: segments,
      sortField: sortField,
      direction: segmentDirection,
      grouped: sourceInternalFirst,
    );
    final mat = await _materializeVm(
      baseItems: [...base.real, ...base.placeholders],
      exclusionSet: await _buildExclusionSet(exclusions),
      dedup: dedup,
      shuffled: shuffled,
      seed: seed,
      sortDirection: sortDirection,
      vmRules: vmRules,
    );
    _vmRepresentativeOccurrence = mat.representative;
    if (total <= _maxCachedItems) {
      _streamCache = _ResolvedStreamCache(
        scenarioId: scenarioId,
        signature: signature,
        merged: mat.merged,
        groups: mat.groups,
        representative: mat.representative,
      );
    }
    return mat.groups;
  }

  /// Resolves the occurrenceIndex-th effective item matching (storageId, path).
  ///
  /// Recovers the effective item for [occurrence] (C7/A3/D4).
  ///
  /// Served from the persisted derived index when the scenario has a live
  /// generation (O(log n): node → anchor rank → row → item), so the queue,
  /// search and browse entry points no longer pay a full O(N) walk per
  /// recovery. Falls back to the legacy walk when the index is unavailable or
  /// the occurrence is absent from it.
  ///
  /// [order] / [shuffleSeed] / [sortDirection] describe the VIEW being read —
  /// pass the same values the page read got, or the recovered `virtualIndex`
  /// would be a position in a different ordering than the one that asked.
  Future<EffectivePlaybackItem?> resolveItemByOccurrenceFor({
    required String scenarioId,
    required PlaybackOccurrenceId occurrence,
    PlaybackOrder? order,
    int? shuffleSeed,
    SortDirection? sortDirection,
  }) async {
    final buildId = await _usableBuildId(scenarioId);
    if (buildId > 0) {
      final indexed = await _resolveItemByOccurrenceIndexed(
        scenarioId: scenarioId,
        buildId: buildId,
        occurrence: occurrence,
        order: order,
        shuffleSeed: shuffleSeed,
        sortDirection: sortDirection,
      );
      if (indexed != null) return indexed;
    }
    return _resolveItemByOccurrenceLegacy(
      scenarioId: scenarioId,
      occurrence: occurrence,
      order: order,
      shuffleSeed: shuffleSeed,
      sortDirection: sortDirection,
    );
  }

  /// Index-backed occurrence recovery: the media node's anchor row (its own
  /// file row, or the group row covering it) is resolved to its element, then
  /// to the DISPLAY position that element reads at in the current view. A
  /// group member's recovered identity stays the requested FILE's; the merged
  /// row only supplies the composed title / totals / children.
  Future<EffectivePlaybackItem?> _resolveItemByOccurrenceIndexed({
    required String scenarioId,
    required int buildId,
    required PlaybackOccurrenceId occurrence,
    PlaybackOrder? order,
    int? shuffleSeed,
    SortDirection? sortDirection,
  }) async {
    final source = await _rowSource(buildId: buildId);
    if (source == null) return null;
    final node = await _mediaNodeFor(occurrence.storageId, occurrence.path);
    if (node == null) return null;
    final nodeId = int.tryParse(node.id);
    if (nodeId == null) return null;

    final rank = await source.anchorRankOfOccurrence(
      mediaNodeId: nodeId,
      occurrenceIndex: occurrence.occurrenceIndex,
    );
    if (rank == null) return null;
    final element = await source.elementIndexOfRank(rank);
    if (element == null) return null;
    final rows = await source.rowsAtRanks([rank]);
    final row = rows[rank];
    if (row == null) return null;
    // The recovered row must report the position the queue SHOWS it at, which
    // is the element's display position under this view's order (the same
    // mapping the page read and the single-item seek use).
    final display = await _displayIndexOf(
      source: source,
      scenarioId: scenarioId,
      element: element,
      order: order,
      shuffleSeed: shuffleSeed,
      sortDirection: sortDirection,
    );
    final sources = await repo.getSources(scenarioId);
    final tagMemberIds = await _tagMemberIdsByTag(sources);

    if (row.isGroup) {
      final members = await source.membersOf(row.groupId!);
      final ids = <int>{
        for (final m in members)
          if (m.mediaNodeId >= 0) m.mediaNodeId,
      };
      final nodes = await nodeRepo.nodesByIds(ids);
      final identity = await source.identityOf(row.groupId!);
      final item = _groupRowToItem(
        scenarioId: scenarioId,
        row: row,
        members: members,
        nodes: nodes,
        rulesById: await _rulesById(needed: true),
        sources: sources,
        virtualIndex: display,
        ruleId: identity.ruleId,
        anchorRoot: identity.anchorRoot,
        displaySeq: identity.displaySeq,
      );
      if (item == null) return null;
      // Keep the merged display (title / totals / children) but the requested
      // file's own identity, matching the merge-layer contract.
      return item.copyWith(
        media: node.copyWith(name: item.media.name),
        occurrenceId: PlaybackOccurrenceId(
          storageId: node.storageId,
          path: node.occurrencePath,
          occurrenceIndex: occurrence.occurrenceIndex,
        ),
        duplicated: occurrence.occurrenceIndex > 0,
      );
    }

    if (row.mediaNodeId == null || row.mediaNodeId! < 0) {
      return _placeholderRowToItem(scenarioId, row,
          sources: sources, virtualIndex: display);
    }
    final nodes = await nodeRepo.nodesByIds([row.mediaNodeId!]);
    final resolved = nodes[row.mediaNodeId!];
    if (resolved == null) {
      return _placeholderRowToItem(scenarioId, row,
          sources: sources, virtualIndex: display);
    }
    return EffectivePlaybackItem(
      media: resolved,
      scenarioId: scenarioId,
      origins: _originsForRow(sources, resolved.storageId, resolved.path,
          nodeId: int.tryParse(resolved.id) ?? -1,
          tagMemberIdsByTag: tagMemberIds),
      explicit: (row.flags & QueueRowFlags.explicit) != 0,
      duplicated: row.occurrenceIndex > 0,
      available: true,
      virtualIndex: display,
      occurrenceId: PlaybackOccurrenceId(
        storageId: resolved.storageId,
        path: resolved.occurrencePath,
        occurrenceIndex: row.occurrenceIndex,
      ),
    );
  }

  /// The existing FILE node for `storageId:path`, or null when it vanished.
  ///
  /// A SAF single-picked file has an EMPTY path, so the occurrence stores its
  /// document `uri` as the path (see [MediaNode.occurrencePath]); when the path
  /// lookup misses and the value is a SAF media uri, fall back to a uri probe so
  /// the row still round-trips.
  Future<MediaNode?> _mediaNodeFor(String storageId, String path) async {
    final nodes =
        await nodeRepo.nodesByMediaKeys({canonicalKey(storageId, path)});
    if (nodes.isNotEmpty) return nodes.first;
    if (isSafMediaUri(path)) {
      final byUri = await nodeRepo.nodesByUris({path});
      if (byUri.isNotEmpty) return byUri.first;
    }
    return null;
  }

  /// The DISPLAY position of [element] under [scenarioId]'s persisted view.
  ///
  /// Occurrence recovery is the only index read that starts from an element
  /// ordinal instead of a display position, so it has to run the same
  /// permutation the page read does — otherwise a recovered row would report
  /// the pre-shuffle slot and the locate/`rowInCurrentPage` would center on a
  /// page that does not hold it.
  Future<int> _displayIndexOf({
    required _IndexRowSource source,
    required String scenarioId,
    required int element,
    PlaybackOrder? order,
    int? shuffleSeed,
    SortDirection? sortDirection,
  }) async {
    final scenario = await repo.getScenario(scenarioId);
    final state = await repo.getState(scenarioId);
    final effectiveOrder = order ?? scenario?.order ?? PlaybackOrder.sequential;
    final seed = shuffleSeed ?? state?.shuffleSeed;
    final shuffled = effectiveOrder == PlaybackOrder.shuffled && seed != null;
    final direction = sortDirection ?? scenario?.sortDirection ?? SortDirection.asc;
    final axis = _ElementAxis(
      count: await source.elementCount(),
      shuffled: shuffled,
      reverse: shuffled && direction == SortDirection.desc,
      seed: seed,
    );
    return axis.displayOf(element);
  }

  /// Legacy occurrence recovery: materializes the view's element list and
  /// returns the row that carries [occurrence]. Returns null when excluded or
  /// absent.
  ///
  /// [order] / [shuffleSeed] / [sortDirection] describe the VIEW being read,
  /// exactly as in [resolveItemByOccurrenceFor].
  Future<EffectivePlaybackItem?> _resolveItemByOccurrenceLegacy({
    required String scenarioId,
    required PlaybackOccurrenceId occurrence,
    PlaybackOrder? order,
    int? shuffleSeed,
    SortDirection? sortDirection,
  }) async {
    final scenario = await repo.getScenario(scenarioId);
    final sources = await repo.getSources(scenarioId);
    final items = await repo.getExplicitItems(scenarioId);
    final exclusions = await repo.getExcludeRules(scenarioId);
    final state = await repo.getState(scenarioId);

    final sortField = scenario?.sortField ?? ScenarioSortField.name;
    final effectiveDirection =
        sortDirection ?? scenario?.sortDirection ?? SortDirection.asc;
    final sourceInternalFirst = scenario?.sourceInternalFirst ?? false;

    // Keep the base segment order identical to [resolvePage] (asc when
    // shuffled) so occurrence recovery walks the same space.
    final effectiveOrder = order ?? scenario?.order ?? PlaybackOrder.sequential;
    final seed = shuffleSeed ?? state?.shuffleSeed;
    final shuffled = effectiveOrder == PlaybackOrder.shuffled && seed != null;
    final segmentDirection =
        shuffled ? SortDirection.asc : effectiveDirection;

    final segments = await _buildSegments(
      scenarioId: scenarioId,
      sources: sources,
      items: items,
      sortField: sortField,
      segmentDirection: segmentDirection,
      sourceInternalFirst: sourceInternalFirst,
      order: effectiveOrder,
    );

    final exclusionSet = await _buildExclusionSet(exclusions);
    final dedup = scenario?.duplicatePolicy == DuplicatePolicy.deduplicate;

    final total = _estimateTotal(segments);
    await _prepareSegments(segments, total);
    final base = await _collectBaseItems(
      segments: segments,
      sortField: sortField,
      direction: segmentDirection,
      grouped: sourceInternalFirst,
    );

    // The SAME element list the page read serves: base-order accepted stream,
    // merge groups folded into one element each, view permutation applied last.
    // Recovering from it means the reported `virtualIndex` is the position the
    // queue actually shows the row at — no separate (and easily divergent)
    // base→display mapping to keep in sync.
    final mat = await _materializeVm(
      baseItems: [...base.real, ...base.placeholders],
      exclusionSet: exclusionSet,
      dedup: dedup,
      shuffled: shuffled,
      seed: seed,
      sortDirection: effectiveDirection,
      vmRules: await _vmRulesFor(scenarioId),
    );

    // Canonical match: producers may persist `/a/b`, `//a/b` or `a/b` for the
    // same file (browser raw path vs resolver rendering); compare normalized.
    final wantedKey = canonicalKey(occurrence.storageId, occurrence.path);
    final wantedIndex = occurrence.occurrenceIndex;
    for (final element in mat.merged) {
      // A plain row answers with itself. A merged row answers when the wanted
      // occurrence is one of its members, and then keeps the FILE's identity
      // (mirroring the index-backed recovery) while carrying the GROUP's
      // display — composed title, totals and child list.
      final selfKey = canonicalKey(
          element.occurrenceId.storageId, element.occurrenceId.path);
      final isMember = element.virtualMerged &&
          element.vmChildren.any((c) =>
              c.mediaKey == wantedKey && c.occurrenceIndex == wantedIndex);
      final isSelf = selfKey == wantedKey &&
          element.occurrenceId.occurrenceIndex == wantedIndex;
      if (!isSelf && !isMember) continue;
      if (!element.virtualMerged) return element;

      final fileNodes = await nodeRepo.nodesByMediaKeys({wantedKey});
      final fileNode = fileNodes.isEmpty ? null : fileNodes.first;
      return element.copyWith(
        // The composed title rides on the FILE's own node, so `mediaKey`
        // identifies what was asked for while the row still reads as the
        // merged video.
        media: fileNode == null
            ? element.media
            : fileNode.copyWith(name: element.media.name),
        occurrenceId: PlaybackOccurrenceId(
          storageId: occurrence.storageId,
          path: occurrence.path,
          occurrenceIndex: wantedIndex,
        ),
        duplicated: wantedIndex > 0,
      );
    }
    return null;
  }

  /// Collects the ENTIRE effective stream (exclusions + dedup applied) in the
  /// scenario's BASE resolve order, bounded by [maxItems].
  ///
  /// Additive API for derived views (e.g. tag_play): callers get the same
  /// item sequence a full pagination walk would produce, optionally narrowed
  /// to [mediaKeyFilter] (canonical `storageId:path`). Occurrence indices are
  /// assigned over the UNFILTERED effective stream so identities stay
  /// consistent with [resolveItemByOccurrenceFor].
  Future<List<EffectivePlaybackItem>> collectEffectiveItems({
    required String scenarioId,
    int maxItems = 100000,
    Set<String>? mediaKeyFilter,
  }) async {
    final sources = await repo.getSources(scenarioId);
    final items = await repo.getExplicitItems(scenarioId);
    final exclusions = await repo.getExcludeRules(scenarioId);

    final sortField = ScenarioSortField.name; // base order only
    const segmentDirection = SortDirection.asc;
    const sourceInternalFirst = true;

    final segments = <_Segment>[];
    for (final source in sources) {
      final provider = providers[source.sourceKind];
      if (provider == null) continue;
      // A tag source spans storages and the provider contract is
      // single-storage: expand it per contributing storage exactly like the
      // queue path (the synthetic rows keep the parent id). The tag view and
      // the preview read through here, and a raw tag row resolved to nothing.
      final tagId = source.tagId;
      final rows =
          source.sourceKind == ScenarioSourceKind.tagMembers && tagId != null
              ? [
                  for (final storageId
                      in (await _tagMemberStorages(tagId)).toList()..sort())
                    source.copyWith(
                      storageId: storageId,
                      path: '',
                      recursive: true,
                    ),
                ]
              : [source];
      for (final row in rows) {
        final count = await provider.count(row, nodeRepo);
        if (count <= 0) continue;
        segments.add(_SourceSegment(
          source: row,
          provider: provider,
          count: count,
          nodeRepo: nodeRepo,
          sortField: sortField,
          sortDirection: segmentDirection,
          sourceInternalFirst: sourceInternalFirst,
        ));
      }
    }
    if (items.isNotEmpty) {
      segments.add(await _ExplicitSegment.build(
        items,
        nodeRepo,
        scenarioId,
        sortField: sortField,
        sortDirection: segmentDirection,
      ));
    }

    final space = _VirtualSpace(segments);
    final exclusionSet = await _buildExclusionSet(exclusions);
    final total = _estimateTotal(segments);
    final dedup = true;

    final out = <EffectivePlaybackItem>[];
    final seenKeys = <String>{};
    final occurrenceCounts = <String, int>{};
    for (var index = 0; index < total; index++) {
      if (out.length >= maxItems) break;
      final item = await space.resolve(index);
      if (item == null) continue;
      if (exclusionSet.isExcluded(item)) continue;
      final key =
          canonicalKey(item.occurrenceId.storageId, item.occurrenceId.path);
      if (dedup && !seenKeys.add(key)) continue;
      final occurrence = occurrenceCounts.update(
        key,
        (v) => v + 1,
        ifAbsent: () => 0,
      );
      if (mediaKeyFilter != null && !mediaKeyFilter.contains(key)) continue;
      out.add(item.copyWith(
        occurrenceId: item.occurrenceId.copyWith(occurrenceIndex: occurrence),
        duplicated: occurrence > 0,
        virtualIndex: index,
      ));
    }
    return out;
  }

  // ── Internals ──

  int _estimateTotal(List<_Segment> segments) {
    var total = 0;
    for (final segment in segments) {
      total += segment.count;
    }
    return total;
  }

  Future<_ExclusionSet> _buildExclusionSet(List<ScenarioExcludeRule> exclusions) async {
    final mediaKeys = <String, Set<String>>{};
    final dirRules = <String, List<_DirRule>>{};
    final sourceMediaKeys = <String, Set<String>>{};
    final sourceDirRules = <String, List<_DirRule>>{};
    for (final rule in exclusions) {
      if (rule.scope == ExcludeScope.source) {
        final sourceKey = '${rule.storageId}:${rule.sourceId}';
        if (rule.kind == ExcludeRuleKind.media) {
          sourceMediaKeys
              .putIfAbsent(sourceKey, () => <String>{})
              // .add(pathConv(rule.path).join('/'));  // legacy: slash-dependent
              .add(canonicalDbPath(rule.path)); // unified canonical form
        } else {
          sourceDirRules.putIfAbsent(sourceKey, () => <_DirRule>[]).add(_DirRule(
                // path: rule.path,  // legacy: slash-dependent
                path: canonicalDbPath(rule.path), // unified canonical form
                recursive: rule.recursive,
                sourceId: rule.sourceId,
              ));
        }
      } else {
        if (rule.kind == ExcludeRuleKind.media) {
          mediaKeys
              .putIfAbsent(rule.storageId, () => <String>{})
              // .add(pathConv(rule.path).join('/'));  // legacy: slash-dependent
              .add(canonicalDbPath(rule.path)); // unified canonical form
        } else {
          dirRules.putIfAbsent(rule.storageId, () => <_DirRule>[]).add(_DirRule(
                // path: rule.path,  // legacy: slash-dependent
                path: canonicalDbPath(rule.path), // unified canonical form
                recursive: rule.recursive,
                sourceId: rule.sourceId,
              ));
        }
      }
    }
    return _ExclusionSet(
      mediaKeys: mediaKeys,
      dirRules: dirRules,
      sourceMediaKeys: sourceMediaKeys,
      sourceDirRules: sourceDirRules,
    );
  }
}

// ── Cached resolutions ──

/// One scenario's fully materialized persisted-config view, reused across
/// pages / locate / group derivation until its signature changes.
class _ResolvedStreamCache {
  final String scenarioId;
  final String signature;

  /// Accept-filtered resolve-order stream (pre-overlay).
  final List<EffectivePlaybackItem> merged;

  /// Merge groups derived from [merged]'s pre-overlay stream.
  final VmStreamGroups groups;

  /// canonical mediaKey → the first segment's real occurrence.
  final Map<String, PlaybackOccurrenceId> representative;

  const _ResolvedStreamCache({
    required this.scenarioId,
    required this.signature,
    required this.merged,
    required this.groups,
    required this.representative,
  });
}

/// Output of [_ScenarioResolver._materializeVm]: the walked stream, the
/// display-merged list, its groups and the representative occurrence map.
class _VmMaterialization {
  final List<EffectivePlaybackItem> stream;
  final List<EffectivePlaybackItem> merged;
  final VmStreamGroups groups;
  final Map<String, PlaybackOccurrenceId> representative;

  const _VmMaterialization({
    required this.stream,
    required this.merged,
    required this.groups,
    required this.representative,
  });
}

// ── Virtual index space ──

/// The append action a pinned explicit row belongs to (decision 0009).
///
/// One append action = one block. A batch carries its `batchId`; a legacy
/// single add does not, so the shared `created_at` second identifies it. Rows
/// written before the column existed group under `legacy` (one block, sorted by
/// the base comparator, exactly the pre-0009 order).
String _appendGroupKey(ScenarioExplicitItem item) {
  final batch = item.batchId;
  if (batch != null && batch.isNotEmpty) return 'b:$batch';
  final at = item.createdAt;
  return at == null ? 'legacy' : 't:${at.millisecondsSinceEpoch ~/ 1000}';
}

/// Recency of one append block: its newest row's `created_at`.
DateTime? _groupAppendAt(List<ScenarioExplicitItem> group) {
  DateTime? newest;
  for (final item in group) {
    final at = item.createdAt;
    if (at == null) continue;
    if (newest == null || at.isAfter(newest)) newest = at;
  }
  return newest;
}

/// Orders two append blocks by recency; a missing timestamp is the oldest.
int _compareAppendAt(DateTime? a, DateTime? b) {
  if (a == null && b == null) return 0;
  if (a == null) return -1;
  if (b == null) return 1;
  return a.compareTo(b);
}

/// The concatenated virtual index space of a scenario: [source segments...,
/// explicit segment].
class _VirtualSpace {
  final List<_Segment> segments;

  _VirtualSpace(this.segments);

  Future<EffectivePlaybackItem?> resolve(int index) async {
    if (index < 0) return null;
    int local = index;
    for (final segment in segments) {
      if (local < segment.count) {
        return segment.resolve(local);
      }
      local -= segment.count;
    }
    return null;
  }
}

sealed class _Segment {
  final int count;
  const _Segment(this.count);

  /// Head/tail pinning used by the custom order; null = ordinary middle.
  ScenarioPlacement? get scenarioPlacement => null;

  /// When this block's append action landed (the custom head/tail ordering key,
  /// decision 0009). Null = no recency (the row predates the column), read as
  /// the oldest possible block.
  DateTime? get appendAt => null;

  Future<EffectivePlaybackItem?> resolve(int localIndex);
}

class _SourceSegment extends _Segment {
  final ScenarioSource source;
  final ScenarioSourceProvider provider;
  final ScenarioSortField sortField;
  final SortDirection sortDirection;
  final bool sourceInternalFirst;
  final MediaNodeRepository nodeRepo;

  /// Head/tail pinning used by the custom order; null = ordinary middle.
  @override
  final ScenarioPlacement? scenarioPlacement;

  /// The source's append time (custom block order, decision 0009).
  @override
  final DateTime? appendAt;

  /// Window size and per-window LRU depth. A shuffled full walk jumps between
  /// pseudo-random offsets; retaining a few windows (instead of one) keeps
  /// those jumps from re-fetching the same 200 rows on every item when the
  /// stream is too large to materialize (total > [kResolveCacheMaxItems]).
  ///
  /// Cost on a low-end phone: each window holds up to 200 `MediaNode`s
  /// (~1-2 KB each) = ~200-400 KB, so 6 windows ~= 1.2-2.4 MB transient —
  /// trivial next to the 15 MB materialized-stream bound and released as soon
  /// as paging moves on.
  static const int _windowSize = 200;
  static const int _windowLruDepth = 6;

  /// Fully materialized rows when the whole stream fits the cache budget.
  /// Null means the segment stays lazy (rolling window / LRU).
  List<MediaNode>? _all;

  final Map<int, List<MediaNode>> _windows = <int, List<MediaNode>>{};

  _SourceSegment({
    required this.source,
    required this.provider,
    required this.sortField,
    required this.sortDirection,
    required this.sourceInternalFirst,
    required this.nodeRepo,
    required int count,
    this.scenarioPlacement,
    this.appendAt,
  }) : super(count);

  /// Pulls the entire segment into memory in one sequential sweep so a full
  /// walk costs one fetch per window instead of one per accessed item.
  Future<void> materialize() async {
    if (_all != null) return;
    final out = <MediaNode>[];
    var offset = 0;
    while (offset < count) {
      final window = await provider.fetch(
        source,
        nodeRepo,
        offset: offset,
        count: _windowSize,
        sortField: sortField,
        sortDirection: sortDirection,
        sourceInternalFirst: sourceInternalFirst,
      );
      if (window.isEmpty) break;
      out.addAll(window);
      offset += window.length;
    }
    _all = out;
    _windows.clear();
  }

  @override
  Future<EffectivePlaybackItem?> resolve(int localIndex) async {
    final nodes = await _fetch(localIndex, 1);
    if (nodes.isEmpty) return null;
    return EffectivePlaybackItem(
      media: nodes.first,
      scenarioId: source.scenarioId,
      origins: [OriginReference(sourceId: source.id, sourceKind: source.sourceKind)],
      explicit: false,
      duplicated: false,
      available: true,
      virtualIndex: 0,
      occurrenceId: PlaybackOccurrenceId(
        storageId: nodes.first.storageId,
        path: nodes.first.occurrencePath,
      ),
    );
  }

  Future<List<MediaNode>> _fetch(int offset, int count) async {
    final all = _all;
    if (all != null) {
      if (offset < 0 || offset >= all.length) return const [];
      return all.skip(offset).take(count).toList();
    }
    if (offset < 0 || count <= 0) return const [];
    final windowOffset = offset ~/ _windowSize * _windowSize;
    final window = _windows[windowOffset] ??
        await _loadWindow(windowOffset);
    return window.skip(offset - windowOffset).take(count).toList();
  }

  Future<List<MediaNode>> _loadWindow(int windowOffset) async {
    final nodes = await provider.fetch(
      source,
      nodeRepo,
      offset: windowOffset,
      count: _windowSize,
      sortField: sortField,
      sortDirection: sortDirection,
      sourceInternalFirst: sourceInternalFirst,
    );
    _windows[windowOffset] = nodes;
    while (_windows.length > _windowLruDepth) {
      _windows.remove(_windows.keys.first);
    }
    return nodes;
  }
}

/// D28: a single-slot segment for an empty/missing [ScenarioSource]. It always
/// resolves to an `available: false` placeholder (greyed + un-tappable in the
/// queue/preview) and counts 1 toward totalItems, aligned with the
/// `_ExplicitSlot` placeholder policy.
class _SourcePlaceholderSegment extends _Segment {
  final ScenarioSource source;

  @override
  final ScenarioPlacement? scenarioPlacement;

  @override
  final DateTime? appendAt;

  _SourcePlaceholderSegment(
    this.source, {
    this.scenarioPlacement,
    this.appendAt,
  }) : super(1);

  @override
  Future<EffectivePlaybackItem?> resolve(int localIndex) async {
    if (localIndex != 0) return null;
    final segments = pathConv(source.path);
    final placeholder = MediaNode.file(
      id: '-1',
      storageId: source.storageId,
      path: segments,
      name: segments.isNotEmpty
          ? segments.last
          : vmLocalizations().vm_title_root_dir,
      mediaType: MediaType.unknown,
      isPresent: false,
    );
    return EffectivePlaybackItem(
      media: placeholder,
      scenarioId: source.scenarioId,
      origins: [
        OriginReference(sourceId: source.id, sourceKind: source.sourceKind),
      ],
      explicit: false,
      duplicated: false,
      available: false,
      virtualIndex: 0,
      occurrenceId: PlaybackOccurrenceId(
        storageId: source.storageId,
        path: source.path,
      ),
    );
  }
}

class _ExplicitSegment extends _Segment {
  final List<_ExplicitSlot> slots;

  @override
  final ScenarioPlacement? scenarioPlacement;

  /// The append action this batch belongs to (custom block order, 0009).
  @override
  final DateTime? appendAt;

  _ExplicitSegment({
    required this.slots,
    this.scenarioPlacement,
    this.appendAt,
  }) : super(slots.length);

  static Future<_ExplicitSegment> build(
    List<ScenarioExplicitItem> items,
    MediaNodeRepository nodeRepo,
    String scenarioId, {
    required ScenarioSortField sortField,
    required SortDirection sortDirection,
    ScenarioPlacement? scenarioPlacement,
    DateTime? appendAt,
  }) async {
    final slots = <_ExplicitSlot>[];
    for (final item in items) {
      final node = await _resolve(item, nodeRepo);
      slots.add(_ExplicitSlot(item: item, node: node));
    }
    // Explicit items are a plain list in the DB, so the sort must be applied
    // here — mirroring the DAO's ORDER BY exactly (nulls-last for the numeric
    // axes, direction on the primary only, ascending name→path tail) so an
    // explicit queue pages in the same order a folder source would.
    slots.sort((a, b) => _compareSlots(a, b, sortField, sortDirection));
    return _ExplicitSegment(
      slots: slots,
      scenarioPlacement: scenarioPlacement,
      appendAt: appendAt,
    );
  }

  /// DAO-parity comparator (see `MediaNodesDao._nullsLastTerms` /
  /// `_orderTailTerms`).
  static int _compareSlots(
    _ExplicitSlot a,
    _ExplicitSlot b,
    ScenarioSortField field,
    SortDirection direction,
  ) {
    final ascending = direction == SortDirection.asc;
    if (field == ScenarioSortField.name) {
      final byName = _slotName(a).compareTo(_slotName(b));
      if (byName != 0) return ascending ? byName : -byName;
      return a.item.path.compareTo(b.item.path);
    }
    final va = _slotNumeric(a, field);
    final vb = _slotNumeric(b, field);
    // `size`/`duration` 0 is "the lane could not stat it", exactly as the DAO
    // treats it (`_nullsLastTerms`: `col IS NULL OR col = 0`). Treating 0 as a
    // real value here made an explicit-item queue sort stat-less rows first
    // while the same rows in a folder source sorted last.
    final ua = _slotUnknown(va, field);
    final ub = _slotUnknown(vb, field);
    if (ua || ub) {
      // Unknown is ALWAYS last — never flipped by the direction.
      if (ua != ub) return ua ? 1 : -1;
      // Both unknown: the DAO still orders by the raw column, NULL first on
      // ascending. Mirror that so the two orderings cannot diverge.
      final raw = va == null
          ? (vb == null ? 0 : -1)
          : (vb == null ? 1 : va.compareTo(vb));
      if (raw != 0) return ascending ? raw : -raw;
      return _slotTail(a, b, field);
    }
    final byValue = va!.compareTo(vb!);
    if (byValue != 0) return ascending ? byValue : -byValue;
    return _slotTail(a, b, field);
  }

  static bool _slotUnknown(int? value, ScenarioSortField field) {
    if (value == null) return true;
    final zeroIsUnknown = field == ScenarioSortField.sizeInBytes ||
        field == ScenarioSortField.durationMs;
    return zeroIsUnknown && value == 0;
  }

  /// Ascending total-order tail, kept ascending in both directions.
  static int _slotTail(
    _ExplicitSlot a,
    _ExplicitSlot b,
    ScenarioSortField field,
  ) {
    if (field != ScenarioSortField.name) {
      final byName = _slotName(a).compareTo(_slotName(b));
      if (byName != 0) return byName;
    }
    return a.item.path.compareTo(b.item.path);
  }

  static String _slotName(_ExplicitSlot slot) {
    final node = slot.node;
    if (node != null) {
      // The stored natural key — the same column SQL orders by.
      return node.naturalNameValue;
    }
    // Missing node: fall back to the stored path's last segment.
    final segments = pathConv(slot.item.path);
    return naturalSortKey(segments.isEmpty ? slot.item.path : segments.last);
  }

  static int? _slotNumeric(_ExplicitSlot slot, ScenarioSortField field) {
    final node = slot.node;
    if (node == null) return null;
    return switch (field) {
      ScenarioSortField.modifiedAt => node.modifiedAt?.millisecondsSinceEpoch,
      ScenarioSortField.durationMs =>
        node.maybeMap(file: (f) => f.durationMs, orElse: () => null),
      ScenarioSortField.sizeInBytes =>
        node.maybeMap(file: (f) => f.sizeInBytes, orElse: () => null),
      ScenarioSortField.name => null,
    };
  }

  static Future<MediaNode?> _resolve(
    ScenarioExplicitItem item,
    MediaNodeRepository nodeRepo,
  ) async {
    // A8: mediaId first, (storageId, path) fallback.
    final segments = pathConv(item.path);
    return nodeRepo.getNodeByPath(storageId: item.storageId, path: segments);
  }

  @override
  Future<EffectivePlaybackItem?> resolve(int localIndex) {
    if (localIndex < 0 || localIndex >= slots.length) {
      return Future.value(null);
    }
    return Future.value(slots[localIndex].toEffective());
  }
}

class _ExplicitSlot {
  final ScenarioExplicitItem item;
  final MediaNode? node;

  const _ExplicitSlot({required this.item, this.node});

  EffectivePlaybackItem toEffective() {
    if (node != null) {
      return EffectivePlaybackItem(
        media: node!,
        scenarioId: item.scenarioId,
        origins: const [],
        explicit: true,
        duplicated: false,
        available: true,
        virtualIndex: 0,
        occurrenceId: PlaybackOccurrenceId(
          storageId: item.storageId,
          path: node!.occurrencePath,
        ),
      );
    }
    final segments = pathConv(item.path);
    final placeholder = MediaNode.file(
      id: '-1',
      storageId: item.storageId,
      path: segments,
      name: segments.isNotEmpty ? segments.last : item.path,
      mediaType: MediaType.unknown,
      isPresent: false,
    );
    return EffectivePlaybackItem(
      media: placeholder,
      scenarioId: item.scenarioId,
      origins: const [],
      explicit: true,
      duplicated: false,
      available: false,
      virtualIndex: 0,
      occurrenceId: PlaybackOccurrenceId(
        storageId: item.storageId,
        path: item.path,
      ),
    );
  }
}

class _DirRule {
  final String path;
  final bool recursive;
  final int? sourceId;

  const _DirRule({required this.path, required this.recursive, this.sourceId});
}

class _ExclusionSet {
  final Map<String, Set<String>> mediaKeys;
  final Map<String, List<_DirRule>> dirRules;
  final Map<String, Set<String>> sourceMediaKeys;
  final Map<String, List<_DirRule>> sourceDirRules;

  const _ExclusionSet({
    required this.mediaKeys,
    required this.dirRules,
    required this.sourceMediaKeys,
    required this.sourceDirRules,
  });

  bool isExcluded(EffectivePlaybackItem item) {
    final storageId = item.media.storageId;
    final itemSegs = item.media.path;
    // final fullPath = itemSegs.join('/');  // legacy: slash-dependent
    final fullPath = canonicalDbPath(itemSegs.join('/')); // unified canonical form

    if (_matchMedia(mediaKeys[storageId], fullPath)) return true;
    if (_matchDir(dirRules[storageId], itemSegs)) return true;

    // Source-scope rules only prune items whose origin includes that source.
    for (final origin in item.origins) {
      if (_matchMedia(sourceMediaKeys['$storageId:${origin.sourceId}'], fullPath)) {
        return true;
      }
      if (_matchDir(sourceDirRules['$storageId:${origin.sourceId}'], itemSegs)) {
        return true;
      }
    }
    return false;
  }

  static bool _matchMedia(Set<String>? keys, String fullPath) {
    return keys != null && keys.contains(fullPath);
  }

  static bool _matchDir(List<_DirRule>? rules, List<String> itemSegs) {
    if (rules == null) return false;
    for (final rule in rules) {
      if (_isUnder(itemSegs, pathConv(rule.path), rule.recursive)) return true;
    }
    return false;
  }

  static bool _isUnder(List<String> itemSegs, List<String> dirSegs, bool recursive) {
    if (dirSegs.isEmpty) return true;
    if (itemSegs.length < dirSegs.length) return false;
    for (var i = 0; i < dirSegs.length; i++) {
      if (itemSegs[i] != dirSegs[i]) return false;
    }
    if (itemSegs.length == dirSegs.length) return true;
    if (recursive) return true;
    return itemSegs.length == dirSegs.length + 1;
  }
}

/// The encoded blobs of one shared-order index, ready to persist.
class _SharedIndexBlobs {
  const _SharedIndexBlobs({
    required this.baseCount,
    required this.slices,
    required this.accepted,
    required this.absorbed,
    required this.groupRows,
    required this.placeholders,
    required this.occurrence,
    required this.flags,
    this.elementOrder,
  });

  final int baseCount;
  final Uint8List slices;
  final Uint8List accepted;
  final Uint8List absorbed;
  final Uint8List groupRows;
  final Uint8List placeholders;
  final Uint8List occurrence;
  final Uint8List flags;

  /// Element-axis permutation (VM rows sorted by their DISPLAYED totals), or
  /// null for the identity permutation.
  final Uint8List? elementOrder;
}

/// The set of SHARED ORDERS a build merges over.
///
/// A shared order is one storage's full file order (`media_orders`), built by
/// `SharedMediaOrder` from the DAO's ORDER BY. This scope resolves a node to its
/// position inside its storage's order — what turns the globally sorted item
/// list into the `(stream, rank)` sequence the merged encoding stores.
///
/// [streamStorages] is a STABLE order (sorted storage ids), so two builds of the
/// same scenario produce byte-identical blobs.
class _SharedOrderScope {
  _SharedOrderScope._({
    required this.orderKeyOf,
    required this.orderOf,
    required this.positionOf,
    required this.mediaRevOf,
    required this.streamStorages,
  }) : _streamIndexOf = {
          for (var i = 0; i < streamStorages.length; i++) streamStorages[i]: i,
        };

  final Map<String, String> orderKeyOf;
  final Map<String, Int32List> orderOf;
  final Map<String, Map<int, int>> positionOf;
  final Map<String, int> mediaRevOf;

  /// Distinct storages contributing to the base order, in encoding order.
  final List<String> streamStorages;

  final Map<String, int> _streamIndexOf;

  int? streamIndexOf(String storageId) => _streamIndexOf[storageId];

  int? positionOfNode(String storageId, int nodeId) =>
      positionOf[storageId]?[nodeId];

  /// Builds the orders for every storage the scenario touches: its sources'
  /// storages AND the storages of its explicit items (an explicit file is a
  /// `media_nodes` row of its own storage, which no source need cover).
  static Future<_SharedOrderScope?> prepare({
    required List<_Segment> segments,
    required MediaNodeRepository nodeRepo,
    required List<MediaType> mediaTypes,
    required ScenarioSortField sortField,
    required SortDirection sortDirection,
    required bool sourceInternalFirst,
    required MediaOrderDao orderDao,
    required Future<int> Function(String storageId) revisionOf,
  }) async {
    final storageIds = <String>{};
    final extraTypes = <MediaType>{};
    for (final segment in segments) {
      if (segment is _SourceSegment) {
        storageIds.add(segment.source.storageId);
      } else if (segment is _ExplicitSegment) {
        for (final slot in segment.slots) {
          final node = slot.node;
          storageIds.add(node?.storageId ?? slot.item.storageId);
          if (node != null) {
            extraTypes.add(
                node.maybeMap(file: (f) => f.mediaType, orElse: () => null) ??
                    MediaType.unknown);
          }
        }
      }
    }
    if (storageIds.isEmpty) return null;
    // An explicit file can be a media type the browse scope excludes (an audio
    // file added while scoped to video). Ordering a SUPERSET is harmless — the
    // base order only consumes positions — whereas omitting the type would make
    // the item unrepresentable and silently cost the whole scenario its index.
    final types = <MediaType>{...mediaTypes, ...extraTypes}.toList();

    final orderKeyOf = <String, String>{};
    final orderOf = <String, Int32List>{};
    final positionOf = <String, Map<int, int>>{};
    final mediaRevOf = <String, int>{};
    for (final storageId in storageIds) {
      final key = SharedMediaOrder.orderKey(
        storageId: storageId,
        sortField: sortField,
        sortDirection: sortDirection,
        pathGroupFirst: sourceInternalFirst,
        mediaTypes: types,
      );
      orderKeyOf[storageId] = key;
      final rev = await revisionOf(storageId);
      mediaRevOf[storageId] = rev;
      // Reuse the shared order only when it was built against the SAME media
      // revision: a stale order would map ranks to the wrong nodes.
      var order = await orderDao.read(key, mediaRev: rev);
      if (order == null) {
        order = await SharedMediaOrder.build(
          nodeRepo,
          storageId: storageId,
          sortField: sortField,
          sortDirection: sortDirection,
          pathGroupFirst: sourceInternalFirst,
          mediaTypes: types,
        );
        try {
          await orderDao.write(key, mediaRev: rev, ids: order);
        } catch (e) {
          // Caching the order is an optimization; a write failure must not cost
          // the shared index itself.
          _log.w('shared order cache write failed ($key): $e');
        }
      }
      orderOf[storageId] = order;
      positionOf[storageId] = {
        for (var i = 0; i < order.length; i++) order[i]: i,
      };
      // Bounded cache: this is the only place that knows a storage's current
      // revision, so it is also the only place that can tell which stored
      // orders are dead. Bookkeeping only — never fail the build over it.
      final prefix = SharedMediaOrder.scopePrefix(storageId);
      try {
        await orderDao.pruneStale(keyPrefix: prefix, currentRev: rev);
        await orderDao.pruneToRecent(keyPrefix: prefix);
      } catch (e) {
        _log.w('shared order cache prune failed ($prefix): $e');
      }
    }
    return _SharedOrderScope._(
      orderKeyOf: orderKeyOf,
      orderOf: orderOf,
      positionOf: positionOf,
      mediaRevOf: mediaRevOf,
      streamStorages: storageIds.toList()..sort(),
    );
  }
}

/// The scenario's base items split by representability.
///
/// [real] is the globally sorted media (sources + explicit files); [placeholders]
/// are the rows with no node (empty/missing source, vanished explicit file),
/// kept in segment order and appended after [real].
///
/// [blocks] is non-null only for the custom order: the same [real] rows split
/// into their append blocks, in order (decision 0011). The persisted index uses
/// it to store the queue as a block sequence instead of one global merge.
class _BaseCollection {
  const _BaseCollection({
    required this.real,
    required this.placeholders,
    this.blocks,
  });

  final List<EffectivePlaybackItem> real;
  final List<EffectivePlaybackItem> placeholders;
  final List<_BaseBlock>? blocks;
}

/// One append block of a custom queue: the segment it came from plus its rows in
/// block order (decision 0011).
class _BaseBlock {
  const _BaseBlock(this.segment, this.items);

  /// The segment this block came from, or null for the ordinary middle (a
  /// global interleave of several segments stored as one merged block).
  final _Segment? segment;
  final List<EffectivePlaybackItem> items;
}

/// A decoded shared-order index: the base order plus the visible-row overlay.
class _SharedIndex {
  _SharedIndex({
    required this.base,
    required this.overlay,
    this.elementOrder,
  });

  final BaseOrderView base;
  final SharedRowOverlay overlay;

  /// Element ordinal → anchor rank when the VM view sorts rows by their
  /// DISPLAYED totals; null means the identity permutation (rank order).
  final Int32List? elementOrder;
}

/// The queue's ONE index space: display position ⇄ element ordinal.
///
/// An ELEMENT is one visible row — an ordinary file, or a whole VM group (its
/// members never take part on their own). Elements sit in the scenario's BASE
/// order, and [elementAt] permutes that element sequence for the view being
/// read, so a shuffled view shuffles elements — not base ranks.
///
/// That distinction is the shuffle fix: permuting ranks scattered a group's
/// absorbed slots across page windows and labelled every row with the rank it
/// happened to land on (6,1,4,2,7,…), so the leading number, the locate and
/// the tapped page all disagreed. On the element axis
/// `virtualIndex == display position == row number - 1` in EVERY view.
class _ElementAxis {
  _ElementAxis({
    required this.count,
    required bool shuffled,
    required bool reverse,
    required int? seed,
  })  : engine = shuffled && seed != null ? FeistelShuffle(seed, count) : null,
        _reverse = shuffled && seed != null && reverse;

  /// Element count of the view — also the page total (`totalItems`).
  final int count;

  /// Permutation over [count] elements, or null when the view is not shuffled.
  final FeistelShuffle? engine;

  final bool _reverse;

  /// Display position → element ordinal (0-based, both in `[0, [count])`).
  int elementAt(int display) {
    final e = engine;
    if (e == null || count <= 1) return display;
    // desc walks the same permutation backwards, so it is the exact reversal.
    return _reverse ? e.forward(count - 1 - display) : e.forward(display);
  }

  /// Element ordinal → display position: the inverse of [elementAt].
  int displayOf(int element) {
    final e = engine;
    if (e == null || count <= 1) return element;
    return _reverse ? count - 1 - e.inverse(element) : e.inverse(element);
  }
}

/// The row/member source of an index-backed read.
///
/// Everything an index-backed read serves comes from the decoded shared index,
/// so the item reconstruction is written once and can only be fed one shape.
abstract class _IndexRowSource {
  /// Accepted base count (the queue's rank space).
  Future<int> totalCount();

  /// Number of VISIBLE rows — the ELEMENT axis the queue pages and numbers on.
  ///
  /// A VM group absorbs its members' ranks, so this is [totalCount] minus the
  /// absorbed slots: one ordinary file is one element, one group is one
  /// element. Paging, `totalItems` and `virtualIndex` are all expressed in
  /// this space; the rank space stays the persisted representation.
  Future<int> elementCount();

  /// The element ordinal (0-based) of the visible row at [rank], or null when
  /// [rank] is absorbed into a group anchored elsewhere.
  Future<int?> elementIndexOfRank(int rank);

  /// The anchor rank of the visible row at element ordinal [element] (the
  /// inverse of [elementIndexOfRank]), or null when it is out of range.
  Future<int?> rankAtOrdinal(int ordinal);

  /// The visible rows at [ranks], keyed by rank (absent = absorbed slot).
  Future<Map<int, QueueEntryRow>> rowsAtRanks(List<int> ranks);

  /// The rule-ordered members of [groupId].
  Future<List<GroupMemberRow>> membersOf(String groupId);

  /// The anchor rank of the row covering ([mediaNodeId], [occurrenceIndex]) —
  /// either a plain file row or the group row whose members include it. Null
  /// when the occurrence is absent from the generation.
  Future<int?> anchorRankOfOccurrence({
    required int mediaNodeId,
    required int occurrenceIndex,
  });

  /// The group headers for the VM search list, ordered by anchor rank: group
  /// identity, chunk shape + totals, and the first/last VISIBLE member's file
  /// fields.
  Future<List<GroupHeaderRow>> groupHeaders();

  /// The scenario rows whose file is a member of [tagId]: file rows whose node
  /// is a member, plus group rows ANY of whose members is a member (the "宽松"
  /// policy — the tag only decides visibility, the whole group surfaces),
  /// DISTINCT and ordered by anchor rank.
  ///
  /// [memberNodeIds] resolves the tag's membership (node ids, optional added-at
  /// cutoff).
  Future<List<QueueEntryRow>> tagMemberRows({
    required int tagId,
    required Future<List<int>> Function() memberNodeIds,
    DateTime? addedAfter,
  });

  /// Per-tag count of the scenario's NON-GROUP rows whose file is a tag member
  /// (OCCURRENCES, not distinct nodes).
  ///
  /// [membersByTag] supplies `(tagId, nodeId)` pairs.
  Future<Map<int, int>> tagIntersectionCounts({
    required Future<List<({int tagId, int nodeId})>> Function() membersByTag,
    DateTime? addedAfter,
  });

  /// The group's identity: rule id (null when the rule is gone), anchor root and
  /// chunk number; the defaults are the "rule deleted" degrade values.
  Future<({String? ruleId, String anchorRoot, int displaySeq})> identityOf(
      String groupId);
}

/// [_IndexRowSource] over the shared-order overlay (v44). Rows, members and the
/// group identity all live in the decoded index, so a page read costs no table
/// round trips at all.
class _SharedRowSource implements _IndexRowSource {
  _SharedRowSource(this._index, this._nodeRepo);

  final _SharedIndex _index;
  final MediaNodeRepository _nodeRepo;

  /// Groups resolved per batch when synthesizing headers.
  ///
  /// Bounds peak memory: a 500k scenario chunked 3-to-a-group has ~170k groups,
  /// so resolving every representative node up front would materialize the
  /// library several times over. Only the batch's first/last member ids are
  /// fetched, and the nodes are dropped before the next batch.
  static const int _headerBatch = 2000;

  /// Reverse of [_index.elementOrder] (rank → element ordinal), built lazily.
  ///
  /// `-1` marks an absorbed rank (no element of its own).
  late final Int32List _rankToOrdinal = _buildRankToOrdinal();

  Int32List _buildRankToOrdinal() {
    final baseCount = _index.overlay.baseCount;
    final out = Int32List.fromList(List<int>.filled(baseCount, -1));
    final order = _index.elementOrder;
    if (order == null) return out;
    for (var ordinal = 0; ordinal < order.length; ordinal++) {
      final rank = order[ordinal];
      if (rank >= 0 && rank < baseCount) out[rank] = ordinal;
    }
    return out;
  }

  @override
  Future<int> totalCount() async => _index.overlay.baseCount;

  @override
  Future<int> elementCount() async {
    final overlay = _index.overlay;
    return overlay.baseCount - overlay.absorbed.count;
  }

  @override
  Future<int?> elementIndexOfRank(int rank) async {
    final overlay = _index.overlay;
    if (rank < 0 || rank >= overlay.baseCount) return null;
    if (overlay.absorbed[rank]) return null;
    final order = _index.elementOrder;
    if (order != null) {
      final ordinal = _rankToOrdinal[rank];
      return ordinal < 0 ? null : ordinal;
    }
    // `rank - absorbed.rank(rank)` counts the visible rows before this rank,
    // which is exactly its element ordinal (O(1) table lookup).
    return rank - overlay.absorbed.rank(rank);
  }

  @override
  Future<Map<int, QueueEntryRow>> rowsAtRanks(List<int> ranks) async {
    final out = <int, QueueEntryRow>{};
    for (final rank in ranks) {
      final row = _index.overlay.rowAt(_index.base, rank);
      if (row != null) out[rank] = row;
    }
    return out;
  }

  @override
  Future<List<GroupMemberRow>> membersOf(String groupId) async =>
      _index.overlay.groupById(groupId)?.toMemberRows() ?? const [];

  @override
  Future<int?> rankAtOrdinal(int ordinal) async {
    final overlay = _index.overlay;
    if (ordinal < 0) return null;
    final visible = overlay.baseCount - overlay.absorbed.count;
    if (ordinal >= visible) return null;
    final order = _index.elementOrder;
    if (order != null) {
      final rank = order[ordinal];
      return rank >= 0 && rank < overlay.baseCount && !overlay.absorbed[rank]
          ? rank
          : null;
    }
    // `r - absorbed.rank(r)` is the number of visible rows BEFORE r. It grows by
    // 0 or 1 per rank, so the ordinal-th visible row is the smallest r where it
    // equals `ordinal` — an O(log n) search instead of the DAO's OFFSET scan.
    var lo = 0;
    var hi = overlay.baseCount - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (mid - overlay.absorbed.rank(mid) < ordinal) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    // A group row never sits on an absorbed rank, but stay defensive: walk to
    // the next visible rank (at most one group's worth) rather than return one.
    while (lo < overlay.baseCount && overlay.absorbed[lo]) {
      lo++;
    }
    return lo < overlay.baseCount ? lo : null;
  }

  @override
  Future<int?> anchorRankOfOccurrence({
    required int mediaNodeId,
    required int occurrenceIndex,
  }) async {
    final overlay = _index.overlay;
    // A plain file row wins, mirroring the v43 query's two steps. The base order
    // locates the node itself (a slice scan for the bitmap form, a stream scan
    // for the merged form), so this needs no materialization of the whole
    // accepted order (which at 500k would be a 2 MB allocation per call).
    for (final rank in _index.base.acceptedRanksOfNode(mediaNodeId)) {
      if (overlay.absorbed[rank]) continue; // folded into a group row
      if ((overlay.occurrence[rank] ?? 0) != occurrenceIndex) continue;
      return rank;
    }
    // …otherwise the group row whose members cover it.
    for (final group in overlay.groupRows) {
      for (var i = 0; i < group.members.length; i++) {
        if (group.members[i] == mediaNodeId &&
            (group.memberOccurrence[i] ?? 0) == occurrenceIndex) {
          return group.anchorRank;
        }
      }
    }
    return null;
  }

  @override
  Future<({String? ruleId, String anchorRoot, int displaySeq})> identityOf(
      String groupId) async {
    final group = _index.overlay.groupById(groupId);
    if (group == null) return (ruleId: null, anchorRoot: '', displaySeq: 0);
    return (
      ruleId: group.ruleId,
      anchorRoot: group.rootPath,
      displaySeq: group.chunkNo,
    );
  }

  @override
  Future<List<GroupHeaderRow>> groupHeaders() async {
    final groups = _index.overlay.groupRows;
    if (groups.isEmpty) return const [];
    final out = <GroupHeaderRow>[];
    for (var start = 0; start < groups.length; start += _headerBatch) {
      final end = start + _headerBatch > groups.length
          ? groups.length
          : start + _headerBatch;
      final batch = groups.sublist(start, end);

      // The v43 header's MIN/MAX subqueries pick the first/last member that HAS
      // a node. A member id of -1 was never in this scenario's stream (the
      // padding preserves the rule's chunk shape), so it marks exactly the
      // members to skip — no existence query needed for the rest.
      final firstIdx = List<int>.filled(batch.length, -1);
      final lastIdx = List<int>.filled(batch.length, -1);
      final visibleIds = <int>{};
      for (var g = 0; g < batch.length; g++) {
        final members = batch[g].members;
        for (var i = 0; i < members.length; i++) {
          if (members[i] < 0) continue;
          if (firstIdx[g] < 0) firstIdx[g] = i;
          lastIdx[g] = i;
        }
        if (firstIdx[g] >= 0) {
          visibleIds.add(members[firstIdx[g]]);
          visibleIds.add(members[lastIdx[g]]);
        }
      }
      // BATCH-level skip: not one group in these 2000 has a visible member, so
      // there is nothing to query for and nothing to emit.
      if (visibleIds.isEmpty) continue;
      final nodes = await _nodeRepo.nodesByIds(visibleIds);

      for (var g = 0; g < batch.length; g++) {
        // GROUP-level skip: this one group has no visible member (the v43 header's
        // media_nodes join drops it the same way).
        if (firstIdx[g] < 0) continue;
        final group = batch[g];
        final firstNode = nodes[group.members[firstIdx[g]]];
        // A node that vanished after the build: the v43 join drops the group
        // too, and the media revision will invalidate this generation anyway.
        if (firstNode == null) continue;
        final lastNode = nodes[group.members[lastIdx[g]]] ?? firstNode;
        // `uri` / `width` / `height` live on the FILE variant, like the v43
        // query's `media_nodes` columns.
        final firstFile =
            firstNode.maybeMap(file: (f) => f, orElse: () => null);
        out.add(GroupHeaderRow(
          groupId: group.groupId,
          ruleId: group.ruleId,
          anchorRoot: group.rootPath,
          displaySeq: group.chunkNo,
          // The VM item's own segment count, which the -1 padding preserves.
          segmentCount: group.members.length,
          totalDurationMs: group.totalDurationMs,
          firstNodeId: group.members[firstIdx[g]],
          firstStorageId: firstNode.storageId,
          firstPath: firstNode.path.join('/'),
          firstUri: firstFile?.uri,
          firstName: firstNode.name,
          firstWidth: firstFile?.width,
          firstHeight: firstFile?.height,
          firstOccurrenceIndex: group.memberOccurrence[firstIdx[g]] ?? 0,
          lastName: lastNode.name,
        ));
      }
    }
    // The element permutation (VM rows sorted by their displayed totals) also
    // orders the search list, so a hit sits where the queue shows it.
    if (_index.elementOrder != null) {
      int ordinalOf(GroupHeaderRow row) {
        final anchor = _index.overlay.groupById(row.groupId)?.anchorRank;
        return anchor == null ? -1 : _rankToOrdinal[anchor];
      }

      out.sort((a, b) => ordinalOf(a).compareTo(ordinalOf(b)));
    }
    return out;
  }

  @override
  Future<List<QueueEntryRow>> tagMemberRows({
    required int tagId,
    required Future<List<int>> Function() memberNodeIds,
    DateTime? addedAfter,
  }) async {
    // The tag's membership decides VISIBILITY only ("宽松"): a file row surfaces
    // when its node is a member, and a group row surfaces WHOLE when ANY of its
    // members is — the two halves of the v43 query's UNION, in anchor order.
    final members = (await memberNodeIds()).toSet();
    if (members.isEmpty) return const [];
    final overlay = _index.overlay;
    final out = <QueueEntryRow>[];
    for (var rank = 0; rank < overlay.baseCount; rank++) {
      final row = overlay.rowAt(_index.base, rank);
      if (row == null) continue;
      if (row.isGroup) {
        final group = overlay.groupAt(rank);
        if (group == null) continue;
        for (final id in group.members) {
          if (id >= 0 && members.contains(id)) {
            out.add(row);
            break;
          }
        }
        continue;
      }
      final id = row.mediaNodeId;
      if (id != null && id >= 0 && members.contains(id)) out.add(row);
    }
    return out;
  }

  @override
  Future<Map<int, int>> tagIntersectionCounts({
    required Future<List<({int tagId, int nodeId})>> Function() membersByTag,
    DateTime? addedAfter,
  }) async {
    final pairs = await membersByTag();
    if (pairs.isEmpty) return const {};
    // node id → the tags it belongs to (one file can carry several tags).
    final tagsOf = <int, List<int>>{};
    for (final pair in pairs) {
      (tagsOf[pair.nodeId] ??= <int>[]).add(pair.tagId);
    }
    final overlay = _index.overlay;
    final counts = <int, int>{};
    for (var rank = 0; rank < overlay.baseCount; rank++) {
      final row = overlay.rowAt(_index.base, rank);
      // NON-GROUP rows only: the v43 query joins with `is_group = 0`, so a group
      // row's tagged members do NOT count here — unlike the tag VIEW, which
      // surfaces the whole group.
      if (row == null || row.isGroup) continue;
      final id = row.mediaNodeId;
      if (id == null || id < 0) continue;
      final tags = tagsOf[id];
      if (tags == null) continue;
      // One increment per ROW, matching `COUNT(*)`: a duplicated file counts once
      // per occurrence, not once per node.
      for (final tagId in tags) {
        counts[tagId] = (counts[tagId] ?? 0) + 1;
      }
    }
    return counts;
  }
}
