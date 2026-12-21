import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/media_library/model/enum/basic_enum.dart';
import 'package:iris/features/media_library/model/media_lib/media_node.dart';
import 'package:iris/features/media_library/view/tag_lib/model/tag_lib_item.dart';
import 'package:iris/features/media_library/view/tag_lib/store/tag_lib_loader.dart';
import 'package:iris/features/tag_play/model/domain/tag_play_member.dart';
import 'package:iris/features/tag_play/model/domain/tag_play_tag.dart';
import 'package:iris/utils/path_conv.dart';

TagLibLoader _loader({
  required List<TagPlayTag> tags,
  required List<TagPlayMember> members,
  required List<MediaNode> nodes,
  Map<int, int> counts = const {},
  List<int> pinned = const [],
}) {
  return TagLibLoader(
    loadTags: () async => tags,
    loadCounts: () async => counts,
    loadMembers: (tagId) async =>
        members.where((m) => m.tagId == tagId).toList(),
    loadNodes: (keys) async => nodes
        .where((n) => keys.contains(canonicalKey(n.storageId, n.occurrencePath)))
        .toList(),
    pinnedTagIds: () => pinned,
    scopedMediaTypes: () => const [MediaType.video, MediaType.audio],
  );
}

MediaNode _file(
  String name, {
  String storageId = 's1',
  int? size,
  int? duration,
  DateTime? modified,
}) {
  return MediaNode.file(
    id: '$storageId:$name',
    storageId: storageId,
    path: [name],
    name: name,
    mediaType: MediaType.video,
    sizeInBytes: size,
    durationMs: duration,
    modifiedAt: modified,
  );
}

TagPlayMember _member(int id, String name, int addedMs, {int tagId = 1}) {
  return TagPlayMember(
    id: id,
    tagId: tagId,
    storageId: 's1',
    path: name,
    addedAt: DateTime.fromMillisecondsSinceEpoch(addedMs),
  );
}

void main() {
  test('level 1 lists pinned tags first and exposes active counts', () async {
    final tags = [
      const TagPlayTag(id: 1, name: 'A'),
      const TagPlayTag(id: 2, name: 'B'),
      const TagPlayTag(id: 3, name: 'C'),
    ];
    final loader = _loader(
      tags: tags,
      members: const [],
      nodes: const [],
      counts: const {1: 2, 2: 0, 3: 5},
      pinned: const [3],
    );

    final folders = await loader.loadFolders();

    expect(folders.map((e) => e.tag.id), [3, 1, 2]);
    expect(folders.map((e) => e.count), [5, 2, 0]);
  });

  test('level 2 defaults to tag-added time newest first', () async {
    final loader = _loader(
      tags: const [TagPlayTag(id: 1, name: 'A')],
      members: [_member(1, 'a.mp4', 1000), _member(2, 'b.mp4', 2000), _member(3, 'c.mp4', 3000)],
      nodes: [_file('a.mp4'), _file('b.mp4'), _file('c.mp4')],
    );

    final files = await loader.loadOrderedFiles(
      1,
      sortField: TagLibSortField.tagAddedAt,
      sortDirection: SortDirection.desc,
    );

    expect(files.map((e) => e.file.name), ['c.mp4', 'b.mp4', 'a.mp4']);
  });

  test('level 2 honours ascending direction and ordinary media sorts', () async {
    final loader = _loader(
      tags: const [TagPlayTag(id: 1, name: 'A')],
      members: [_member(1, 'b.mp4', 1000), _member(2, 'a.mp4', 2000)],
      nodes: [
        _file('b.mp4', size: 30, duration: 3000, modified: DateTime(2020)),
        _file('a.mp4', size: 10, duration: 1000, modified: DateTime(2021)),
      ],
    );

    final asc = await loader.loadOrderedFiles(
      1,
      sortField: TagLibSortField.tagAddedAt,
      sortDirection: SortDirection.asc,
    );
    expect(asc.map((e) => e.file.name), ['b.mp4', 'a.mp4']);

    final byName = await loader.loadOrderedFiles(
      1,
      sortField: TagLibSortField.name,
      sortDirection: SortDirection.asc,
    );
    expect(byName.map((e) => e.file.name), ['a.mp4', 'b.mp4']);

    final bySize = await loader.loadOrderedFiles(
      1,
      sortField: TagLibSortField.sizeInBytes,
      sortDirection: SortDirection.asc,
    );
    expect(bySize.map((e) => e.file.name), ['a.mp4', 'b.mp4']);

    final byModified = await loader.loadOrderedFiles(
      1,
      sortField: TagLibSortField.modifiedAt,
      sortDirection: SortDirection.desc,
    );
    expect(byModified.map((e) => e.file.name), ['a.mp4', 'b.mp4']);
  });

  test('level 2 paginates the ordered members and skips vanished nodes',
      () async {
    final loader = _loader(
      tags: const [TagPlayTag(id: 1, name: 'A')],
      members: [
        _member(1, 'a.mp4', 1000),
        _member(2, 'b.mp4', 2000),
        _member(3, 'c.mp4', 3000),
        _member(4, 'gone.mp4', 4000),
      ],
      nodes: [_file('a.mp4'), _file('b.mp4'), _file('c.mp4')],
    );

    final first = await loader.loadFilePage(
      1,
      page: 1,
      pageSize: 2,
      sortField: TagLibSortField.tagAddedAt,
      sortDirection: SortDirection.desc,
    );
    expect(first.items.map((e) => e.file.name), ['c.mp4', 'b.mp4']);
    expect(first.totalItems, 3);
    expect(first.totalPages, 2);

    final second = await loader.loadFilePage(
      1,
      page: 2,
      pageSize: 2,
      sortField: TagLibSortField.tagAddedAt,
      sortDirection: SortDirection.desc,
    );
    expect(second.items.map((e) => e.file.name), ['a.mp4']);
    expect(second.all.map((e) => e.file.name), ['c.mp4', 'b.mp4', 'a.mp4']);
  });

  test('tapping a file places it first and keeps the visible order', () {
    final a = TagLibFileItem(
      file: _file('a.mp4') as MediaFile,
      addedAt: DateTime(2020),
    );
    final b = TagLibFileItem(
      file: _file('b.mp4') as MediaFile,
      addedAt: DateTime(2020),
    );
    final c = TagLibFileItem(
      file: _file('c.mp4') as MediaFile,
      addedAt: DateTime(2020),
    );

    final queue = tagLibQueueOrder([a, b, c], b);

    expect(queue.map((e) => e.file.name), ['b.mp4', 'a.mp4', 'c.mp4']);
  });
}
