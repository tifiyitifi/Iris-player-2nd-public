import 'dart:math' as math;

import 'package:iris/features/media_library/model/enum/basic_enum.dart';
import 'package:iris/features/media_library/model/media_lib/media_node.dart';
import 'package:iris/features/media_library/view/tag_lib/model/tag_lib_item.dart';
import 'package:iris/features/tag_play/model/domain/tag_play_member.dart';
import 'package:iris/features/tag_play/model/domain/tag_play_ordering.dart';
import 'package:iris/features/tag_play/model/domain/tag_play_tag.dart';
import 'package:iris/utils/natural_sort_key.dart';
import 'package:iris/utils/path_conv.dart';

typedef LoadTagLibTags = Future<List<TagPlayTag>> Function();
typedef LoadTagLibCounts = Future<Map<int, int>> Function();
typedef LoadTagLibMembers = Future<List<TagPlayMember>> Function(int tagId);
typedef LoadTagLibNodes = Future<List<MediaNode>> Function(Set<String> keys);
typedef TagLibPinnedIds = List<int> Function();
typedef TagLibScopedMediaTypes = List<MediaType> Function();

/// Data access + ordering for the tag lib browser.
///
/// Everything is injected so the browser can be tested without a database and
/// so it never reaches into `DbModule` from the view layer.
class TagLibLoader {
  const TagLibLoader({
    required this.loadTags,
    required this.loadCounts,
    required this.loadMembers,
    required this.loadNodes,
    required this.pinnedTagIds,
    required this.scopedMediaTypes,
  });

  final LoadTagLibTags loadTags;
  final LoadTagLibCounts loadCounts;
  final LoadTagLibMembers loadMembers;
  final LoadTagLibNodes loadNodes;
  final TagLibPinnedIds pinnedTagIds;
  final TagLibScopedMediaTypes scopedMediaTypes;

  /// Level 1: tags as folders, in the same order as the tag sheet.
  Future<List<TagLibFolderItem>> loadFolders() async {
    final tags = await loadTags();
    final counts = await loadCounts();
    final ordered = tagPlayDisplayOrder(tags, pinnedTagIds());
    return [
      for (final tag in ordered)
        TagLibFolderItem(tag: tag, count: counts[tag.id] ?? 0),
    ];
  }

  /// Level 2: every active member of [tagId], ordered by the requested field.
  ///
  /// Membership rows carry the canonical `storageId:path` identity; the nodes
  /// are resolved in one batch and the member's own `addedAt` is restored so
  /// the default order is the real "added to this tag" timeline.
  Future<List<TagLibFileItem>> loadOrderedFiles(
    int tagId, {
    required TagLibSortField sortField,
    required SortDirection sortDirection,
  }) async {
    final members = await loadMembers(tagId);
    if (members.isEmpty) return const [];

    final addedAtByKey = <String, DateTime>{
      for (final member in members)
        canonicalKey(member.storageId, member.path): member.addedAt,
    };
    final nodes = await loadNodes(addedAtByKey.keys.toSet());
    final scoped = scopedMediaTypes();
    final playable = <TagLibFileItem>[];
    for (final node in nodes) {
      final file = node is MediaFile && node.isFile ? node : null;
      if (file == null || !file.isPresent) continue;
      if (scoped.isNotEmpty && !scoped.contains(file.mediaType)) continue;
      final addedAt = addedAtByKey[_nodeKey(file)] ??
          addedAtByKey[canonicalKey(file.storageId, file.path.join('/'))];
      if (addedAt == null) continue;
      playable.add(TagLibFileItem(file: file, addedAt: addedAt));
    }

    playable.sort((a, b) => _compare(a, b, sortField, sortDirection));
    return playable;
  }

  Future<TagLibFilePage> loadFilePage(
    int tagId, {
    required int page,
    required int pageSize,
    required TagLibSortField sortField,
    required SortDirection sortDirection,
  }) async {
    final all = await loadOrderedFiles(
      tagId,
      sortField: sortField,
      sortDirection: sortDirection,
    );
    final totalItems = all.length;
    final totalPages = totalItems == 0
        ? 1
        : ((totalItems + pageSize - 1) ~/ pageSize);
    final safePage = page < 1
        ? 1
        : (page > totalPages ? totalPages : page);
    final start = (safePage - 1) * pageSize;
    final end = math.min(start + pageSize, totalItems);
    return TagLibFilePage(
      items: start >= totalItems ? const [] : all.sublist(start, end),
      all: all,
      totalItems: totalItems,
      currentPage: safePage,
      totalPages: totalPages,
    );
  }

  static String _nodeKey(MediaFile file) =>
      canonicalKey(file.storageId, file.occurrencePath);

  static int _compare(
    TagLibFileItem a,
    TagLibFileItem b,
    TagLibSortField field,
    SortDirection direction,
  ) {
    int result;
    switch (field) {
      case TagLibSortField.tagAddedAt:
        result = a.addedAt.compareTo(b.addedAt);
      case TagLibSortField.name:
        result = naturalCompare(a.file.name, b.file.name);
      case TagLibSortField.modifiedAt:
        result = _compareNullableDate(a.file.modifiedAt, b.file.modifiedAt);
      case TagLibSortField.sizeInBytes:
        result = (a.file.sizeInBytes ?? 0).compareTo(b.file.sizeInBytes ?? 0);
      case TagLibSortField.durationMs:
        result = (a.file.durationMs ?? 0).compareTo(b.file.durationMs ?? 0);
    }
    if (result == 0) {
      result = a.file.naturalNameValue.compareTo(b.file.naturalNameValue);
    }
    if (result == 0) result = a.file.id.compareTo(b.file.id);
    return direction == SortDirection.asc ? result : -result;
  }

  static int _compareNullableDate(DateTime? a, DateTime? b) {
    if (a == null && b == null) return 0;
    if (a == null) return 1;
    if (b == null) return -1;
    return a.compareTo(b);
  }
}
