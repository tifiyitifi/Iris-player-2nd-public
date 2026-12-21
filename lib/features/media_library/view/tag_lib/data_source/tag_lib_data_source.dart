import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_zustand/flutter_zustand.dart';
import 'package:iris/features/media_library/model/enum/basic_enum.dart';
import 'package:iris/features/media_library/model/media_lib/media_node.dart';
import 'package:iris/features/media_library/services/media_uri.dart';
import 'package:iris/features/media_library/view/tag_lib/model/tag_lib_item.dart';
import 'package:iris/features/media_library/view/tag_lib/store/tag_lib_state.dart';
import 'package:iris/features/media_library/view/tag_lib/store/use_tag_lib_store.dart';
import 'package:iris/features/paginated_browser/data_source/paginated_browser_data_source.dart';
import 'package:iris/features/paginated_browser/models/generic_browser_models.dart';
import 'package:iris/features/scenario_playback/actions/scenario_playback_actions.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_sort_field.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/models/file.dart';
import 'package:iris/models/storages/storage.dart' show StorageType;
import 'package:iris/store/use_storage_store.dart';
import 'package:iris/utils/get_localizations.dart';

/// Browser data source for the two-level tag lib.
///
/// Deliberately models a tag as a plain folder: level 1 is the tag list, level
/// 2 is the tag's member files, and playback uses the ordinary file-list
/// pipeline. No `TagPlayController` / tag-view jump is involved.
class TagLibDataSource extends PaginatedBrowserDataSource<TagLibItem> {
  TagLibDataSource(this._store, {required String rootLabel})
      : _rootLabel = rootLabel {
    debugLiveCount++;
    _sub = _store.stream.listen((_) => notifyListeners());
  }

  /// Live instances (test seam): the page owns the data source, so a missing
  /// dispose shows up here as a leak.
  @visibleForTesting
  static int debugLiveCount = 0;

  final TagLibStore _store;
  final String _rootLabel;
  StreamSubscription<TagLibState>? _sub;

  @override
  void dispose() {
    debugLiveCount--;
    _sub?.cancel();
    super.dispose();
  }

  TagLibState get _state => _store.state;

  @override
  int get totalItems => _state.totalItems;

  @override
  int get currentPage => _state.currentPage;

  @override
  int get totalPages => _state.totalPages;

  @override
  int get pageSize => _state.pageSize;

  @override
  bool get isLoading => _state.loading;

  @override
  bool get isError => _state.error != null;

  @override
  List<TagLibItem> get items => _state.items;

  @override
  String getItemId(TagLibItem item) => item.id;

  @override
  List<String>? get currentBreadcrumbs {
    if (!_state.isTagLevel) return [_rootLabel];
    return [_rootLabel, _state.currentTagName ?? ''];
  }

  @override
  bool get isRightToLeftBreadcrumbs => false;

  @override
  Future<void> fetchPage(int targetPage, int currentSize) =>
      _store.setPage(targetPage);

  @override
  Future<void> changePageSize(int newSize) => _store.setPageSize(newSize);

  @override
  Future<void> changeSort(SortOption sortOption) async {
    final field = sortOption.value;
    if (field is TagLibSortField) await _store.setSort(field);
  }

  @override
  Future<bool> handleNavigationBack() async {
    if (!_state.isTagLevel) return false;
    await _store.backToTags();
    return true;
  }

  @override
  Future<void> handleNavigationHome() async {
    if (_state.isTagLevel) await _store.backToTags();
  }

  @override
  Future<void> navigateToCrumb(int index) async {
    if (_state.isTagLevel && index == 0) await _store.backToTags();
  }

  @override
  bool get supportsSearch => false;

  @override
  Future<void> openSearchDialog(
      BuildContext context, VoidCallback onSearchInitiated) async {}

  @override
  bool handleItemTap(BuildContext context, TagLibItem item) {
    switch (item) {
      case TagLibFolderItem():
        unawaited(_store.openTag(item));
        return true;
      case TagLibFileItem():
        unawaited(_playWholeTag(context, tapped: item));
        return true;
    }
  }

