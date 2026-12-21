import 'package:flutter/foundation.dart';
import 'package:iris/features/media_library/model/enum/basic_enum.dart';
import 'package:iris/features/media_library/view/tag_lib/model/tag_lib_item.dart';

/// Immutable view state of the tag lib browser.
///
/// Deliberately not persisted to disk: the tag lib is a browsing surface, and a
/// stale sort/page from a previous app run would be surprising. The store is
/// process-wide (zustand's locator keeps one instance), so the state survives
/// closing and reopening the popup within one run - the sort choice is kept for
/// the app session, and [TagLibPage] reloads on mount.
@immutable
class TagLibState {
  const TagLibState({
    this.loading = true,
    this.error,
    this.items = const [],
    this.totalItems = 0,
    this.currentPage = 0,
    this.totalPages = 1,
    this.pageSize = 500,
    this.sortField = TagLibSortField.tagAddedAt,
    this.sortDirection = SortDirection.desc,
    this.currentTagId,
    this.currentTagName,
  });

  const TagLibState.initial() : this();

  final bool loading;
  final Object? error;
  final List<TagLibItem> items;
  final int totalItems;
  final int currentPage;
  final int totalPages;
  final int pageSize;
  final TagLibSortField sortField;
  final SortDirection sortDirection;

  /// Null at level 1 (tag folders); the open tag at level 2.
  final int? currentTagId;
  final String? currentTagName;

  bool get isTagLevel => currentTagId != null;

  static const Object _unset = Object();

  TagLibState copyWith({
    bool? loading,
    Object? error = _unset,
    List<TagLibItem>? items,
    int? totalItems,
    int? currentPage,
    int? totalPages,
    int? pageSize,
    TagLibSortField? sortField,
    SortDirection? sortDirection,
    Object? currentTagId = _unset,
    Object? currentTagName = _unset,
  }) {
    return TagLibState(
      loading: loading ?? this.loading,
      error: identical(error, _unset) ? this.error : error,
      items: items ?? this.items,
      totalItems: totalItems ?? this.totalItems,
      currentPage: currentPage ?? this.currentPage,
      totalPages: totalPages ?? this.totalPages,
      pageSize: pageSize ?? this.pageSize,
      sortField: sortField ?? this.sortField,
      sortDirection: sortDirection ?? this.sortDirection,
      currentTagId: identical(currentTagId, _unset)
          ? this.currentTagId
          : currentTagId as int?,
      currentTagName: identical(currentTagName, _unset)
          ? this.currentTagName
          : currentTagName as String?,
    );
  }
}
