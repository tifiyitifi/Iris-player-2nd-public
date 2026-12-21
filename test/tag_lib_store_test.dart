import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/media_library/model/media_lib/media_node.dart';
import 'package:iris/features/media_library/view/tag_lib/model/tag_lib_item.dart';
import 'package:iris/features/media_library/view/tag_lib/store/tag_lib_loader.dart';
import 'package:iris/features/media_library/view/tag_lib/store/use_tag_lib_store.dart';
import 'package:iris/features/tag_play/model/domain/tag_play_member.dart';
import 'package:iris/features/tag_play/model/domain/tag_play_tag.dart';
import 'package:iris/utils/path_conv.dart';

void main() {
  test('the store follows the shared browser 0-based page index', () async {
    final tag = const TagPlayTag(id: 1, name: 'Tag');
    final members = [
      for (var i = 0; i < 4; i++)
        TagPlayMember(
          id: i + 1,
          tagId: tag.id,
          storageId: 's1',
          path: '$i.mp4',
          addedAt: DateTime.fromMillisecondsSinceEpoch(i),
        ),
    ];
    final nodes = [
      for (var i = 0; i < 4; i++)
        MediaNode.file(
          id: '$i',
          storageId: 's1',
          path: ['$i.mp4'],
          name: '$i.mp4',
          mediaType: MediaType.video,
        ) as MediaFile,
    ];
    final loader = TagLibLoader(
      loadTags: () async => [tag],
      loadCounts: () async => {tag.id: members.length},
      loadMembers: (_) async => members,
      loadNodes: (keys) async => nodes
          .where((n) => keys.contains(canonicalKey(n.storageId, n.occurrencePath)))
          .toList(),
      pinnedTagIds: () => const [],
      scopedMediaTypes: () => const [MediaType.video, MediaType.audio],
    );
    final store = TagLibStore(loader: loader);
    await store.setPageSize(2);

    expect(store.state.items, hasLength(1));

    await store.openTag(store.state.items.single as TagLibFolderItem);
    expect(store.state.currentPage, 0);
    expect(store.state.items.map((e) => (e as TagLibFileItem).file.name),
        ['3.mp4', '2.mp4']);

    await store.setPage(1);
    expect(store.state.currentPage, 1);
    expect(store.state.items.map((e) => (e as TagLibFileItem).file.name),
        ['1.mp4', '0.mp4']);
  });
}
