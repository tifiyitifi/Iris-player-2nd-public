import 'package:iris/features/media_library/model/db/dao/for_page/media_node_page_query.dart';
import 'package:iris/features/media_library/model/db/dao/for_page/media_node_page_result.dart';
import 'package:iris/features/media_library/model/db/repositories/sub/media_node_repository.dart';
import 'package:iris/features/media_library/model/enum/basic_enum.dart';
import 'package:iris/features/media_library/model/enum/media_node.dart';
import 'package:iris/features/media_library/model/media_lib/media_node.dart';
import 'package:iris/features/meta_settings/engine/browse_scope_snapshot.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_source.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_sort_field.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_source_kind.dart';
import 'package:iris/features/scenario_playback/resolver/scenario_order_comparator.dart';
import 'package:iris/features/tag_play/services/tag_expiry_bucket.dart';
import 'package:iris/models/db/storage_path_codec.dart';
import 'package:iris/utils/path_conv.dart';

/// Abstraction over how a [ScenarioSource] resolves into playable media.
///
/// The resolver must NOT hard-code around one SQL strategy, and must NOT
/// understand every source type. Future providers implement this abstraction.
/// (A tag membership is NOT a provider — it is a VIEW over a scenario, resolved
/// by `TagViewResolver`.)
abstract class ScenarioSourceProvider {
  ScenarioSourceKind get kind;

  /// Total playable media count this source resolves to.
  Future<int> count(ScenarioSource source, MediaNodeRepository nodeRepo);

  /// Fetches a window of media for [source].
  Future<List<MediaNode>> fetch(
    ScenarioSource source,
    MediaNodeRepository nodeRepo, {
    required int offset,
    required int count,
    required ScenarioSortField sortField,
    required SortDirection sortDirection,

    /// 同目录连续 (pathGroupFirst): group same-parent files into contiguous
    /// blocks inside the source (ORDER BY parentPath, sortField, name). Ignored
    /// by single-file providers.
    required bool sourceInternalFirst,
  });
}

/// Resolves path/folder based [ScenarioSource]s against the media database.
///
/// It only queries the media database — it never scans the filesystem.
class FolderSourceProvider implements ScenarioSourceProvider {
  /// Browse-media-scope snapshot resolved at query time (defaults to the
  /// global funnel). Injectable so store-free test environments can pin the
  /// legacy playable-only semantics without an initialized AppStore.
  final List<MediaType>? Function() scopedMediaTypes;

  const FolderSourceProvider({
    this.scopedMediaTypes = currentBrowseScopeMediaTypes,
  });

  @override
  ScenarioSourceKind get kind => ScenarioSourceKind.folder;

  @override
  Future<int> count(ScenarioSource source, MediaNodeRepository nodeRepo) async {
    final result = await _query(source, nodeRepo, offset: 0, count: 1);
    return result.totalItems;
  }

  @override
  Future<List<MediaNode>> fetch(
    ScenarioSource source,
    MediaNodeRepository nodeRepo, {
    required int offset,
    required int count,
    required ScenarioSortField sortField,
    required SortDirection sortDirection,
    required bool sourceInternalFirst,
  }) async {
    final result = await _query(
      source,
      nodeRepo,
      offset: offset,
      count: count,
      sortField: sortField,
      sortDirection: sortDirection,
      sourceInternalFirst: sourceInternalFirst,
      countTotal: false,
    );
    return result.items;
  }

  Future<MediaNodePageResult> _query(
    ScenarioSource source,
    MediaNodeRepository nodeRepo, {
    required int offset,
    required int count,
    ScenarioSortField sortField = ScenarioSortField.name,
    SortDirection sortDirection = SortDirection.asc,
    bool sourceInternalFirst = false,
    // Window fetches already know the total (count() ran once); skipping the
    // per-window COUNT avoids a full filtered count for every page.
    bool countTotal = true,
  }) {
    final page = (offset ~/ count) + 1;
    // A source whose path resolves to the storage ROOT must use the root query
    // form (parentPath null): its raw absolute path would relativize to an
    // empty string and the recursive-prefix branch would then match nothing,
    // so whole-storage playback resolved to just a placeholder. Recursive at
    // the root means "every file under the storage".
    final atRoot = StoragePathCodec.relativize(
            source.storageId, canonicalDbPath(source.path))
        .isEmpty;
    return nodeRepo.getPagedNodes(
      MediaNodePageQuery(
        page: page,
        pageSize: count,
        storageId: source.storageId,
        parentPath: atRoot ? null : source.path,
        matchAllInStorage: atRoot && source.recursive,
        nodeKind: MediaNodeKind.file,
        // Only playable media enter the queue — excludes MediaType.unknown rows
        // (JSON, images, and any legacy mis-scanned folder rows that were
        // recorded as file nodes) — further narrowed by the browse scope.
        mediaTypes: scopedMediaTypes() ?? const [MediaType.video, MediaType.audio],
        recursive: source.recursive,
        sortField: sortField.toMediaSortField(),
        sortDirection: sortDirection,
        pathGroupFirst: sourceInternalFirst,
        countTotal: countTotal,
      ),
    );
  }
}

/// Resolves a single-path [ScenarioSource] (sourceKind = file) into exactly one
/// playable media — the tapped file itself (A8: mediaId preferred, path fallback).
class FileSourceProvider implements ScenarioSourceProvider {
  const FileSourceProvider();

  @override
  ScenarioSourceKind get kind => ScenarioSourceKind.file;

  @override
  Future<int> count(ScenarioSource source, MediaNodeRepository nodeRepo) async {
    final node = await nodeRepo.getNodeByPath(
      storageId: source.storageId,
      path: _segments(source.path),
    );
    return (node != null && node.isFile) ? 1 : 0;
  }

