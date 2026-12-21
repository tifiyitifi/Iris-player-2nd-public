import 'package:flutter_zustand/flutter_zustand.dart';
import 'package:iris/features/media_library/model/enum/basic_enum.dart';
import 'package:iris/features/media_library/model/media_lib/media_node.dart';
import 'package:iris/features/media_library/view/tag_lib/model/tag_lib_item.dart';
import 'package:iris/features/media_library/view/tag_lib/store/tag_lib_loader.dart';
import 'package:iris/features/media_library/view/tag_lib/store/tag_lib_state.dart';
import 'package:iris/features/meta_settings/engine/browse_scope_snapshot.dart'
    show currentBrowseScopeMediaTypes;
import 'package:iris/features/paginated_browser/data_source/paginated_browser_data_source.dart'
    show clampPageSize;
import 'package:iris/features/tag_play/store/use_tag_play_store.dart';
import 'package:iris/models/db/db_module.dart';

/// Owns the two-level tag lib navigation and its paged, sorted content.
class TagLibStore extends Store<TagLibState> {
  TagLibStore({required this.loader}) : super(const TagLibState.initial());

  final TagLibLoader loader;

  int _loadVersion = 0;
  List<TagLibFileItem> _orderedFiles = const [];

  /// The full ordered file list of the open tag — the "play the whole tag"
  /// queue must match exactly what the browser shows.
  List<TagLibFileItem> get orderedFiles => _orderedFiles;

  Future<void> load({int? page}) async {
    final version = ++_loadVersion;
    final snapshot = state;
    final targetPage = page ?? snapshot.currentPage;
    set(snapshot.copyWith(loading: true, error: null, currentPage: targetPage));

    try {
      final tagId = snapshot.currentTagId;
      if (tagId == null) {
        final folders = await loader.loadFolders();
        if (version != _loadVersion) return;
        _orderedFiles = const [];
        set(state.copyWith(
          loading: false,
          items: folders,
          totalItems: folders.length,
          currentPage: 0,
          totalPages: 1,
        ));
        return;
      }

      final result = await loader.loadFilePage(
        tagId,
        // The shared browser is 0-based; the loader is 1-based.
        page: targetPage + 1,
        pageSize: snapshot.pageSize,
        sortField: snapshot.sortField,
        sortDirection: snapshot.sortDirection,
      );
      if (version != _loadVersion) return;
      _orderedFiles = result.all;
      set(state.copyWith(
        loading: false,
        items: result.items,
        totalItems: result.totalItems,
        currentPage: result.currentPage - 1,
        totalPages: result.totalPages,
      ));
    } catch (error) {
      if (version != _loadVersion) return;
      set(state.copyWith(
        loading: false,
        error: error,
        items: const [],
        totalItems: 0,
        currentPage: 0,
        totalPages: 1,
      ));
    }
  }

  Future<void> openTag(TagLibFolderItem item) async {
    set(state.copyWith(
      currentTagId: item.tag.id,
      currentTagName: item.tag.name,
      currentPage: 0,
      items: const [],
      totalItems: 0,
      totalPages: 1,
      error: null,
    ));
    await load(page: 0);
  }

  Future<void> backToTags() async {
    set(state.copyWith(
      currentTagId: null,
      currentTagName: null,
      currentPage: 0,
      items: const [],
      totalItems: 0,
      totalPages: 1,
      error: null,
    ));
    await load(page: 0);
  }

  Future<void> setPage(int page) => load(page: page);

  Future<void> setPageSize(int size) async {
    set(state.copyWith(pageSize: clampPageSize(size), currentPage: 0));
    await load(page: 0);
  }

  Future<void> setSort(TagLibSortField field) async {
    if (state.sortField == field) {
      set(state.copyWith(
        sortDirection: state.sortDirection == SortDirection.asc
            ? SortDirection.desc
            : SortDirection.asc,
        currentPage: 0,
      ));
    } else {
      set(state.copyWith(
        sortField: field,
        // The tag's own timeline reads newest-first; the ordinary media
        // fields keep the folder browser's ascending default.
        sortDirection: field == TagLibSortField.tagAddedAt
            ? SortDirection.desc
            : SortDirection.asc,
        currentPage: 0,
      ));
    }
    await load(page: 0);
  }
}

TagLibStore useTagLibStore() {
  return create(
    () => TagLibStore(
      loader: TagLibLoader(
        loadTags: () => DbModule.tagPlayRepo.tags(),
        loadCounts: () => DbModule.tagPlayRepo.memberCountsByTag(),
        loadMembers: (tagId) => DbModule.tagPlayRepo.activeMembersOf(tagId),
        loadNodes: (keys) => DbModule.mediaNodeRepo.nodesByMediaKeys(keys),
        pinnedTagIds: () =>
            List<int>.from(useTagPlayStore().state.pinnedTagIds),
        scopedMediaTypes: () =>
            currentBrowseScopeMediaTypes() ??
            const [MediaType.video, MediaType.audio],
      ),
    ),
  );
}