  @override
  Widget buildTileInfoDialog(BuildContext context, TagLibItem item) {
    final t = getLocalizations(context);
    final rows = <Widget>[];
    final title = switch (item) {
      TagLibFolderItem() => item.tag.name,
      TagLibFileItem() => item.file.name,
    };
    switch (item) {
      case TagLibFolderItem():
        if (item.tag.description.isNotEmpty) {
          rows.add(Text(item.tag.description));
        }
        rows.add(Text(t.tag_lib_count(item.count)));
      case TagLibFileItem():
        rows.add(Text(item.file.storageId));
        rows.add(Text(item.file.displayPath));
        rows.add(Text(
            '${t.lib_sort_size}: ${_formatSize(item.file.sizeInBytes ?? 0)}'));
        if (item.file.durationMs != null) {
          rows.add(Text(
              '${t.lib_sort_duration}: ${_formatDuration(item.file.durationMs!)}'));
        }
    }
    return AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: row,
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t.close),
        ),
      ],
    );
  }

  @override
  Widget? buildItemLeading(BuildContext context, TagLibItem item) {
    switch (item) {
      case TagLibFolderItem():
        return Icon(
          Icons.sell_rounded,
          size: 22,
          color: Theme.of(context).colorScheme.primary,
        );
      case TagLibFileItem():
        return Icon(
          item.file.mediaType == MediaType.audio
              ? Icons.audiotrack_rounded
              : Icons.movie_rounded,
          size: 22,
          color: item.file.mediaType == MediaType.audio
              ? Colors.orange
              : Colors.blue,
        );
    }
  }

  @override
  String? buildItemTitle(TagLibItem item) {
    switch (item) {
      case TagLibFolderItem():
        return item.tag.name;
      case TagLibFileItem():
        return item.file.name;
    }
  }

  @override
  Widget? buildItemSubtitle(BuildContext context, TagLibItem item) {
    final t = getLocalizations(context);
    final text = switch (item) {
      TagLibFolderItem() => t.tag_lib_count(item.count),
      TagLibFileItem() => _fileSubtitle(item.file),
    };
    if (text.isEmpty) return null;
    return Text(
      text,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
    );
  }

  @override
  Widget? buildTileContent(BuildContext context, TagLibItem item) => null;

  @override
  Widget buildSortMenu(BuildContext context) {
    if (!_state.isTagLevel) return const SizedBox.shrink();
    final t = getLocalizations(context);
    final currentField = _store.select(context, (s) => s.sortField);
    final currentDir = _store.select(context, (s) => s.sortDirection);

    PopupMenuEntry item(String label, TagLibSortField field) {
      final selected = currentField == field;
      return PopupMenuItem(
        child: ListTile(
          mouseCursor: SystemMouseCursors.click,
          title: Text(label),
          trailing: selected
              ? Icon(currentDir == SortDirection.asc
                  ? Icons.arrow_upward
                  : Icons.arrow_downward)
              : null,
        ),
        onTap: () => _store.setSort(field),
      );
    }

    return PopupMenuButton(
      clipBehavior: Clip.hardEdge,
      constraints: const BoxConstraints(minWidth: 200),
      tooltip: t.lib_sort_tip,
      icon: const Icon(Icons.sort_rounded),
      itemBuilder: (_) => [
        item(t.tag_lib_sort_tag_added, TagLibSortField.tagAddedAt),
        item(t.lib_sort_name, TagLibSortField.name),
        item(t.lib_sort_size, TagLibSortField.sizeInBytes),
        item(t.lib_sort_duration, TagLibSortField.durationMs),
        item(t.lib_sort_modified, TagLibSortField.modifiedAt),
      ],
    );
  }

  @override
  List<PageAction> buildCustomPageActions(BuildContext context) {
    if (!_state.isTagLevel) return const [];
    final t = getLocalizations(context);
    final hasItems = _store.orderedFiles.isNotEmpty;
    return [
      PageAction(
        icon: const Icon(Icons.play_arrow_rounded),
        label: t.tag_lib_play_tag,
        onPressed: hasItems ? () => _playWholeTag(context) : null,
      ),
    ];
  }

  @override
  List<CustomSelectionAction<TagLibItem>> buildCustomSelectionActions(
          BuildContext context) =>
      const [];

  @override
  List<GenericItemAction<TagLibItem>> getItemTrailingActions(
          BuildContext context, TagLibItem item) =>
      const [];

  @override
  bool get supportsSelection => false;

  Future<void> _playWholeTag(
    BuildContext context, {
    TagLibFileItem? tapped,
  }) async {
    final ordered = _store.orderedFiles;
    if (ordered.isEmpty) return;

    // The existing explicit-item API starts the FIRST file; put the tapped
    // file first so a tap plays what the user picked.
    final queue = tagLibQueueOrder(ordered, tapped);
    final files = [for (final item in queue) _toFileItem(item.file)];

    final scenarioSort = _scenarioSortField();
    await ScenarioPlaybackActions.playSelectionInDefaultScenario(
      files: files,
      directories: const [],
      sortField: scenarioSort,
      sortDirection: _store.state.sortDirection,
    );

    if (!context.mounted) return;
    if (usePlaybackScenarioStore().storagesDbStayOnPlay) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.pop();
  }

  ScenarioSortField _scenarioSortField() {
    switch (_store.state.sortField) {
      case TagLibSortField.name:
      case TagLibSortField.tagAddedAt:
        return ScenarioSortField.name;
      case TagLibSortField.modifiedAt:
        return ScenarioSortField.modifiedAt;
      case TagLibSortField.sizeInBytes:
        return ScenarioSortField.sizeInBytes;
      case TagLibSortField.durationMs:
        return ScenarioSortField.durationMs;
    }
  }

  FileItem _toFileItem(MediaFile file) {
    final storage = useStorageStore().resolveStorageForNodeId(file.storageId);
    final uri = mediaNodePlayableUri(storage, file.path, uri: file.uri);
    final contentType = file.mediaType == MediaType.video
        ? ContentType.video
        : file.mediaType == MediaType.audio
            ? ContentType.audio
            : ContentType.other;
    return FileItem(
      storageId: file.storageId,
      storageType: storage?.type ?? StorageType.none,
      name: file.name,
      uri: uri,
      path: file.path,
      size: file.sizeInBytes ?? 0,
      durationMs: file.durationMs,
      lastModified: file.modifiedAt,
      type: contentType,
      subtitles: file.subtitles ?? const [],
    );
  }

  String _fileSubtitle(MediaFile file) {
    final parts = <String>[];
    if (file.sizeInBytes != null) parts.add(_formatSize(file.sizeInBytes!));
    if (file.durationMs != null) parts.add(_formatDuration(file.durationMs!));
    if (file.modifiedAt != null) parts.add(_formatDate(file.modifiedAt!));
    return parts.join(' · ');
  }

  static String _formatSize(int bytes) {
    if (bytes <= 0) return '0 B';
    const suffixes = ['B', 'KB', 'MB', 'GB', 'TB'];
    var value = bytes.toDouble();
    var i = 0;
    while (value >= 1024 && i < suffixes.length - 1) {
      value /= 1024;
      i++;
    }
    return '${value.toStringAsFixed(value >= 10 ? 0 : 2)} ${suffixes[i]}';
  }

  static String _formatDuration(int ms) {
    final duration = Duration(milliseconds: ms);
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }

  static String _formatDate(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}