  @override
  Future<List<MediaNode>> fetch(
    ScenarioSource source,
    MediaNodeRepository nodeRepo, {
    required int offset,
    required int count,
    required ScenarioSortField sortField,
    required SortDirection sortDirection,
    required bool sourceInternalFirst,
  }) async {
    if (offset > 0 || count <= 0) return const [];
    final node = await nodeRepo.getNodeByPath(
      storageId: source.storageId,
      path: _segments(source.path),
    );
    if (node == null || !node.isFile) return const [];
    return [node];
  }

  static List<String> _segments(String path) {
    if (path.isEmpty) return const [];
    return path.split('/').where((e) => e.isNotEmpty).toList();
  }
}

/// Resolves a `tagMembers` source into its active member files.
///
/// The resolver expands one persisted tag source into one segment per
/// contributing storage, so this provider always receives a source whose
/// `storageId` is a REAL storage (the parent row itself stays empty). That
/// keeps the existing single-storage provider contract and the shared-order
/// index path intact.
class TagMembersSourceProvider implements ScenarioSourceProvider {
  TagMembersSourceProvider({
    required this.memberNodeIds,
    required this.nodesByIds,
    required this.membershipRevisionOf,
    required this.scopedMediaTypes,
    this.cacheEpoch,
    this.now,
  });

  /// Node ids of every active member of the tag (all storages).
  final Future<List<int>> Function(int tagId, DateTime? addedAfter)
      memberNodeIds;

  /// Node id → domain node lookup.
  final Future<Map<int, MediaNode>> Function(Iterable<int> ids) nodesByIds;

  /// Monotonic membership counter; a different value invalidates the cache.
  final Future<int> Function(int tagId) membershipRevisionOf;

  final List<MediaType>? Function() scopedMediaTypes;

  /// Optional epoch of the underlying media content: a rescan bumps it.
  ///
  /// Membership is not the only thing that changes a member's identity - a
  /// rescan can delete or move the nodes a tag still references without any
  /// membership write, and the browse scope can narrow the visible types. The
  /// cache therefore also keys on this epoch and on the scoped type set.
  ///
  /// The epoch is PER STORAGE: a scoped rescan only advances the revision of
  /// the storages it touched, so a zero-arg global epoch would never invalidate
  /// this cache after one (TAGS-19).
  final Future<int> Function(String storageId)? cacheEpoch;

  /// Wall clock for the retention bucket (injectable in tests).
  final DateTime Function()? now;

  /// Member cache keyed by tag + storage + membership revision + media epoch +
  /// scoped types.
  ///
  /// BOUNDED: every revision/epoch/scope combination is a distinct key, so an
  /// unbounded map grew with each rescan for the whole session (each entry is a
  /// tag's full node list). Insertion order is the LRU order - a hit re-inserts
  /// its key at the end, and the oldest entries drop past [kTagMemberCacheCap].
  final Map<String, List<MediaNode>> _cache = {};

  /// How many resolved member lists one provider keeps alive.
  static const int kTagMemberCacheCap = 8;

  @override
  ScenarioSourceKind get kind => ScenarioSourceKind.tagMembers;

  @override
  Future<int> count(ScenarioSource source, MediaNodeRepository nodeRepo) async =>
      (await _members(source)).length;

  @override
  Future<List<MediaNode>> fetch(
    ScenarioSource source,
    MediaNodeRepository nodeRepo, {
    required int offset,
    required int count,
    required ScenarioSortField sortField,
    required SortDirection sortDirection,
    required bool sourceInternalFirst,
  }) async {
    if (offset < 0 || count <= 0) return const [];
    final members = [...await _members(source)];
    members.sort(ScenarioOrderComparator(
      field: sortField,
      direction: sortDirection,
      grouped: sourceInternalFirst,
    ).compare);
    if (offset >= members.length) return const [];
    final end = offset + count > members.length ? members.length : offset + count;
    return members.sublist(offset, end);
  }

  Future<List<MediaNode>> _members(ScenarioSource source) async {
    final tagId = source.tagId;
    final storageId = source.storageId;
    if (tagId == null || storageId.isEmpty) return const [];

    final revision = await membershipRevisionOf(tagId);
    final epochFn = cacheEpoch;
    final epoch = epochFn == null ? 0 : await epochFn(storageId);
    final scoped =
        scopedMediaTypes() ?? const [MediaType.video, MediaType.audio];
    // A rescan (epoch) or a browse-scope change invalidates even when the
    // membership revision did not move; the scoped set is part of the key so
    // a narrowed scope cannot serve nodes it now hides. The retention bucket
    // covers members that EXPIRE without any membership write.
    final bucket = tagExpiryBucketOf((now ?? DateTime.now)());
    final key = '$tagId|$storageId|$revision|$epoch|$bucket|'
        '${scoped.map((e) => e.name).join(',')}';
    final cached = _cache.remove(key);
    if (cached != null) {
      // Re-insert: the map's order is the LRU order.
      _cache[key] = cached;
      return cached;
    }

    final ids = await memberNodeIds(tagId, null);
    final byId = await nodesByIds(ids);
    final nodes = <MediaNode>[
      for (final node in byId.values)
        if (node is MediaFile &&
            node.isPresent &&
            node.storageId == storageId &&
            (scoped.isEmpty || scoped.contains(node.mediaType)))
          node,
    ];
    _cache[key] = nodes;
    while (_cache.length > kTagMemberCacheCap) {
      _cache.remove(_cache.keys.first);
    }
    return nodes;
  }
}
