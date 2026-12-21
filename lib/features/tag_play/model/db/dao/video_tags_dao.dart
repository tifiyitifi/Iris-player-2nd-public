import 'package:drift/drift.dart';
import 'package:iris/features/tag_play/model/db/adapters/tag_play_tag_adapter.dart';
import 'package:iris/features/tag_play/model/db/tables/video_tags_table.dart';
import 'package:iris/features/tag_play/model/domain/tag_play_tag.dart';
import 'package:iris/models/db/app_database.dart';

part 'video_tags_dao.g.dart';

@DriftAccessor(tables: [VideoTagsTable])
class VideoTagsDao extends DatabaseAccessor<AppDatabase>
    with _$VideoTagsDaoMixin {
  VideoTagsDao(super.db);

  Future<List<TagPlayTag>> getAll() async {
    final rows = await (select(videoTagsTable)
          ..orderBy([(t) => OrderingTerm(expression: t.createdAt)]))
        .get();
    return rows.map(TagPlayTagAdapter.fromDb).toList(growable: false);
  }

  Future<TagPlayTag?> getById(int id) async {
    final row = await (select(videoTagsTable)
          ..where((t) => t.id.equals(id))
          ..limit(1))
        .getSingleOrNull();
    return row == null ? null : TagPlayTagAdapter.fromDb(row);
  }

  Future<TagPlayTag> addTag(TagPlayTag tag) async {
    final id = await into(videoTagsTable).insert(tag.toCompanion());
    return tag.copyWith(id: id);
  }

  Future<void> updateTag(TagPlayTag tag) {
    // The definition companion deliberately omits `membership_revision`: that
    // counter is monotonic and only `bumpMembershipRevision` may write it.
    return (update(videoTagsTable)..where((t) => t.id.equals(tag.id)))
        .write(tag.toUpdateCompanion());
  }

  Future<void> deleteTag(int id) {
    return (delete(videoTagsTable)..where((t) => t.id.equals(id))).go();
  }

  /// Increments the tag's membership counter. Called in the same transaction
  /// as every membership write so a persisted scenario generation can tell
  /// that its member set is stale (adds, removals, retention sweeps).
  Future<void> bumpMembershipRevision(int tagId) {
    return customUpdate(
      'UPDATE video_tags SET membership_revision = membership_revision + 1 '
      'WHERE id = ?',
      variables: [Variable.withInt(tagId)],
      updates: {videoTagsTable},
    );
  }
}
