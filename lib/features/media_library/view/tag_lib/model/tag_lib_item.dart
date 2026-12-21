import 'package:iris/features/media_library/model/media_lib/media_node.dart';
import 'package:iris/features/tag_play/model/domain/tag_play_tag.dart';

/// Sort fields offered by the tag-content browser.
///
/// `tagAddedAt` is the tag's own "newest membership first" order; the rest are
/// the ordinary media-node fields so a tag behaves like a normal folder.
enum TagLibSortField {
  tagAddedAt,
  name,
  modifiedAt,
  sizeInBytes,
  durationMs,
}

/// One row of the tag lib browser.
///
/// Level 1 is a tag folder; level 2 is a member file of that tag.
sealed class TagLibItem {
  const TagLibItem();

  String get id;
}

class TagLibFolderItem extends TagLibItem {
  const TagLibFolderItem({required this.tag, required this.count});

  final TagPlayTag tag;

  /// Active membership count (retention already applied by the loader).
  final int count;

  @override
  String get id => 'tag_${tag.id}';
}

class TagLibFileItem extends TagLibItem {
  const TagLibFileItem({required this.file, required this.addedAt});

  final MediaFile file;

  /// When the file joined the tag (the default order's key).
  final DateTime addedAt;

  @override
  String get id => 'file_${file.storageId}_${file.occurrencePath}';
}

/// A loaded page of tag member files plus the full ordered list.
///
/// `all` is kept so "play the whole tag" can use exactly the order the user
/// sees instead of re-reading the database.
class TagLibFilePage {
  const TagLibFilePage({
    required this.items,
    required this.all,
    required this.totalItems,
    required this.currentPage,
    required this.totalPages,
  });

  final List<TagLibFileItem> items;
  final List<TagLibFileItem> all;
  final int totalItems;
  final int currentPage;
  final int totalPages;
}

/// Play queue order for tapping one file in a tag folder.
///
/// The generic "play explicit files" action starts the first item, so the
/// tapped file must lead; the rest keep the exact order the browser shows.
List<TagLibFileItem> tagLibQueueOrder(
  List<TagLibFileItem> ordered,
  TagLibFileItem? tapped,
) {
  if (tapped == null) return ordered;
  return [
    tapped,
    for (final item in ordered)
      if (item.id != tapped.id) item,
  ];
}

